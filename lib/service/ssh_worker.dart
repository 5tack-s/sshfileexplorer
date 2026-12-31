import 'dart:async';
import 'dart:io' as io;
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

import '../model/file.dart';
import '../repository/sftp_repository.dart';
import 'file_actions.dart';
import 'sftp_service.dart';

part 'ssh_backend.dart';

enum _Op {
  connect,
  files,
  closeFiles,
  stat,
  list,
  open,
  preview,
  media,
  closeMedia,
  save,
  download,
  shell,
  write,
  resize,
  closeShell,
  cancel,
  shutdown,
}

typedef _Call = ({int id, _Op op, int handle, Object? args});
typedef _Verify = Future<bool> Function(String, Uint8List);
typedef _StreamInfo = ({int id, String url});
typedef _Login = ({
  String host,
  int port,
  String user,
  String? password,
  String? pem,
  String? phrase,
});

TransferableTypedData _pack(Uint8List bytes) =>
    TransferableTypedData.fromList([bytes]);
Uint8List _unpack(TransferableTypedData data) =>
    data.materialize().asUint8List();

// one command port per authenticated connection please never send closures, sockets,
// plugin objects or flutter state across the boundary.
class SshWorker {
  SshWorker._(this._verify);
  final _Verify _verify;
  final _events = ReceivePort();
  final _ready = Completer<SendPort>();
  Timer? _stopTimer;
  final _done = Completer<void>();
  final _pending = <int, Completer<Object?>>{};
  final _progress = <int, void Function(int, int)>{};
  final _shells = <int, WorkerShell>{};
  Isolate? _isolate;
  SendPort? _commands;
  int _sequence = 0;
  bool _closing = false;

  Future<void> get done => _done.future;

  static Future<SshWorker> connect({
    required String host,
    required int port,
    required String username,
    required _Verify verify,
    String? password,
    String? pem,
    String? passphrase,
  }) async {
    final worker = SshWorker._(verify);
    worker._events.listen(worker._receive);
    try {
      final portToUI = worker._events.sendPort;
      if (const bool.fromEnvironment('SSH_WORKER', defaultValue: true)) {
        worker._isolate = await Isolate.spawn<SendPort>(
          _serve,
          portToUI,
          onExit: portToUI,
          onError: portToUI,
          debugName: 'SSH transport',
        );
      } else {
        // use the same protocol on the main isolate for comparison.
        _serve(portToUI);
      }
      worker._commands = await worker._ready.future.timeout(
        const Duration(seconds: 10),
      );
      await worker._request(
        _Op.connect,
        args: (
          host: host,
          port: port,
          user: username,
          password: password,
          pem: pem,
          phrase: passphrase,
        ),
      );
      return worker;
    } catch (_) {
      worker.close();
      rethrow;
    }
  }

  void _receive(dynamic message) {
    switch (message) {
      case SendPort port:
        _ready.complete(port);
      case ('verify', String type, Uint8List fingerprint, SendPort answer):
        unawaited(_confirm(type, fingerprint, answer));
      case ('ok', int id, final value):
        _pending.remove(id)?.complete(value);
      case ('error', int id, String kind):
        _pending.remove(id)?.completeError(switch (kind) {
          'changed' => RemoteChanged(),
          'format' => const FormatException(),
          _ => StateError('SSH operation failed ($kind)'),
        });
      case ('progress', int id, int count, int total):
        _progress[id]?.call(count, total);
      case ('output', int id, bool stderr, Uint8List bytes):
        _shells[id]?._output(stderr, bytes);
      case ('exit', int id, final code):
        _shells.remove(id)?._finish(code as int?);
      default:
        // Isolate exit, uncaught worker error, or explicit shutdown.
        _finish();
    }
  }

  Future<void> _confirm(
    String type,
    Uint8List fingerprint,
    SendPort answer,
  ) async {
    var trusted = false;
    try {
      trusted = await _verify(type, fingerprint);
    } catch (_) {
      // A storage or prompt failure must fail host verification closed.
      trusted = false;
    } finally {
      answer.send(!_closing && trusted);
    }
  }

  void _send(_Op op, int handle, [Object? args]) {
    if (!_closing) _commands?.send((id: 0, op: op, handle: handle, args: args));
  }

  Future<void> _release(_Op op, int handle) async {
    if (_closing) return;
    try {
      await _request(op, handle: handle);
    } catch (_) {
      // A concurrent disconnect already releases the underlying handles.
      if (!_closing) rethrow;
    }
  }

  Future<Object?> _request(
    _Op op, {
    int handle = 0,
    Object? args,
    bool Function()? cancelled,
    void Function(int, int)? progress,
  }) async {
    if (_closing) throw StateError('SSH connection closed');
    final id = ++_sequence;
    final result = Completer<Object?>();
    _pending[id] = result;
    if (progress != null) _progress[id] = progress;
    Timer? timer;
    try {
      _commands!.send((id: id, op: op, handle: handle, args: args));
      if (cancelled != null) {
        timer = Timer.periodic(const Duration(milliseconds: 50), (t) {
          if (cancelled()) {
            t.cancel();
            _send(_Op.cancel, id);
          }
        });
      }
      return await result.future;
    } finally {
      timer?.cancel();
      _pending.remove(id);
      _progress.remove(id);
    }
  }

