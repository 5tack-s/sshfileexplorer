part of 'ssh_worker.dart';

void _serve(SendPort events) {
  final backend = _Backend(events);
  backend.inbox.listen((message) => backend.dispatch(message as _Call));
  events.send(backend.inbox.sendPort);
}

// lives entirely on the ssh isolate so operations may overlap, so a long
// transfer never prevents a cancel, PTY resize, or media seek from arriving.
class _Backend {
  _Backend(this.events);
  final SendPort events;
  final inbox = ReceivePort();
  SSHClient? _client;
  final _files = <int, SftpService>{};
  final _media = <int, ({int owner, MediaSource source})>{};
  final _shells = <int, SSHSession>{};
  final _running = <int>{};
  final _cancelled = <int>{};
  bool _closed = false;
  ReceivePort? _verification;

  Future<void> dispatch(_Call call) async {
    if (_closed) return;
    final id = call.id;
    if (id != 0) _running.add(id);
    try {
      final value = await _execute(call);
      if (id != 0) events.send(('ok', id, value));
    } catch (error) {
      if (id != 0) {
        final kind = error is RemoteChanged
            ? 'changed'
            : error is FormatException
            ? 'format'
            : error.runtimeType.toString();
        events.send(('error', id, kind));
      }
    } finally {
      _running.remove(id);
      _cancelled.remove(id);
    }
  }

  Future<bool> _verify(String type, Uint8List fingerprint) async {
    final answer = ReceivePort();
    _verification = answer;
    try {
      events.send(('verify', type, fingerprint, answer.sendPort));
      return await answer.first.timeout(const Duration(minutes: 2)) == true;
    } finally {
      _verification = null;
      answer.close();
    }
  }

  Future<void> _connect(_Login login) async {
    final pem = login.pem;
    final identities = pem == null
        ? null
        : SSHKeyPair.fromPem(pem, login.phrase);
    if (identities != null && identities.isEmpty) throw const FormatException();
    final socket = await SSHSocket.connect(
      login.host,
      login.port,
      timeout: const Duration(seconds: 12),
    );
    final password = login.password;
    final ssh = SSHClient(
      socket,
      username: login.user,
      identities: identities,
      onPasswordRequest: password == null ? null : () => password,
      onVerifyHostKey: _verify,
    );
    _client = ssh;
    ssh.done.then((_) => shutdown(), onError: (Object _) => shutdown());
    await ssh.authenticated;
  }

  _StreamInfo _register(int owner, int id, MediaSource source) {
    if (_closed || !_files.containsKey(owner) || _cancelled.contains(id)) {
      unawaited(source.close());
      throw StateError('Closed media request');
    }
    _media[id] = (owner: owner, source: source);
    return (id: id, url: source.url);
  }

  Future<void> _forward(int id, SSHSession channel) async {
    Future<void> copy(Stream<Uint8List> stream, bool stderr) async {
      await for (final bytes in stream) {
        if (_shells[id] != channel) break;
        // Copy only this slice, not a potentially larger SSH receive buffer.
        events.send(('output', id, stderr, Uint8List.fromList(bytes)));
      }
    }

    try {
      await Future.wait([
        copy(channel.stdout, false),
        copy(channel.stderr, true),
      ], eagerError: true);
    } catch (_) {
      channel.close();
    } finally {
      if (_shells.remove(id) != null) {
        events.send(('exit', id, channel.exitCode));
      }
    }
  }

  Future<Object?> _execute(_Call call) async {
    final id = call.id;
    final handle = call.handle;
    final args = call.args;
    bool cancelled() =>
        _closed || _cancelled.contains(id) || !_files.containsKey(handle);
    switch (call.op) {
      case _Op.connect:
        await _connect(args as _Login);
        return null;
      case _Op.cancel:
        if (_running.contains(handle)) _cancelled.add(handle);
        return null;
      case _Op.shutdown:
        await shutdown();
        return null;
      case _Op.files:
        final sftp = await _client!.sftp();
        try {
          final path = await sftp.absolute('.');
          _files[id] = SftpService(sftp, path);
          return (id, path);
        } catch (_) {
          await sftp.close();
          rethrow;
        }
      case _Op.closeFiles:
        final owner = _files.remove(handle);
        final ids = _media.keys
            .where((i) => _media[i]!.owner == handle)
            .toList();
        for (final i in ids) {
          await _media.remove(i)?.source.close();
        }
        await owner?.close();
        return null;
      case _Op.stat:
        return _files[handle]!.stat(args as String);
      case _Op.list:
        final folder = _files[handle]!.child();
        final entries = await folder.list(args as String);
        return (folder.current, entries);
      case _Op.open:
        final file = await _files[handle]!.open(
          args as String,
          cancelled: cancelled,
        );
        final data = file.data;
        if (data is MediaSource)
          return (file.type, _register(handle, id, data));
        if (data is Uint8List) return (file.type, _pack(data));
        return (file.type, (data as String, _pack(file.original!)));
      case _Op.preview:
        final (path, size, light, embedded) = args as (String, int, bool, bool);
        final preview = await _files[handle]!.preview(
          path,
          size,
          light: light,
          embedded: embedded,
          visible: () => !cancelled(),
        );
        if (preview == null) return null;
        return (_pack(preview.bytes), preview.embedded);
      case _Op.media:
        final (path, size, budget) = args as (String, int, int?);
        final source = await _files[handle]!.media(path, size, budget: budget);
        return _register(handle, id, source);
      case _Op.closeMedia:
        await _media.remove(handle)?.source.close();
        return null;
      case _Op.save:
        final (path, original, text) =
            args as (String, TransferableTypedData, String);
        return _pack(
          await _files[handle]!.saveText(path, _unpack(original), text),
        );
      case _Op.download:
        final (path, folder) = args as (String, String);
        var previous = -1;
        final saved = await _files[handle]!.download(
          path,
          directory: io.Directory(folder),
          progress: (received, size) {
            final percent = received * 100 ~/ size;
            if (percent != previous) {
              previous = percent;
              events.send(('progress', id, received, size));
            }
          },
        );
        return saved.path;
      case _Op.shell:
        final channel = await _client!.shell(pty: const SSHPtyConfig());
        _shells[handle] = channel;
        unawaited(_forward(handle, channel));
        return null;
      case _Op.write:
        _shells[handle]?.write(args as Uint8List);
        return null;
      case _Op.resize:
        final (columns, rows, width, height) = args as (int, int, int, int);
        _shells[handle]?.resizeTerminal(columns, rows, width, height);
        return null;
      case _Op.closeShell:
        _shells.remove(handle)?.close();
        return null;
    }
  }

  Future<void> shutdown() async {
    if (_closed) return;
    _closed = true;
    inbox.close();
    _verification?.close();
    try {
      for (final shell in _shells.values) {
        shell.close();
      }
      _shells.clear();
      await Future.wait([
        for (final entry in _media.values) entry.source.close(),
      ]);
      _media.clear();
    } finally {
      _client?.close();
      events.send(null);
    }
  }
}
