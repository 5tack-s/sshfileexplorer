import 'package:flutter/material.dart';

import '../controller/language_controller.dart';
import '../strings.dart';

class Settings extends StatefulWidget {
  const Settings({super.key, required this.language});

  final LanguageController language;

  @override
  State<Settings> createState() => _SettingsState();
}

class _SettingsState extends State<Settings> {
  bool saving = false;

  Future<void> select(AppLanguage choice) async {
    if (saving || choice == widget.language.value) return;
    setState(() => saving = true);
    try {
      await widget.language.select(choice);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(context.tr(
            'Could not save language. Try again.',
            'Não foi possível salvar o idioma. Tente novamente.',
          )),
        ));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Settings', 'Configurações'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(context.tr('Language', 'Idioma'),
                    style: Theme.of(context).textTheme.titleLarge),
              ),
              for (final choice in AppLanguage.values)
                ListTile(
                  title: Text(switch (choice) {
                    AppLanguage.system => context.tr(
                        'Use device language', 'Usar idioma do dispositivo'),
                    AppLanguage.english => 'English',
                    AppLanguage.portuguese => 'Português (Brasil)',
                  }),
                  selected: choice == widget.language.value,
                  trailing: choice == widget.language.value
                      ? const Icon(Icons.check)
                      : null,
                  onTap: saving ? null : () => select(choice),
                ),
              if (saving) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}
