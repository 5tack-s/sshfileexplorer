import 'dart:async';
import 'dart:io' show Platform, Process, ProcessException, ProcessSignal;

import 'package:flutter/foundation.dart' show debugPrintSynchronously;
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../model/file.dart';
import '../repository/sftp_repository.dart';
import '../strings.dart';
import 'android_player.dart';

class VideoWindow extends StatefulWidget {
  const VideoWindow({super.key, required this.video, required this.onSwipe});
  final File video;
  final ValueChanged<int> onSwipe;

  @override
  State<VideoWindow> createState() => _VideoWindow();
}

class _VideoWindow extends State<VideoWindow> {
  bool get external => Platform.isLinux && widget.video.isVideo;
  Process? child;
  bool finished = false;
  double distance = 0;
  bool missingPlayer = false;
  Player? player;
  VideoController? controller;
  StreamSubscription<String>? errors;
  late final MediaSource source;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    source = widget.video.data as MediaSource;
    if (Platform.isAndroid) return;
    source.attach();
    if (external) {
      unawaited(playLinux());
      return;
    }
    try {
      debugPrintSynchronously('[media] creating player');
      MediaKit.ensureInitialized();
      final instance = Player(
        configuration: const PlayerConfiguration(bufferSize: 8 * 1024 * 1024),
      );
      player = instance;
      errors = instance.stream.error.listen((_) => fail('decoder'));
      debugPrintSynchronously('[media] creating video output');
      controller = VideoController(
        instance,
        configuration: Platform.isLinux
            ? const VideoControllerConfiguration(
                hwdec: 'no', enableHardwareAcceleration: false)
            : const VideoControllerConfiguration(),
      );
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted || failed) return;
        try {
          debugPrintSynchronously('[media] opening loopback stream');
          await instance.open(Media(source.url));
          debugPrintSynchronously('[media] open returned');
        } catch (error) {
          fail('open ${error.runtimeType}');
        }
      });
    } catch (error) {
      debugPrint('Media initialization failed: ${error.runtimeType}');
      failed = true;
    }
  }

  Future<void> playLinux() async {
    try {
      final process = await Process.start('mpv', [
        '--no-config',
        '--load-scripts=no',
        '--hwdec=no',
        '--force-window=yes',
        '--demuxer-max-bytes=8MiB',
        '--force-media-title=SSH File Explorer',
        '--playlist=-',
      ]);
      // Keep the loopback capability URL out of process listings and logs.
      unawaited(process.stdout.drain<void>());
      unawaited(process.stderr.drain<void>());
      if (!mounted) {
        await terminate(process);
        return;
      }
      child = process;
      process.stdin.writeln(source.url);
      await process.stdin.close();
      final code = await process.exitCode;
      child = null;
      if (!mounted) return;
      if (code != 0) {
        fail('mpv exit $code');
      } else {
        setState(() => finished = true);
      }
    } on ProcessException catch (error) {
      missingPlayer = error.errorCode == 2;
      fail('mpv startup ${error.errorCode}');
    } catch (error) {
      fail('mpv ${error.runtimeType}');
    }
  }

  Future<void> terminate(Process process) async {
    process.kill();
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } on TimeoutException {
      process.kill(ProcessSignal.sigkill);
    }
  }

  void fail(String stage) {
    if (!mounted || failed) return;
    debugPrint('Playback failed: $stage');
    setState(() => failed = true);
  }

  Future<void> shutdown() async {
    try {
      final process = child;
      if (process != null) await terminate(process);
      await errors?.cancel();
      await player?.dispose();
    } catch (error) {
      debugPrint('Player shutdown failed: ${error.runtimeType}');
    } finally {
      await source.close();
    }
  }

  @override
  void dispose() {
    if (!Platform.isAndroid) unawaited(shutdown());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Platform.isAndroid) {
      return AndroidPlayer(source: source, audio: widget.video.isAudio, wrapSurface: swipeArea);
    }
    return swipeArea(content(context));
  }

  Widget swipeArea(Widget child) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) => distance = 0,
      onHorizontalDragUpdate: (event) => distance += event.delta.dx,
      onHorizontalDragEnd: (event) {
        if (distance.abs() >= 64 ||
            (distance.abs() >= 20 && event.velocity.pixelsPerSecond.dx.abs() > 500)) {
          widget.onSwipe(distance < 0 ? 1 : -1);
        }
      },
      child: child,
    );
  }

  Widget content(BuildContext context) {
    if (failed) {
      return Center(child: Text(missingPlayer
          ? context.tr('Install mpv to play videos on Linux.',
              'Instale o mpv para reproduzir vídeos no Linux.')
          : context.tr('Playback failed', 'Falha na reprodução')));
    }
    if (finished) {
      return Center(child: FilledButton.icon(
        onPressed: () {
          setState(() => finished = false);
          unawaited(playLinux());
        },
        icon: const Icon(Icons.replay),
        label: Text(context.tr('Replay', 'Reproduzir novamente')),
      ));
    }
    if (external) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(context.tr('Video opens in mpv', 'O vídeo abre no mpv')),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.stop),
          label: Text(context.tr('Stop and return', 'Parar e voltar')),
        ),
      ]));
    }
    return SizedBox.expand(child: Video(controller: controller!));
  }
}