  Future<RemoteFiles> files() async {
    final (id, path) = await _request(_Op.files) as (int, String);
    return _WorkerFiles(this, id, path);
  }

  Future<WorkerShell> shell() async {
    final id = ++_sequence;
    final channel = WorkerShell._(this, id);
    _shells[id] = channel;
    try {
      await _request(_Op.shell, handle: id);
      return channel;
    } catch (_) {
      channel.close();
      rethrow;
    }
  }

  void close() {
    if (_closing) return;
    _send(_Op.shutdown, 0);
    _closing = true;
    _stopTimer = Timer(const Duration(seconds: 3), () {
      if (!_done.isCompleted) {
        _isolate?.kill(priority: Isolate.immediate);
        _finish();
      }
    });
  }

  void _finish() {
    if (_done.isCompleted) return;
    _closing = true;
    _stopTimer?.cancel();
    _events.close();
    final error = StateError('SSH connection closed');
    if (!_ready.isCompleted) _ready.completeError(error);
    for (final request in _pending.values) {
      request.completeError(error);
    }
    _pending.clear();
    for (final shell in _shells.values) {
      shell._finish(null);
    }
    _shells.clear();
    _done.complete();
  }
}

class WorkerShell {
  WorkerShell._(this._worker, this._id);
  final SshWorker _worker;
  final int _id;
  final _out = StreamController<Uint8List>();
  final _err = StreamController<Uint8List>();
  Stream<Uint8List> get stdout => _out.stream;
  Stream<Uint8List> get stderr => _err.stream;
  int? exitCode;

  void write(Uint8List bytes) => _worker._send(_Op.write, _id, bytes);
  void resizeTerminal(int columns, int rows, int width, int height) =>
      _worker._send(_Op.resize, _id, (columns, rows, width, height));

  void _output(bool stderr, Uint8List bytes) =>
      (stderr ? _err : _out).add(bytes);

  void _finish(int? code) {
    exitCode = code;
    _out.close();
    _err.close();
  }

  void close() {
    if (_worker._shells.remove(_id) != null) {
      _worker._send(_Op.closeShell, _id);
      _finish(null);
    }
  }
}

class _WorkerFiles implements RemoteFiles {
  _WorkerFiles(this._worker, this._id, this.current);
  final SshWorker _worker;
  final int _id;
  @override
  String current;

  @override
  RemoteFiles child() => _WorkerFiles(_worker, _id, current);

  @override
  Future<void> close() => _worker._release(_Op.closeFiles, _id);

  @override
  Future<SftpFileAttrs> stat(String path) async =>
      await _worker._request(_Op.stat, handle: _id, args: path)
          as SftpFileAttrs;

  @override
  Future<List<SftpName>> list(String path) async {
    final result = await _worker._request(_Op.list, handle: _id, args: path);
    final (canonical, items) = result as (String, List<SftpName>);
    current = canonical;
    return items;
  }

  MediaSource _source(_StreamInfo info) => MediaSource.remote(
    info.url,
    () => _worker._release(_Op.closeMedia, info.id),
  );

  @override
  Future<File> open(String path, {bool Function()? cancelled}) async {
    final result = await _worker._request(
      _Op.open,
      handle: _id,
      args: path,
      cancelled: cancelled,
    );
    final (type, data) = result as (FileType, Object);
    if (data is TransferableTypedData) {
      return File(path: path, type: type, data: _unpack(data));
    }
    if (data is _StreamInfo) {
      return File(path: path, type: type, data: _source(data));
    }
    final (text, original) = data as (String, TransferableTypedData);
    return File(
      path: path,
      type: type,
      data: text,
      original: _unpack(original),
    );
  }

  @override
  Future<PreviewBytes?> preview(
    String path,
    int size, {
    required bool light,
    required bool Function() visible,
    bool embedded = true,
  }) async {
    final result = await _worker._request(
      _Op.preview,
      handle: _id,
      args: (path, size, light, embedded),
      cancelled: () => !visible(),
    );
    if (result == null) return null;
    final (data, small) = result as (TransferableTypedData, bool);
    return (bytes: _unpack(data), embedded: small);
  }

  @override
  Future<MediaSource> media(String path, int size, {int? budget}) async {
    final result = await _worker._request(
      _Op.media,
      handle: _id,
      args: (path, size, budget),
    );
    return _source(result as _StreamInfo);
  }

  @override
  Future<Uint8List> saveText(
    String path,
    Uint8List original,
    String text,
  ) async {
    final result = await _worker._request(
      _Op.save,
      handle: _id,
      args: (path, _pack(original), text),
    );
    return _unpack(result as TransferableTypedData);
  }

  @override
  Future<io.File> download(
    String path, {
    io.Directory? directory,
    void Function(int, int)? progress,
  }) async {
    final folder = directory ?? await downloadDirectory();
    final local = await _worker._request(
      _Op.download,
      handle: _id,
      args: (path, folder.path),
      progress: progress,
    );
    return io.File(local as String);
  }
}
