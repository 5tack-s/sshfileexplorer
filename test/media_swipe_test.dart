import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/model/file.dart';
import 'package:sshfileexplorer/view/image_window.dart';

void main() {
  testWidgets('only horizontal single-finger swipes at normal zoom navigate',
      (tester) async {
    final steps = <int>[];
    final image = File(
      path: '/image.png',
      type: FileType.image,
      data: base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
        '+A8AAQUBAScY42YAAAAASUVORK5CYII=',
      ),
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ImageWindow(image: image, onSwipe: steps.add)),
    ));
    final surface = find.byType(InteractiveViewer);
    await tester.tap(surface);
    await tester.drag(surface, const Offset(0, 130));
    await tester.drag(surface, const Offset(12, 0));
    expect(steps, isEmpty);

    await tester.drag(surface, const Offset(-150, 0));
    await tester.drag(surface, const Offset(150, 0));
    expect(steps, [1, -1]);

    final viewer = tester.widget<InteractiveViewer>(surface);
    viewer.transformationController!.value = Matrix4.diagonal3Values(2, 2, 1);
    await tester.pump();
    await tester.drag(surface, const Offset(-150, 0));
    expect(steps, [1, -1]);
  });
}
