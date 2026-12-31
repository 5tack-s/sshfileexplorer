import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../service/download_destination.dart';
import '../service/sftp_service.dart';
import '../strings.dart';

Future<void> downloadFile(BuildContext context, RemoteFiles remote, String path) async {
  final progress = ValueNotifier<int>(0);
  final navigator = Navigator.of(context, rootNavigator: true);
  final dialog = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(c.tr('Downloading', 'Baixando')),
        content: ValueListenableBuilder<int>(
          valueListenable: progress,
          builder: (_, percent, _) => LinearProgressIndicator(
            value: percent == 0 ? null : percent / 100,
          ),
        ),
      ),
    ),
  );
  final closed = navigator.push(dialog);
  String? local;
  var denied = false;
  try {
    local = await DownloadDestination.save(remote, path, (percent) {
      progress.value = percent;
    });
  } on PlatformException catch (error) {
    denied = error.code == 'denied';
  } catch (_) {
    local = null;
  } finally {
    if (dialog.isActive) navigator.removeRoute(dialog);
    await closed;
    progress.dispose();
  }
  if (!context.mounted) return;
  final message = denied
      ? context.tr('Allow storage access to save to Downloads.',
          'Permita o acesso ao armazenamento para salvar em Downloads.')
      : local == null
      ? context.tr('Download failed', 'Falha no download')
      : context.tr('Downloaded to $local', 'Arquivo baixado em $local');
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
