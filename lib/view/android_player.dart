import 'dart:async';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../repository/sftp_repository.dart';
import '../strings.dart';

class AndroidPlayer extends StatefulWidget {
  const AndroidPlayer({super.key, required this.source, required this.audio,
      required this.wrapSurface});
  final MediaSource source;
  final bool audio;
  final Widget Function(Widget) wrapSurface;

  @override
  State<AndroidPlayer> createState() => _AndroidPlayerState();
}

class _AndroidPlayerState extends State<AndroidPlayer> {
  late final VideoPlayerController player;
  bool failed = false;

  @override
  void initState() {
    super.initState();
    widget.source.attach();
    player = VideoPlayerController.networkUrl(Uri.parse(widget.source.url));
    unawaited(start());
  }

  Future<void> start() async {
    try {
      await player.initialize().timeout(const Duration(seconds: 20));
      if (mounted) await player.play();
    } catch (error) {
      debugPrint('Android playback failed: ${error.runtimeType}');
      if (mounted) setState(() => failed = true);
    }
  }

  @override
  void dispose() {
    final source = widget.source;
    unawaited(player.dispose().whenComplete(source.close));
    super.dispose();
  }

  String time(Duration duration) =>
      '${duration.inMinutes}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<VideoPlayerValue>(
    valueListenable: player,
    child: widget.audio
        ? const Icon(Icons.audiotrack, size: 64)
        : VideoPlayer(player),
    builder: (context, value, surface) {
      if (failed || value.hasError) {
        return Center(child: Text(context.tr(
          'Playback failed. Try downloading this file.',
          'Falha na reprodução. Tente baixar o arquivo.')));
      }
      if (!value.isInitialized) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(children: [
        Expanded(child: widget.wrapSurface(Stack(alignment: Alignment.center, children: [
          Center(child: AspectRatio(aspectRatio: value.aspectRatio, child: surface)),
          if (value.isBuffering) const CircularProgressIndicator(),
        ]))),
        Row(children: [
          IconButton(
            onPressed: value.isPlaying ? player.pause : player.play,
            icon: Icon(value.isPlaying ? Icons.pause : Icons.play_arrow),
          ),
          Text(time(value.position)),
          Expanded(child: VideoProgressIndicator(player,
              allowScrubbing: true, padding: const EdgeInsets.all(12))),
          Text(time(value.duration)),
          const SizedBox(width: 12),
        ]),
      ]);
    },
  );
}
