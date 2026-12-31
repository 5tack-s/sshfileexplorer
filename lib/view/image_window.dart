import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show PointerDownEvent, PointerUpEvent;
import 'package:flutter/material.dart';

import '../model/file.dart';
import '../strings.dart';

class ImageWindow extends StatefulWidget {
  const ImageWindow({
    super.key,
    required this.image,
    required this.onSwipe,
    this.preview,
  });
  final File image;
  final ValueChanged<int> onSwipe;
  final ui.Image? preview;

  @override
  State<ImageWindow> createState() => _ImageWindowState();
}

class _ImageWindowState extends State<ImageWindow> {
  final transform = TransformationController();
  ImageProvider<Object>? provider;
  bool original = false;
  final pointers = <int>{};
  Offset? swipeStart;

  bool get zoomed => transform.value.getMaxScaleOnAxis() > 1.01;

  // observe the raw pointer stream so InteractiveViewer retains pinch and pan
  void begin(PointerDownEvent event) {
    pointers.add(event.pointer);
    swipeStart = pointers.length == 1 && !zoomed ? event.position : null;
  }

  void finish(PointerUpEvent event) {
    pointers.remove(event.pointer);
    final start = swipeStart;
    swipeStart = null;
    if (start == null || zoomed || pointers.isNotEmpty) return;
    final delta = event.position - start;
    if (delta.dx.abs() >= 64 && delta.dx.abs() > delta.dy.abs() * 1.5) {
      widget.onSwipe(delta.dx < 0 ? 1 : -1);
    }
  }

  @override
  void dispose() {
    transform.dispose();
    provider?.evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final source = MemoryImage(widget.image.data as Uint8List);
    final screen = MediaQuery.sizeOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final edge = (screen.longestSide * ratio).ceil().clamp(1, 2048).toInt();
    final ImageProvider<Object> next;
    if (original) {
      next = source;
    } else {
      next = ResizeImage(
        source,
        width: edge,
        height: edge,
        policy: ResizeImagePolicy.fit,
      );
    }
    if (provider != next) provider?.evict();
    provider = next;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: begin,
      onPointerUp: finish,
      onPointerCancel: (event) {
        pointers.remove(event.pointer);
        swipeStart = null;
      },
      child: InteractiveViewer(
        transformationController: transform,
        onInteractionEnd: (_) {
          if (!original && transform.value.getMaxScaleOnAxis() > 1.25) {
            setState(() => original = true);
          }
        },
        child: SizedBox.expand(
          child: Image(
            image: next,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            frameBuilder: (_, child, frame, _) {
              if (frame != null || original) return child;
              return widget.preview == null
                  ? const Center(child: CircularProgressIndicator())
                  : RawImage(image: widget.preview, fit: BoxFit.contain);
            },
            errorBuilder: (_, _, _) => Center(
              child: Text(context.tr('Invalid image', 'Imagem inválida')),
            ),
          ),
        ),
      ),
    );
  }
}
