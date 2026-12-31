import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../controller/prober_controller.dart';
import '../service/discovery.dart';
import '../repository/server_repository.dart';
import '../strings.dart';
import 'keys_manager.dart';
import 'shell.dart';

class Menu extends StatefulWidget {
  const Menu({super.key, required this.pc});
  final ProberController pc;

  @override
  State<Menu> createState() => _Menu();
}

class _Menu extends State<Menu> {
  final username = TextEditingController();
  final host = TextEditingController();
  final port = TextEditingController(text: '22');
  final password = TextEditingController();
  String? selected;
  bool byKey = false;
  bool busy = false;
  final repository = ServerRepository();
  List<ServerProfile> saved = [];
  bool saving = false;
  bool searching = false;
  Set<Endpoint> servers = {};

  @override
  void initState() {
    super.initState();
    updateSaved();
    widget.pc.ps.keys.names().then(
      (names) {
        if (mounted && selected == null && names.isNotEmpty) {
          setState(() => selected = names.first);
        }
      },
      onError: (Object _) {
        if (mounted)
          message(
            context.tr(
              'Key storage unavailable',
              'Armazenamento de chaves indisponível',
            ),
          );
      },
    );
  }

  void message(String text) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> discover() async {
    setState(() {
      searching = true;
      servers = {};
    });
    try {
      final results = await nearby();
      if (!mounted || widget.pc.isOpen) return;
      servers = results;
      if (results.isEmpty) {
        message(
          context.tr(
            'No servers found. Enter a host below.',
            'Nenhum servidor encontrado. Informe o servidor abaixo.',
          ),
        );
      }
    } catch (_) {
      if (mounted && !widget.pc.isOpen) {
        message(
          context.tr(
            'Discovery failed. Enter a host below.',
            'Falha na busca. Informe o servidor abaixo.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => searching = false);
    }
  }

  ServerProfile? profile() {
    final user = username.text.trim();
    final address = host.text.trim();
    final number = int.tryParse(port.text);
    if (user.isEmpty ||
        address.isEmpty ||
        address.contains(RegExp(r'[\s/@]')) ||
        number == null ||
        number < 1 ||
        number > 65535 ||
        (byKey && selected == null)) {
      message(
        context.tr(
          'Check host, port, username and key selection.',
          'Verifique o servidor, a porta, o usuário e a chave selecionada.',
        ),
      );
      return null;
    }
    return (
      host: address,
      port: number,
      user: user,
      key: byKey ? selected : null,
    );
  }

  Future<void> updateSaved({bool save = false, ServerProfile? remove}) async {
    if (saving) return;
    final current = save ? profile() : null;
    if (save && current == null) return;
    setState(() => saving = true);
    try {
      if (current != null) await repository.save(current);
      if (remove != null) await repository.remove(remove);
      saved = await repository.load();
      if (mounted && save) {
        message(context.tr('Server saved', 'Servidor salvo'));
      }
    } catch (_) {
      if (mounted) {
        message(
          context.tr(
            'Could not access saved servers.',
            'Não foi possível acessar os servidores salvos.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void fill(String address, int number, {ServerProfile? savedProfile}) {
    password.clear();
    host.text = address;
    port.text = number.toString();
    if (savedProfile != null) {
      username.text = savedProfile.user;
      setState(() {
        byKey = savedProfile.key != null;
        selected = savedProfile.key;
      });
    }
  }

  Future<void> connect() async {
    final current = profile();
    if (current == null) return;
    setState(() => busy = true);
    try {
      final ok = current.key != null
          ? await widget.pc.connectKey(
              current.user,
              current.host,
              current.port,
              current.key!,
            )
          : await widget.pc.connectPassword(
              password.text,
              current.user,
              current.host,
              current.port,
            );
      if (!ok) throw const FormatException();
      if (mounted) password.clear();
    } catch (_) {
      if (mounted) {
        message(
          context.tr(
            'Connection failed. Check host, port and credentials.',
            'Falha na conexão. Verifique o servidor, a porta e as credenciais.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    for (final field in [username, host, port, password]) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pc = widget.pc;
    final tr = context.tr;
    return Scaffold(
      appBar: AppBar(
        title: const Text('SSH File Explorer'),
        actions: [
          IconButton(
            tooltip: tr('Settings', 'Configurações'),
            icon: const Icon(Icons.settings),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: pc,
        builder: (context, _) => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(24),
              children: [
                if (busy) const LinearProgressIndicator(),
                if (pc.isOpen) ...[
                  ListTile(
                    leading: const Icon(Icons.lock),
                    title: Text('${pc.ps.user?.username}@${pc.ps.user?.ip}'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.folder),
                    title: Text(tr('Files', 'Arquivos')),
                    onTap: () => context.push('/explorer'),
                  ),
                  ListTile(
                    leading: const Icon(Icons.terminal),
                    title: const Text('Terminal'),
                    onTap: () {
                      final client = pc.ps.session;
                      if (client != null) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => Shell(client)),
                        );
                      }
                    },
                  ),
                  OutlinedButton(
                    onPressed: pc.disconnect,
                    child: Text(tr('Disconnect', 'Desconectar')),
                  ),
                ] else ...[
                  if (saved.isNotEmpty)
                    ExpansionTile(
                      initiallyExpanded: true,
                      leading: const Icon(Icons.bookmarks_outlined),
                      title: Text(tr('Saved servers', 'Servidores salvos')),
                      children: [
                        for (final item in saved)
                          ListTile(
                            title: Text(
                              '${item.user}@${item.host}:${item.port}',
                            ),
                            subtitle: Text(item.key ?? tr('Password', 'Senha')),
                            onTap: busy
                                ? null
                                : () => fill(
                                    item.host,
                                    item.port,
                                    savedProfile: item,
                                  ),
                            trailing: IconButton(
                              tooltip: tr('Forget server', 'Esquecer servidor'),
                              icon: const Icon(Icons.bookmark_remove_outlined),
                              onPressed: busy || saving
                                  ? null
                                  : () => updateSaved(remove: item),
                            ),
                          ),
                      ],
                    ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.wifi_find),
                    onPressed: busy || searching ? null : discover,
                    label: Text(
                      searching
                          ? tr('Searching…', 'Buscando…')
                          : tr(
                              'Find nearby servers',
                              'Buscar servidores próximos',
                            ),
                    ),
                  ),
                  for (final server in servers)
                    ListTile(
                      title: Text('${server.host}:${server.port}'),
                      onTap: busy ? null : () => fill(server.host, server.port),
                    ),
                  const SizedBox(height: 16),
                  Text(
                    tr('Manual connection', 'Conexão manual'),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  for (final (field, label) in [
                    (host, tr('Host', 'Servidor')),
                    (port, tr('Port', 'Porta')),
                    (username, tr('Username', 'Usuário')),
                  ])
                    TextField(
                      controller: field,
                      enabled: !busy,
                      decoration: InputDecoration(labelText: label),
                    ),
                  SwitchListTile(
                    title: Text(tr('Use SSH key', 'Usar chave SSH')),
                    value: byKey,
                    onChanged: busy ? null : (v) => setState(() => byKey = v),
                  ),
                  if (byKey)
                    ListTile(
                      leading: const Icon(Icons.key),
                      title: Text(
                        selected ?? tr('Select key', 'Selecionar chave'),
                      ),
                      onTap: busy
                          ? null
                          : () async {
                              final key = await Navigator.push<String>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => KeysManager(pc, selected),
                                ),
                              );
                              if (mounted && key != null)
                                setState(() => selected = key);
                            },
                    )
                  else
                    TextField(
                      controller: password,
                      obscureText: true,
                      enabled: !busy,
                      decoration: InputDecoration(
                        labelText: tr('Password', 'Senha'),
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: busy ? null : connect,
                    child: Text(tr('Connect', 'Conectar')),
                  ),
                  TextButton.icon(
                    onPressed: busy || saving
                        ? null
                        : () => updateSaved(save: true),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(tr('Save server', 'Salvar servidor')),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
