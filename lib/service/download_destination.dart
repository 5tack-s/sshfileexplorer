import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'sftp_service.dart';

class DownloadDestination {
  static const _android = MethodChannel('ssh/downloads');
  static final _progress = <int, void Function(int)>{};
  static int _next = 0;

  static Future<void> _handle(MethodCall call) async {
    if (call.method != 'progress') return;
    final args = call.arguments as List;
    _progress[args[0] as int]?.call(args[1] as int);
  }

  static Future<String> save(
    RemoteFiles remote,
    String path,
    void Function(int) progress,
  ) async {
    final legacy = Platform.isAndroid
        ? await _android.invokeMethod<String>('prepare')
        : null;
    if (!Platform.isAndroid || legacy != null) {
      final file = await remote.download(
        path,
        directory: legacy == null ? null : Directory(legacy),
        progress: (done, total) {
          if (total > 0) progress(done * 100 ~/ total);
        },
      );
      return file.path;
    }

    /* android 10+ opens a pending MediaStore entry please stream directly from the ssh worker, 
    without an intermediate file or dart ui byte copies */

    final name = p.posix.basename(path);
    final attrs = await remote.stat(path);
    final size = attrs.size;
    if (!validEntry(name) || !attrs.isFile || size == null || size < 0) {
      throw const FormatException();
    }
    final source = size > 0 ? await remote.media(path, size) : null;
    final id = ++_next;
    if (_progress.isEmpty) _android.setMethodCallHandler(_handle);
    _progress[id] = progress;
    try {
      final saved = await _android.invokeMethod<String>('save', {
        'name': name,
        'url': source?.url,
        'size': size,
        'id': id,
      });
      if (saved == null) throw StateError('Missing download name');
      return 'Downloads/$saved';
    } finally {
      _progress.remove(id);
      if (_progress.isEmpty) _android.setMethodCallHandler(null);
      await source?.close();
    }
  }
}
