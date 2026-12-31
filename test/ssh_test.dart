import 'dart:convert';
import 'dart:io';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/repository/sftp_repository.dart';
import 'package:sshfileexplorer/service/sftp_service.dart';
import 'package:sshfileexplorer/service/file_actions.dart';
import 'package:sshfileexplorer/service/terminal_queries.dart';

void main() {
  group('loopback SSH', () {
    late Process server;
    late SSHClient ssh;
    late SftpService remote;

    setUpAll(() async {
      server = await Process.start('python3', ['-u', 'test/mock_ssh.py']);
      addTearDown(() async {
        server.kill();
        await server.exitCode;
      });
      server.stderr.listen(stderr.add);
      final port = await server.stdout.transform(utf8.decoder)
          .transform(const LineSplitter()).first;
      ssh = SSHClient(await SSHSocket.connect('127.0.0.1', int.parse(port)),
          username: 'tester', onPasswordRequest: () => 'fixture');
      addTearDown(ssh.close);
      await ssh.authenticated;
      remote = SftpService(await ssh.sftp(), '/');
      addTearDown(remote.client.close);
    });

    test('shell responds', () async {
      final shell = await ssh.shell();
      final queries = TerminalQueries(
        reply: (text) => shell.write(utf8.encode(text)),
        dimensions: () => (640, 480),
        foreground: 0xffffffff,
        background: 0xff000000,
      );
      expect(await queries.decode(shell.stdout).join(), contains('ready'));
    });

    test('navigation preserves last good directory on failure', () async {
      expect((await remote.list('/a b')).single.filename, 'hello');
      await expectLater(remote.list('/missing'), throwsA(anything));
      expect(remote.current, '/a b');
      expect((await remote.open('/a b/hello')).data, 'Olá');
    });

    test('rejects invalid UTF-8, binary, oversized text and directories', () async {
      for (final path in ['/bad', '/binary', '/large', '/a b']) {
        await expectLater(remote.open(path), throwsFormatException);
      }
    });

    test('save preserves BOM, rejects stale data and supports repeated saves', () async {
      const path = '/edit.txt';
      final before = await remote.open(path);
      expect(before.data, 'hello');
      final saved = await remote.saveText(path, before.original!, 'world');
      expect(saved.take(3), [239, 187, 191]);
      expect((await remote.open(path)).data, 'world');
      await expectLater(remote.saveText(path, before.original!, 'other'),
          throwsA(isA<RemoteChanged>()));
      expect((await remote.open(path)).data, 'world');
      await remote.saveText(path, saved, 'Olá!');
      expect((await remote.open(path)).data, 'Olá!');
      expect((await remote.list('/')).where((item) =>
          item.filename.startsWith('.ssh-edit-')), isEmpty);
    });

    test('downloads preserve binary data and never overwrite existing files', () async {
      final directory = await Directory.systemTemp.createTemp('sftp-download-');
      addTearDown(() async { await directory.delete(recursive: true); });
      final first = await remote.download('/binary', directory: directory);
      expect(await first.readAsBytes(), [97, 98, 99, 0]);
      await first.writeAsString('keep');
      final second = await remote.download('/binary', directory: directory);
      expect(second.path, endsWith('binary (1)'));
      expect(await first.readAsString(), 'keep');
      expect(await second.readAsBytes(), [97, 98, 99, 0]);
    });

    test('thumbnail read budget is shared across range requests', () async {
      final media = await MediaSource.open(remote.client, '/sample.MP4',
          1048576, budget: 4);
      addTearDown(media.close);
      final http = HttpClient();
      addTearDown(() => http.close(force: true));
      final uri = Uri.parse(media.url);
      for (final start in [0, 10]) {
        final request = await http.getUrl(uri);
        request.headers.set('Range', 'bytes=$start-${start + 1}');
        final response = await request.close();
        expect(response.statusCode, 206);
        expect(await response.expand((chunk) => chunk).toList(), [start, start + 1]);
      }
      final rejected = await http.getUrl(uri);
      expect((await rejected.close()).statusCode, 429);
    });

    test('seeks without saving the remote movie', () async {
      final media = (await remote.open('/sample.MP4')).data as MediaSource;
      addTearDown(media.close);
      final http = HttpClient();
      addTearDown(() => http.close(force: true));
      final uri = Uri.parse(media.url);
      media.attach();
      await media.closeIfUnattached();
      final across = await http.getUrl(uri);
      across.headers.set('Range', 'bytes=0-524289');
      final chunks = await across.close();
      expect(chunks.statusCode, 206);
      final bytes = await chunks.expand((chunk) => chunk).toList();
      expect(bytes.length, 524290);
      expect(bytes.sublist(524287), [255, 0, 1]);

      final request = await http.getUrl(uri);
      request.headers.set('Range', 'bytes=524287-524289');
      final response = await request.close();
      expect(response.statusCode, 206);
      expect(response.contentLength, 3);
      expect(await response.expand((b) => b).toList(), [255, 0, 1]);
      final bad = await http.getUrl(uri);
      bad.headers.set('Range', 'bytes=1048576-');
      expect((await bad.close()).statusCode, 416);
      final unknown = await http.getUrl(uri.replace(path: '/unknown'));
      expect((await unknown.close()).statusCode, 404);
    });
  }, skip: Platform.environment['SSH_FIXTURE'] != '1'
      ? 'Set SSH_FIXTURE=1 with Python asyncssh installed' : false);
}
