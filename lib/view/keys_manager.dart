import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../controller/prober_controller.dart';
import '../strings.dart';

class KeysManager extends StatefulWidget {
  const KeysManager(this.pc, this.selected, {super.key});
  final ProberController pc;
  final String? selected;

  @override
  State<KeysManager> createState() => _KeysManager();
}

class _KeysManager extends State<KeysManager> {
  final name = TextEditingController();
  List<String> names = [];
  bool busy = true;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load({bool generate = false, String? copy}) async {
    setState(() => busy = true);
    try {
      final ps = widget.pc.ps;
      if (generate) {
        await ps.generateKeypair(name.text.trim());
        name.clear();
      }
      if (copy != null) {
        await Clipboard.setData(ClipboardData(text: await ps.keys.part(copy, 1)));
      }
      names = await ps.keys.names();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(context.tr(
          'Check secure storage and choose a unique name (letters, digits, _ or -).',
          'Verifique o armazenamento seguro e escolha um nome único (letras, números, _ ou -).'))));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Select key pair', 'Selecionar par de chaves'))),
    body: ListView(padding: const EdgeInsets.all(20), children: [
      TextField(controller: name, enabled: !busy, maxLength: 48,
        decoration: InputDecoration(labelText: context.tr('New key name', 'Nome da nova chave'))),
      FilledButton(onPressed: busy ? null : () => load(generate: true),
        child: Text(context.tr('Generate Ed25519 pair', 'Gerar par Ed25519'))),
      if (busy) const LinearProgressIndicator(),
      for (final key in names)
        ListTile(title: Text(key), selected: key == widget.selected,
          leading: const Icon(Icons.key),
          onTap: busy ? null : () => Navigator.pop(context, key),
          trailing: IconButton(icon: const Icon(Icons.copy),
            tooltip: context.tr('Copy public key', 'Copiar chave pública'),
            onPressed: busy ? null : () => load(copy: key))),
    ]),
  );
}
