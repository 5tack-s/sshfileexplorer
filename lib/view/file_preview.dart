import 'dart:async';
import 'dart:ui' as ui;

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';

import '../model/file.dart';
import '../service/sftp_service.dart';
import '../service/thumbnails.dart';

class FilePreview extends StatefulWidget {
  const FilePreview({
    super.key,
    required this.entry,
    required this.remote,
    required this.thumbnails,
  });

  final SftpName entry;
  final RemoteFiles remote;
  final Thumbnails thumbnails;

  @override
  State<FilePreview> createState() => _FilePreview();
}

class _FilePreview extends State<FilePreview> {
  late final type = classify(widget.entry.filename);
  ui.Image? preview;
  Timer? delay;

  @override
  void initState() {
    super.initState();
    if (widget.thumbnails.mode == PreviewMode.icons) return;
    final entry = widget.entry;
    final size = entry.attr.size ?? 0;
    if (entry.attr.isFile && size > 0 &&
        (type == FileType.video || type == FileType.image)) {
      final remote = widget.remote;
      final path = remotePath(remote.current, entry.filename);
      preview = widget.thumbnails.cached(path);
      if (preview != null) return;
      final wait = widget.thumbnails.mode == PreviewMode.light
          ? const Duration(milliseconds: 400) : const Duration(milliseconds: 180);
      delay = Timer(wait, () async {
        final image = await widget.thumbnails.load(
          remote, path, size, type == FileType.video, () => mounted,
        );
        if (!mounted) {
          image?.dispose();
        } else if (image != null) {
          setState(() => preview = image);
        }
      });
    }
  }

  @override
  void dispose() {
    delay?.cancel();
    preview?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final icon = widget.entry.attr.isDirectory ? Icons.folder : switch (type) {
      FileType.image => Icons.image_outlined,
      FileType.video => Icons.movie_outlined,
      FileType.audio => Icons.audiotrack,
      FileType.text => Icons.insert_drive_file_outlined,
    };
    final fallback = Center(child: Icon(icon, size: 32));
    if (preview == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Stack(fit: StackFit.expand, children: [
        RawImage(image: preview, fit: BoxFit.cover, filterQuality: FilterQuality.low),
        if (type == FileType.video)
          const Center(child: Icon(Icons.play_circle_fill, color: Colors.white,
              shadows: [Shadow(blurRadius: 6)])),
      ]),
    );
  }
}
