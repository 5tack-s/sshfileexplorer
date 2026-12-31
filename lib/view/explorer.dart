import 'download.dart';
import 'file_viewer.dart';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../controller/sftp_controller.dart';
import '../service/sftp_service.dart';
import '../strings.dart';
import '../controller/directory_view.dart';
import '../service/thumbnails.dart';
import 'file_preview.dart';

typedef _Folder = ({
  RemoteFiles remote,
  List<SftpName> entries,
  bool grid,
  SortBy sort,
  bool descending,
  PreviewMode mode,
});

class Explorer extends StatefulWidget {
  const Explorer({super.key, required this.sftp}) : _folder = null;
  const Explorer._child({required this.sftp, required _Folder folder})
    : _folder = folder;

  final SftpController sftp;
  final _Folder? _folder;

  @override
  State<Explorer> createState() => _Explorer();
}

class _Explorer extends State<Explorer> {
  RemoteFiles? service;
  List<SftpName> entries = [];
  bool busy = false;
  final search = TextEditingController();
  final thumbnails = Thumbnails();
  bool grid = false;
  bool descending = false;
  SortBy sort = SortBy.name;
  int revision = 0;
  (int, String, SortBy, bool)? _lastFilter;
  List<SftpName> _filtered = [];

  @override
  void initState() {
    super.initState();
    final folder = widget._folder;
    if (folder == null) {
      visit('.');
    } else {
      service = folder.remote;
      entries = folder.entries;
      grid = folder.grid;
      sort = folder.sort;
      descending = folder.descending;
      thumbnails.mode = folder.mode;
    }
  }

