import 'package:awesome_notifications/awesome_notifications.dart';
import 'package:sshfileexplorer/controller/prober_controller.dart';
import 'package:sshfileexplorer/controller/sftp_controller.dart';
import 'package:flutter/services.dart';

import 'controller/language_controller.dart';
import 'view/start.dart';
import 'service/prober_service.dart';

import 'dart:io';

import "package:flutter/material.dart";

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final language = LanguageController();
  await language.load();
  final pc = ProberController();
  final sftp = SftpController(pc.ps);

  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

  if (Platform.isAndroid ||
      Platform.isIOS ||
      Platform.isLinux ||
      Platform.isWindows ||
      Platform.isMacOS) {
    try {
      final locale =
          language.value.locale ??
          WidgetsBinding.instance.platformDispatcher.locale;
      final pt = locale.languageCode == 'pt';
      await AwesomeNotifications().initialize(null, [
        NotificationChannel(
          channelKey: 'ssh_channel',
          channelName: pt ? 'Conexão SSH' : 'SSH connection',
          channelDescription: pt
              ? 'Estado da conexão SSH'
              : 'SSH connection status',
          defaultColor: const Color.fromARGB(255, 9, 107, 8),
          ledColor: Colors.white,
          playSound: false,
          enableVibration: false,
        ),
      ]);
      // a new engine has no ssh worker even if Android kept the notification.
      await AwesomeNotifications().cancel(ProberService.statusNotificationId);
    } catch (_) {
      debugPrint('Notifications unavailable');
    }
  }
  runApp(Start(pc: pc, sftp: sftp, language: language));
}
