import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/controller/sftp_controller.dart';
import 'package:sshfileexplorer/service/sftp_service.dart';
import 'package:sshfileexplorer/view/explorer.dart';

class _Folders extends Fake implements SftpClient {
  final directory = SftpFileAttrs(mode: SftpFileMode.value(0x41ed));
  int rootReads = 0;
  bool closed = false;

  @override
  Future<String> absolute(String path) async => path;

  @override
  Future<SftpFileAttrs> stat(String path, {bool followLink = true}) async =>
      directory;

  @override
  Future<List<SftpName>> listdir(String path) async {
    if (path == '/') rootReads++;
    return List.generate(path == '/' ? 90 : 1, (i) => SftpName(
      filename: path == '/' ? 'folder-${i + 100}' : 'nested',
      longname: '',
      attr: directory,
    ));
  }

  @override
  Future<void> close() async {
    closed = true;
  }
}

class _Controller extends Fake implements SftpController {
  final client = _Folders();

  @override
  Future<SftpService> start() async => SftpService(client, '/');
}

void main() {
  for (final grid in [false, true]) {
    testWidgets('restore ${grid ? "grid" : "list"} after Up or system Back', (tester) async {
      final controller = _Controller();
      await tester.pumpWidget(MaterialApp(home: Explorer(sftp: controller)));
      await tester.pumpAndSettle();
      if (grid) {
        await tester.tap(find.byIcon(Icons.grid_view));
        await tester.pumpAndSettle();
      }
      await tester.enterText(find.byType(TextField), 'folder');
      await tester.pumpAndSettle();
      final view = grid ? find.byType(GridView) : find.byType(ListView);
      final scrollable = find.descendant(of: view, matching: find.byType(Scrollable)).first;
      await tester.scrollUntilVisible(find.text('folder-145'), 260, scrollable: scrollable);
      await tester.pumpAndSettle();
      final item = find.text('folder-145');
      final y = tester.getTopLeft(item).dy;
      for (final up in [true, false]) {
        await tester.tap(item);
        await tester.pumpAndSettle();
        expect(find.text('nested'), findsOneWidget);
        if (up) {
          await tester.tap(find.byIcon(Icons.arrow_upward));
        } else {
          // The toolbar arrow now asks to leave the entire explorer.
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.byType(AlertDialog), findsOneWidget);
          await tester.tap(find.text('Cancel'));
          await tester.pumpAndSettle();
          expect(find.text('nested'), findsOneWidget);
          expect(await tester.binding.handlePopRoute(), isTrue);
        }
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(item).dy, closeTo(y, 1));
        expect(find.text('folder'), findsOneWidget);
        expect(controller.client.rootReads, 1);
        expect(controller.client.closed, isFalse);
      }
    });
  }
}
