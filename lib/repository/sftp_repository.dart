import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dartssh2/dartssh2.dart';

typedef ByteRange = ({int start, int end});

ByteRange? parseRange(String? header, int size) {
  if (size <= 0) return null;
  if (header == null) return (start: 0, end: size - 1);
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
  if (match == null) return null;
  final left = match[1]!;
  final right = match[2]!;
  if (left.isEmpty) {
    final suffix = int.tryParse(right);
    if (suffix == null || suffix == 0) return null;
    return (start: max(0, size - suffix), end: size - 1);
  }
  final start = int.tryParse(left);
  final end = right.isEmpty ? size - 1 : int.tryParse(right);
  if (start == null || end == null || start >= size || end < start) return null;
  return (start: start, end: min(size - 1, end));
}

class MediaSource {
  MediaSource.remote(this.url, this._shutdown);
  final Future<void> Function() _shutdown;
  final String url;
  bool _attached = false;
  Future<void>? _closing;

  void attach() => _attached = true;

  // The route can pop before its exit transition disposes the player.
  Future<void> closeIfUnattached() async {
    if (!_attached) await close();
  }

  static Future<MediaSource> open(SftpClient client, String path, int size,
      {int? budget}) async {
    var remaining = budget ?? -1;
    final random = Random.secure();
    final token = base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
    final route = '/$token';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final source = MediaSource.remote('http://127.0.0.1:${server.port}$route', () async {
      await server.close(force: true);
    });
    server.listen((request) async {
      final response = request.response;
      var disconnected = false;
      response.done.then<void>((_) {
        disconnected = true;
      }, onError: (Object _) {
        disconnected = true;
      });
      SftpFile? file;
      try {
        if (request.uri.path != route) {
          response.statusCode = 404;
          return;
        }
        if (request.method != 'GET' && request.method != 'HEAD') {
          response.statusCode = 405;
          return;
        }
        final header = request.headers.value('range');
        final range = parseRange(header, size);
        response.headers.set('Accept-Ranges', 'bytes');
        response.headers.set('Cache-Control', 'no-store');
        if (range == null) {
          response.statusCode = 416;
          response.headers.set('Content-Range', 'bytes */$size');
          return;
        }
        if (remaining == 0 && request.method == 'GET') {
          response.statusCode = 429;
          return;
        }
        if (header != null) {
          response.statusCode = 206;
          response.headers.set('Content-Range', 'bytes ${range.start}-${range.end}/$size');
        }
        final length = range.end - range.start + 1;
        response.contentLength = length;
        if (request.method == 'HEAD') return;
        file = await client.open(path);
        // Limit the amount of SSH data processed between socket flushes.
        // A seek or disposal must stop scheduling reads immediately.
        var offset = range.start;
        while (source._closing == null && !disconnected && offset <= range.end) {
          if (remaining == 0) throw const HttpException('Preview limit');
          // Deliver the first probe promptly, then pipeline larger reads.
          final initial = offset == range.start;
          final block = budget == null
              ? (initial ? 32 : 256) * 1024
              : min(remaining, (initial ? 32 : 128) * 1024);
          final count = min(block, range.end - offset + 1);
          if (budget != null) remaining -= count;
          final before = offset;
          await for (final chunk in file.read(
              offset: offset, length: count,
              maxPendingRequests: Platform.isAndroid ? 2 : 8)) {
            if (disconnected || source._closing != null) return;
            response.add(chunk);
            offset += chunk.length;
            await response.flush();
          }
          if (offset == before) throw const HttpException('Unexpected end of media');
        }
      } catch (_) {
        // Seeking can close a request while the remote read is pending.
        try {
          response.statusCode = 502;
          response.contentLength = 0;
        } catch (_) {}
      } finally {
        try {
          await file?.close();
        } catch (_) {}
        try {
          await response.close();
        } catch (_) {}
      }
    });
    return source;
  }

  Future<void> close() => _closing ??= _shutdown();

}