  Future<void> confirmExit() async {
    final tr = context.tr;
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          tr('Leave the file explorer?', 'Sair do explorador de arquivos?'),
        ),
        content: Text(
          tr(
            'Return to the connection screen and keep the SSH session open?',
            'Voltar à tela de conexão e manter a sessão SSH aberta?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(tr('Cancel', 'Cancelar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(tr('Leave', 'Sair')),
          ),
        ],
      ),
    );
    if (mounted && leave == true) context.go('/');
  }

  Future<void> visit(String name) async {
    if (busy) return;
    if (name == '..' && widget._folder != null) {
      Navigator.of(context).pop();
      return;
    }
    thumbnails.covered(true);
    final visible = _filtered;
    setState(() => busy = true);
    try {
      final remote = service ?? await widget.sftp.start();
      if (!mounted) {
        if (widget._folder == null) remote.close();
        return;
      }
      service = remote;
      final path = remotePath(remote.current, name);
      if (!visible.any((e) => e.filename == name && e.attr.isFile) &&
          (await remote.stat(path)).isDirectory) {
        if (name != '.' && name != '..') {
          // Share the SFTP channel, but give each route its own working path.
          final child = remote.child();
          final listing = await child.list(path);
          if (!mounted) return;
          final folder = (
            remote: child,
            entries: listing,
            grid: grid,
            sort: sort,
            descending: descending,
            mode: thumbnails.mode,
          );
          FocusScope.of(context).unfocus();
          thumbnails.releaseCache();
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  Explorer._child(sftp: widget.sftp, folder: folder),
            ),
          );
          return;
        }
        final previous = remote.current;
        final next = await remote.list(path);
        if (!mounted) return;
        if (previous != remote.current) search.clear();
        thumbnails.clear();
        revision++;
        entries = next;
      } else {
        if (!mounted) return;
        final names = [
          for (final item in visible)
            if (item.attr.isFile || item.filename == name) item.filename,
        ];
        var changed = false;
        await Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => FileViewer(
              thumbnails: thumbnails,
              remote: remote,
              names: names,
              initial: names.indexOf(name),
              onSaved: () => changed = true,
            ),
          ),
        );
        if (mounted && changed) {
          entries = await remote.list(remote.current);
          revision++;
        }
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Cannot open item. Check access, format and size.',
                'Não foi possível abrir. Verifique o acesso, o formato e o tamanho.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        thumbnails.covered(false);
        setState(() => busy = false);
      }
    }
  }

  @override
  void dispose() {
    search.dispose();
    thumbnails.covered(true);
    thumbnails.clear();
    if (widget._folder == null) service?.close();
    super.dispose();
  }

  String sortLabel(SortBy value) => switch (value) {
    SortBy.name => context.tr('Name', 'Nome'),
    SortBy.size => context.tr('Size', 'Tamanho'),
    SortBy.modified => context.tr('Modified', 'Modificação'),
    SortBy.type => context.tr('Type', 'Tipo'),
  };

  String? details(SftpName entry) {
    final modified = entry.attr.modifyTime;
    if (sort == SortBy.modified && modified != null) {
      return MaterialLocalizations.of(
        context,
      ).formatCompactDate(DateTime.fromMillisecondsSinceEpoch(modified * 1000));
    }
    final bytes = entry.attr.size;
    if (entry.attr.isDirectory || bytes == null) return null;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1048576) return '${(bytes / 1024).toStringAsFixed(1)} KiB';
    return '${(bytes / 1048576).toStringAsFixed(1)} MiB';
  }

  Widget tile(SftpName entry) {
    final preview = FilePreview(
      key: ValueKey((revision, thumbnails.mode, entry.filename)),
      entry: entry,
      remote: service!,
      thumbnails: thumbnails,
    );
    final info = details(entry);
    final tap = busy ? null : () => visit(entry.filename);
    final download = entry.attr.isFile
        ? IconButton(
            tooltip: context.tr('Download', 'Baixar'),
            icon: const Icon(Icons.download_outlined),
            onPressed: busy
                ? null
                : () => downloadFile(
                    context,
                    service!,
                    remotePath(service!.current, entry.filename),
                  ),
          )
        : null;
    final title = Tooltip(
      message: entry.filename,
      child: Text(
        entry.filename,
        maxLines: grid ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        textAlign: grid ? TextAlign.center : null,
      ),
    );
    if (!grid) {
      return ListTile(
        leading: SizedBox.square(dimension: 48, child: preview),
        title: title,
        trailing: download,
        subtitle: info == null ? null : Text(info),
        onTap: tap,
      );
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    preview,
                    if (download != null)
                      Align(
                        alignment: Alignment.topRight,
                        child: Material(
                          color: Colors.black54,
                          shape: const CircleBorder(),
                          child: download,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              title,
              if (info != null)
                Text(info, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final filter = (revision, search.text, sort, descending);
    if (_lastFilter != filter) {
      thumbnails.scrolling(false);
      _filtered = directoryView<SftpName>(
        entries,
        (e) => (
          name: e.filename,
          folder: e.attr.isDirectory,
          size: e.attr.size,
          modified: e.attr.modifyTime,
        ),
        query: search.text,
        sort: sort,
        descending: descending,
      );
      _lastFilter = filter;
    }
    final items = _filtered;
    final resultsKey = ValueKey(filter);
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: confirmExit),
        title: Text(tr('Files', 'Arquivos')),
        actions: [
          IconButton(
            tooltip: tr('Parent folder', 'Pasta superior'),
            onPressed:
                busy ||
                    service == null ||
                    (widget._folder == null && service?.current == '/')
                ? null
                : () => visit('..'),
            icon: const Icon(Icons.arrow_upward),
          ),
          IconButton(
            tooltip: tr('Refresh', 'Atualizar'),
            onPressed: busy ? null : () => visit('.'),
            icon: const Icon(Icons.refresh),
          ),
          PopupMenuButton<PreviewMode>(
            icon: Icon(
              thumbnails.mode == PreviewMode.icons
                  ? Icons.hide_image_outlined
                  : Icons.photo_library_outlined,
            ),
            tooltip: tr('Previews', 'Prévias'),
            initialValue: thumbnails.mode,
            onSelected: (mode) {
              if (mode == thumbnails.mode) return;
              setState(() {
                thumbnails.clear();
                thumbnails.mode = mode;
              });
            },
            itemBuilder: (_) => [
              for (final mode in PreviewMode.values)
                CheckedPopupMenuItem(
                  value: mode,
                  checked: mode == thumbnails.mode,
                  child: Text(switch (mode) {
                    PreviewMode.light => tr('Light previews', 'Prévias leves'),
                    PreviewMode.full => tr(
                      'Full previews',
                      'Prévias completas',
                    ),
                    PreviewMode.icons => tr('Icons only', 'Apenas ícones'),
                  }),
                ),
            ],
          ),
          IconButton(
            tooltip: grid ? tr('List view', 'Lista') : tr('Grid view', 'Grade'),
            icon: Icon(grid ? Icons.view_list : Icons.grid_view),
            onPressed: () {
              thumbnails.scrolling(false);
              setState(() => grid = !grid);
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: SelectableText(service?.current ?? ''),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 4, 8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: search,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: tr(
                        'Search this folder',
                        'Pesquisar nesta pasta',
                      ),
                      prefixIcon: const Icon(Icons.search),
                      border: const OutlineInputBorder(),
                      isDense: true,
                      suffixIcon: search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: tr('Clear search', 'Limpar pesquisa'),
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(search.clear),
                            ),
                    ),
                  ),
                ),
                PopupMenuButton<SortBy>(
                  tooltip: tr('Sort by', 'Ordenar por'),
                  initialValue: sort,
                  icon: const Icon(Icons.sort),
                  onSelected: (value) => setState(() => sort = value),
                  itemBuilder: (_) => [
                    for (final value in SortBy.values)
                      CheckedPopupMenuItem(
                        value: value,
                        checked: sort == value,
                        child: Text(sortLabel(value)),
                      ),
                  ],
                ),
                IconButton(
                  tooltip: descending
                      ? tr('Ascending', 'Crescente')
                      : tr('Descending', 'Decrescente'),
                  icon: Icon(descending ? Icons.south : Icons.north),
                  onPressed: () => setState(() => descending = !descending),
                ),
              ],
            ),
          ),
          if (busy) const LinearProgressIndicator(),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (event) {
                if (event.depth == 0) {
                  if (event is ScrollStartNotification)
                    thumbnails.scrolling(true);
                  if (event is ScrollEndNotification)
                    thumbnails.scrolling(false);
                }
                return false;
              },
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        busy
                            ? ''
                            : search.text.trim().isEmpty
                            ? tr('Empty folder', 'Pasta vazia')
                            : tr('No matches', 'Nenhum resultado'),
                      ),
                    )
                  : grid
                  ? GridView.builder(
                      key: resultsKey,
                      cacheExtent: 0,
                      padding: const EdgeInsets.all(8),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 200,
                            mainAxisExtent: 208,
                          ),
                      itemCount: items.length,
                      itemBuilder: (_, i) => tile(items[i]),
                    )
                  : ListView.builder(
                      key: resultsKey,
                      cacheExtent: 0,
                      itemCount: items.length,
                      itemBuilder: (_, i) => tile(items[i]),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
