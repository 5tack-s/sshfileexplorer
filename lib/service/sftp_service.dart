import 'dart:convert';
import 'dart:io' as io;
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:path/path.dart' as p;

import '../model/file.dart';
import 'file_actions.dart';
import 'jpeg_preview.dart';
import '../repository/sftp_repository.dart';

bool validEntry(String name) =>
    name.isNotEmpty &&
    name != '.' &&
    name != '..' &&
    !name.contains('/') &&
    !name.contains('\x00');

String remotePath(String base, String entry) =>
    p.posix.normalize(p.posix.join(base, entry));

FileType classify(String file) {
  const video = {
    '.mp4',
    '.mkv',
    '.avi',
    '.mov',
    '.wmv',
    '.flv',
    '.webm',
    '.mpeg',
    '.mpg',
    '.m4v',
  };

  const audio = {
    '.mp3',
    '.wav',
    '.ogg',
    '.flac',
    '.aac',
    '.wma',
    '.m4a',
    '.alac',
    '.aiff',
    '.opus',
  };

  const image = {
    '.jpg',
    '.jpeg',
    '.png',
    '.gif',
    '.bmp',
    '.webp',
    '.tiff',
    '.tif',
    '.ico',
  };

  var ext = p.posix.extension(file).toLowerCase();
  return video.contains(ext)
      ? FileType.video
      : audio.contains(ext)
      ? FileType.audio
      : image.contains(ext)
      ? FileType.image
      : FileType.text;
}

typedef PreviewBytes = ({Uint8List bytes, bool embedded});

abstract interface class RemoteFiles {
  String get current;
  RemoteFiles child();
  Future<void> close();
  Future<SftpFileAttrs> stat(String path);
  Future<List<SftpName>> list(String path);
  Future<File> open(String path, {bool Function()? cancelled});
  Future<MediaSource> media(String path, int size, {int? budget});
  Future<PreviewBytes?> preview(
    String path,
    int size, {
    required bool light,
    required bool Function() visible,
    bool embedded = true,
  });
  Future<Uint8List> saveText(String path, Uint8List original, String text);
  Future<io.File> download(
    String path, {
    io.Directory? directory,
    void Function(int, int)? progress,
  });
}

class SftpService with FileActions implements RemoteFiles {
  SftpService(this.client, this.current);
  @override
  final SftpClient client;
  @override
  String current;

  @override
  SftpService child() => SftpService(client, current);

  @override
  Future<void> close() => client.close();

  @override
  Future<SftpFileAttrs> stat(String path) => client.stat(path);

  @override
  Future<MediaSource> media(String path, int size, {int? budget}) =>
      MediaSource.open(client, path, size, budget: budget);

  @override
  Future<PreviewBytes?> preview(
    String path,
    int size, {
    required bool light,
    required bool Function() visible,
    bool embedded = true,
  }) async {
    final lower = path.toLowerCase();
    final jpeg = lower.endsWith('.jpg') || lower.endsWith('.jpeg');
    final embeddedOnly = light && size > 512 * 1024;
    if (embeddedOnly && !jpeg) return null;
    if (!embeddedOnly && size > (32 << 20)) return null;
    final file = await client.open(path);
    late final Uint8List bytes;
    try {
      if (!visible()) return null;
      Uint8List? prefix;
      if (embedded && size > 128 * 1024 && jpeg) {
        prefix = await file.readBytes(length: 96 * 1024);
        if (!visible()) return null;
        final small = jpegPreview(prefix);
        if (small != null) return (bytes: small, embedded: true);
      }
      if (embeddedOnly || !visible()) return null;
      bytes = Uint8List(size);
      var offset = prefix?.length ?? 0;
      if (prefix != null) bytes.setRange(0, offset, prefix);
      await for (final chunk in file.read(
        offset: offset,
        length: size - offset,
        maxPendingRequests: io.Platform.isAndroid ? 2 : 4,
      )) {
        if (!visible()) return null;
        bytes.setRange(offset, offset + chunk.length, chunk);
        offset += chunk.length;
      }
      if (offset != size) return null;
    } finally {
      await file.close();
    }
    if (!visible()) return null;
    return (bytes: bytes, embedded: false);
  }

  @override
  Future<List<SftpName>> list(String path) async {
    final canonical = await client.absolute(path);
    final entries = await client.listdir(canonical);
    current = p.posix.normalize(canonical);
    return entries.where((e) => validEntry(e.filename)).toList();
  }

  @override
  Future<File> open(String path, {bool Function()? cancelled}) async {
    final attrs = await client.stat(path);
    if (cancelled?.call() == true) throw StateError('Cancelled');
    final size = attrs.size;
    if (!attrs.isFile || size == null || size < 0)
      throw const FormatException();
    final type = classify(path);
    if (type == FileType.audio || type == FileType.video) {
      if (size == 0) throw const FormatException();
      return File(
        path: path,
        type: type,
        data: await MediaSource.open(client, path, size),
      );
    }
    final limit = type == FileType.text ? 2 << 20 : 32 << 20;
    if (size > limit) throw const FormatException();
    final file = await client.open(path);
    try {
      if (cancelled?.call() == true) throw StateError('Cancelled');
      final bytes = Uint8List(size);
      var offset = 0;
      if (size > 0) {
        await for (final chunk in file.read(
          length: size,
          maxPendingRequests: 8,
        )) {
          if (cancelled?.call() == true) throw StateError('Cancelled');
          bytes.setRange(offset, offset + chunk.length, chunk);
          offset += chunk.length;
        }
      }
      if (offset != size) throw const FormatException();
      if (type == FileType.image) {
        if (bytes.isEmpty) throw const FormatException();
        return File(path: path, type: type, data: bytes);
      }
      if (bytes.contains(0)) throw const FormatException();
      return File(
        path: path,
        type: type,
        original: bytes,
        data: utf8.decode(bytes),
      );
    } finally {
      await file.close();
    }
  }
}
