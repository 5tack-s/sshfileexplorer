import 'package:flutter_localizations/flutter_localizations.dart';
import "package:flutter/material.dart";
import 'package:go_router/go_router.dart';
import 'package:sshfileexplorer/controller/sftp_controller.dart';
import 'package:sshfileexplorer/view/explorer.dart';
import 'package:sshfileexplorer/view/navigator_key.dart';

import '../controller/prober_controller.dart';
import '../controller/language_controller.dart';
import 'menu.dart';
import 'settings.dart';

class Start extends StatelessWidget {
  Start({super.key, required this.pc, required this.sftp, required this.language}) {
    _router = GoRouter(
      navigatorKey: navigatorKey,
      routes: <RouteBase>[
        GoRoute(
          path: '/',
          builder: (BuildContext context, GoRouterState state) {
            return Menu(pc: pc);
          },
        ),
        GoRoute(
          path: '/settings',
          builder: (_, _) => Settings(language: language),
        ),
        GoRoute(
          path: '/explorer',
          builder: (BuildContext context, GoRouterState state) {
            return Explorer(sftp: sftp);
          },
        ),
      ],
    );
  }

  final LanguageController language;
  final ProberController pc;
  final SftpController sftp; //though this one depends on the probeservice
  late final GoRouter _router;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppLanguage>(
      valueListenable: language,
      builder: (_, choice, _) => MaterialApp.router(
        locale: choice.locale,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale("en"), Locale("pt", "BR")],
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(
            seedColor: Colors.blue,
            brightness: Brightness.dark,
          ),
        ),
        routerConfig: _router,
      ),
    );
  }
}
