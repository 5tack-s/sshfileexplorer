import 'package:flutter/widgets.dart';
import '../repository/secure_storage.dart';

enum AppLanguage {
  system(null),
  english(Locale('en')),
  portuguese(Locale('pt', 'BR'));

  const AppLanguage(this.locale);
  final Locale? locale;
}

class LanguageController extends ValueNotifier<AppLanguage> {
  LanguageController() : super(AppLanguage.system);

  static const _storage = appSecureStorage;
  static const _key = 'settings_language';

  Future<void> load() async {
    try {
      final saved = await _storage.read(key: _key);
      value = AppLanguage.values.firstWhere(
        (language) => language.name == saved,
        orElse: () => AppLanguage.system,
      );
    } catch (_) {
      debugPrint('Could not load language preference');
    }
  }

  Future<void> select(AppLanguage language) async {
    await _storage.write(key: _key, value: language.name);
    value = language;
  }
}
