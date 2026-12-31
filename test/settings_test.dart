import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/controller/language_controller.dart';
import 'package:sshfileexplorer/view/settings.dart';

void main() {
  testWidgets('switch languages, reload preference and return to device locale',
      (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.platformDispatcher.localesTestValue = const [Locale('pt', 'BR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    final language = LanguageController();
    await tester.pumpWidget(ValueListenableBuilder<AppLanguage>(
      valueListenable: language,
      builder: (_, choice, _) => MaterialApp(
        locale: choice.locale,
        supportedLocales: const [Locale('en'), Locale('pt', 'BR')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: Settings(language: language),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Configurações'), findsOneWidget);

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    final restored = LanguageController();
    await restored.load();
    expect(restored.value, AppLanguage.english);

    await tester.tap(find.text('Use device language'));
    await tester.pumpAndSettle();
    expect(find.text('Idioma'), findsOneWidget);
    await tester.tap(find.text('Português (Brasil)'));
    await tester.pumpAndSettle();
    await restored.load();
    expect(restored.value, AppLanguage.portuguese);
  });
}
