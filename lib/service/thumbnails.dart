import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'sftp_service.dart';

import 'package:flutter/services.dart' show MethodChannel;

import '../repository/sftp_repository.dart';

enum PreviewMode { light, full, icons }

// one queue per explorer, drop pending requests when tiles leave the viewport
class Thumbnails {
  // each tile owns a clone of the handle, the underlying pixels are shared
  PreviewMode mode = Platform.isAndroid ? PreviewMode.light : PreviewMode.full;
  static const edge = 160;
  static const maxBytes = 4 * 1024 * 1024;
  final _cache = LinkedHashMap<String, ui.Image?>();
  final _pending = Queue<Future<void> Function()>();
  bool _active = false;
  int _generation = 0;
  int _bytes = 0;

  bool _scrolling = false;
  bool _covered = false;
  bool get _paused => _covered || _scrolling;
  MediaSource? _videoSource;
  int _interruption = 0;

  void scrolling(bool active) {
    if (_scrolling == active) return;
    _scrolling = active;
    if (active) {
      _interruption++;
      unawaited(_videoSource?.close());
    } else {
      _pump();
    }
  }

  void covered(bool active) {
    _covered = active;
    if (active) {
      _interruption++;
      unawaited(_videoSource?.close());
    } else {
      _pump();
    }
  }

  void clear() {
    _scrolling = false;
    unawaited(_videoSource?.close());
    _generation++;
    while (_pending.isNotEmpty) {
      // stale requests complete without opening an sftp handle
      unawaited(_pending.removeFirst()());
    }
    releaseCache();
  }

  void releaseCache() {
    for (final image in _cache.values) {
      image?.dispose();
    }
    _cache.clear();
    _bytes = 0;
  }

  int _cost(ui.Image? image) =>
      image == null ? 0 : image.width * image.height * 4;

  ui.Image? cached(String path) {
    if (!_cache.containsKey(path)) return null;
    final image = _cache.remove(path);
    _cache[path] = image;
    return image?.clone();
  }

  Future<ui.Image?> load(
    RemoteFiles client,
    String path,
    int size,
    bool video,
    bool Function() visible,
  ) {
    final generation = _generation;
    final result = Completer<ui.Image?>();
    Future<void> request() async {
      if (generation != _generation || !visible()) {
        result.complete(null);
        return;
      }
      // another tile may have finished the same request while this one waited
      if (_cache.containsKey(path)) {
        result.complete(cached(path));
        return;
      }
      final interruption = _interruption;
      bool relevant() =>
          generation == _generation &&
          visible() &&
          interruption == _interruption;
      ui.Image? image;
      try {
        if (video) {
          final jpeg = await _video(client, path, size, relevant);
          if (jpeg != null && relevant()) {
            image = await _decode(jpeg);
          }
        } else {
          image = await _image(client, path, size, relevant);
        }
      } catch (_) {}
      if (generation != _generation || !visible()) {
        image?.dispose();
        result.complete(null);
        return;
      }
      if (interruption != _interruption) {
        image?.dispose();
        _pending.addFirst(request);
        return;
      }
      result.complete(image?.clone());
      _cache[path] = image;
      _bytes += _cost(image);
      while (_bytes > maxBytes || _cache.length > 64) {
        final old = _cache.remove(_cache.keys.first);
        _bytes -= _cost(old);
        old?.dispose();
      }
    }

    _pending.add(request);
    _pump();
    return result.future;
  }

  Future<void> _pump() async {
    if (_active) return;
    _active = true;
    try {
      while (!_paused && _pending.isNotEmpty) {
        await _pending.removeFirst()();
      }
    } finally {
      _active = false;
    }
  }

  Future<ui.Image?> _image(
    RemoteFiles client,
    String path,
    int size,
    bool Function() visible,
  ) async {
    final light = mode == PreviewMode.light;
    final preview = await client.preview(
      path,
      size,
      light: light,
      visible: visible,
    );
    if (preview == null || !visible()) return null;
    try {
      return await _decode(preview.bytes);
    } catch (_) {
      if (!preview.embedded || !visible()) return null;
      final full = await client.preview(
        path,
        size,
        light: light,
        visible: visible,
        embedded: false,
      );
      if (full == null || !visible()) return null;
      return _decode(full.bytes);
    }
  }

  Future<ui.Image> _decode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (w, h) => w >= h
          ? ui.TargetImageSize(width: w.clamp(1, edge).toInt())
          : ui.TargetImageSize(height: h.clamp(1, edge).toInt()),
    );
    try {
      return (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
  }

  Future<Uint8List?> _video(
    RemoteFiles client,
    String path,
    int size,
    bool Function() relevant,
  ) async {
    final source = await client.media(
      path,
      size,
      budget: mode == PreviewMode.light ? 512 * 1024 : 2 << 20,
    );
    try {
      if (!relevant()) return null;
      _videoSource = source;
      if (Platform.isAndroid || Platform.isIOS) {
        const channel = MethodChannel('ssh/thumbnail');
        return await channel
            .invokeMethod<Uint8List>('frame', {'url': source.url, 'edge': edge})
            .timeout(const Duration(seconds: 12));
      }
      final process = await Process.start('ffmpeg', [
        '-nostdin',
        '-loglevel',
        'error',
        '-threads',
        '1',
        '-protocol_whitelist',
        'http,tcp',
        '-format_whitelist',
        'mov,matroska,webm,avi,mpeg,flv,asf,mpegvideo',
        '-filter_threads',
        '1',
        '-i',
        source.url,
        '-frames:v',
        '1',
        '-an',
        '-vf',
        'scale=$edge:$edge:force_original_aspect_ratio=decrease',
        '-threads',
        '1',
        '-c:v',
        'mjpeg',
        '-f',
        'image2pipe',
        'pipe:1',
      ]);
      final timer = Timer(
        const Duration(seconds: 12),
        () => process.kill(ProcessSignal.sigkill),
      );
      try {
        unawaited(process.stderr.drain<void>());
        final output = BytesBuilder(copy: false);
        await process.stdout.forEach(output.add);
        final exit = await process.exitCode;
        return exit == 0 && output.length > 0 ? output.takeBytes() : null;
      } finally {
        timer.cancel();
      }
    } finally {
      _videoSource = null;
      await source.close();
    }
  }
}
