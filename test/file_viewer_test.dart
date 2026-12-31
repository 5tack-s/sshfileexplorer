import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/model/file.dart';
import 'package:sshfileexplorer/service/sftp_service.dart';
import 'package:sshfileexplorer/view/file_viewer.dart';

class _Files extends Fake implements SftpService {
  @override
  String get current => '/docs';

  @override
  Future<File> open(String path, {bool Function()? cancelled}) async => File(
    path: path, type: FileType.text, data: path, original: utf8.encode(path),
  );
}

class _DelayedFiles extends _Files {
  final first = Completer<File>();
  bool Function()? isCancelled;

  @override
  Future<File> open(String path, {bool Function()? cancelled}) {
    if (path == '/docs/slow') {
      isCancelled = cancelled;
      return first.future;
    }
    return super.open(path, cancelled: cancelled);
  }
}

void main() {
  testWidgets('skipping a pending file ignores its late response', (tester) async {
    final remote = _DelayedFiles();
    await tester.pumpWidget(MaterialApp(home: FileViewer(
      remote: remote, names: const ['slow', 'fast'], initial: 0, onSaved: () {},
    )));
    await tester.tap(find.byIcon(Icons.chevron_right));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(remote.isCancelled!(), isTrue);
    remote.first.complete(File(path: '/docs/slow', type: FileType.text, data: 'late'));
    await tester.pumpAndSettle();
    expect(find.text('/docs/fast'), findsOneWidget);
    expect(find.text('late'), findsNothing);
  });


  testWidgets('navigation follows the supplied order and protects unsaved edits',
      (tester) async {
    final remote = _Files();
    await tester.pumpWidget(MaterialApp(home: FileViewer(
      remote: remote, names: const ['z', 'a'], initial: 0, onSaved: () {},
    )));
    await tester.pumpAndSettle();
    expect(find.text('/docs/z'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(find.text('/docs/a'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('draft'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.chevron_left));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('/docs/z'), findsOneWidget);
  });
}
