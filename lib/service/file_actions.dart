import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'sftp_service.dart' show validEntry;

class RemoteChanged implements Exception {}

Future<Directory> downloadDirectory() async =>
    await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();

mixin FileActions {
  SftpClient get client;

  Future<Uint8List> saveText(
    String path,
    Uint8List original,
    String text,
  ) async {
    final hasBom =
        original.length >= 3 &&
        original[0] == 239 &&
        original[1] == 187 &&
        original[2] == 191;
    final bytes = utf8.encode(hasBom ? '\uFEFF$text' : text);
    if (bytes.length > (2 << 20) || bytes.contains(0)) {
      throw const FormatException();
    }
    final target = await client.absolute(path);
    final attrs = await client.stat(target, followLink: false);
    if (!attrs.isFile || attrs.size != original.length) throw RemoteChanged();
    final random = Random.secure();
    final token = base64Url.encode(
      List.generate(18, (_) => random.nextInt(256)),
    );
    final temp = p.posix.join(p.posix.dirname(target), '.ssh-edit-$token');
    final handle = await client.open(
      temp,
      mode:
          SftpFileOpenMode.create |
          SftpFileOpenMode.write |
          SftpFileOpenMode.exclusive,
    );
    try {
      try {
        await handle.setStat(SftpFileAttrs(mode: SftpFileMode.value(384)));
        if (bytes.isNotEmpty) await handle.writeBytes(bytes);
        if ((await handle.stat()).size != bytes.length)
          throw const FormatException();
        final mode = attrs.mode;
        if (mode != null) {
          await handle.setStat(
            SftpFileAttrs(mode: SftpFileMode.value(mode.value & 511)),
          );
        }
      } finally {
        await handle.close();
      }
      // compare actual bytes, including BOM, even for same-size edits
      final existing = await client.open(target);
      try {
        if ((await existing.stat()).size != original.length ||
            (original.isNotEmpty &&
                !listEquals(
                  await existing.readBytes(length: original.length),
                  original,
                ))) {
          throw RemoteChanged();
        }
      } finally {
        await existing.close();
      }
      // never delete the destination to emulate overwrite on older servers
      await client.rename(temp, target);
      return bytes;
    } catch (_) {
      try {
        await client.remove(temp);
      } catch (_) {}
      rethrow;
    }
  }

  Future<File> download(
    String path, {
    Directory? directory,
    void Function(int, int)? progress,
  }) async {
    final name = p.posix.basename(path);
    if (!validEntry(name) || name.contains('\\') || name.contains(':')) {
      throw const FormatException();
    }
    final folder = directory ?? await downloadDirectory();
    await folder.create(recursive: true);
    final input = await client.open(path);
    try {
      final attrs = await input.stat();
      final size = attrs.size;
      if (!attrs.isFile || size == null || size < 0)
        throw const FormatException();
      final stem = p.posix.basenameWithoutExtension(name);
      final ext = p.posix.extension(name);
      for (var n = 0; ; n++) {
        final output = File(
          p.join(folder.path, n == 0 ? name : '$stem ($n)$ext'),
        );
        try {
          await output.create(exclusive: true);
        } on PathExistsException {
          continue;
        }
        try {
          final sink = await output.open(mode: FileMode.writeOnly);
          try {
            var received = 0;
            if (size > 0) {
              await for (final chunk in input.read(length: size)) {
                await sink.writeFrom(chunk);
                received += chunk.length;
                progress?.call(received, size);
              }
            }
            if (received != size) throw const FormatException();
            await sink.flush();
          } finally {
            await sink.close();
          }
          return output;
        } catch (_) {
          await output.delete();
          rethrow;
        }
      }
    } finally {
      await input.close();
    }
  }
}
