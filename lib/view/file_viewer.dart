import 'dart:ui' as ui;

import '../service/thumbnails.dart';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../model/file.dart';
import '../repository/sftp_repository.dart';
import '../service/file_actions.dart';
import '../service/sftp_service.dart';
import '../strings.dart';
import 'download.dart';
import 'image_window.dart';
import 'text_window.dart';
import 'video_window.dart';

enum _Decision { save, discard }

class FileViewer extends StatefulWidget {
  const FileViewer({
    super.key,
    required this.remote,
    required this.names,
    this.thumbnails,
    required this.initial,
    required this.onSaved,
  });

  final Thumbnails? thumbnails;
  final RemoteFiles remote;
  final List<String> names;
  final int initial;
  final VoidCallback onSaved;

  @override
  State<FileViewer> createState() => _FileViewerState();
}

class _FileViewerState extends State<FileViewer> {
  final editor = TextEditingController();
  final editing = FocusNode();
  final strip = ScrollController();
  final wheel = Stopwatch()..start();
  late int index;
  File? file;
  bool busy = false;
  int request = 0;
  ui.Image? placeholder;
  bool get saving => busy && file != null;
  bool dirty = false;
  bool prompting = false;
  String get name => widget.names[index];
  String get path => remotePath(widget.remote.current, name);

  @override
  void initState() {
    super.initState();
    index = widget.initial;
    editor.addListener(changed);
    load(index);
  }

  void changed() {
    final edited = file?.isText == true && editor.text != file?.data;
    if (dirty != edited) setState(() => dirty = edited);
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<bool> save() async {
    if (busy || !dirty) return false;
    setState(() => busy = true);
    final text = editor.text;
    try {
      final bytes = await widget.remote.saveText(path, file!.original!, text);
      if (!mounted) return false;
      file = File(path: path, data: text, original: bytes, type: FileType.text);
      dirty = editor.text != text;
      widget.onSaved();
      message(context.tr('Saved on server', 'Salvo no servidor'));
      return !dirty;
    } on RemoteChanged {
      if (mounted) {
        message(
          context.tr(
            'The server file changed. Your edits are still here.',
            'O arquivo mudou no servidor. Suas edições foram mantidas.',
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        message(
          context.tr(
            'Save failed. Check permissions and the 2 MiB limit.',
            'Falha ao salvar. Verifique as permissões e o limite de 2 MiB.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
    return false;
  }

  Future<bool> leave() async {
    if (saving || prompting) return false;
    if (!dirty) return true;
    prompting = true;
    final decision = await showDialog<_Decision>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('Save changes?', 'Salvar alterações?')),
        content: Text(name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: Text(c.tr('Cancel', 'Cancelar')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, _Decision.discard),
            child: Text(c.tr('Discard', 'Descartar')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, _Decision.save),
            child: Text(c.tr('Save', 'Salvar')),
          ),
        ],
      ),
    );
    prompting = false;
    if (!mounted || decision == null) return false;
    if (decision == _Decision.save) return save();
    return true;
  }

  Future<void> go(int target) async {
    if (target < 0 || target >= widget.names.length || target == index) return;
    if (await leave() && mounted) await load(target);
  }

  Future<void> load(int target) async {
    final ticket = ++request;
    bool cancelled() => !mounted || ticket != request;
    editing.unfocus();
    final previous = file?.data;
    if (previous is MediaSource) previous.closeIfUnattached();
    setState(() {
      busy = true;
      file = null;
      dirty = false;
      index = target;
      placeholder?.dispose();
      placeholder = widget.thumbnails?.cached(path);
    });
    editor.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !strip.hasClients) return;
      final position = strip.position;
      final center = (index + 0.5) * 144 - position.viewportDimension / 2;
      strip.jumpTo(center.clamp(0.0, position.maxScrollExtent).toDouble());
    });
    try {
      final selected = path;
      if (ticket > 1)
        await Future<void>.delayed(const Duration(milliseconds: 75));
      if (cancelled()) return;
      final opened = await widget.remote.open(selected, cancelled: cancelled);
      if (cancelled()) {
        final source = opened.data;
        if (source is MediaSource) await source.close();
        return;
      }
      file = opened;
      if (opened.isText) editor.text = opened.data as String;
    } catch (_) {
      // download and metadata remain available for unsupported formats
      if (!cancelled()) file = null;
    } finally {
      if (!cancelled()) setState(() => busy = false);
    }
  }

  Future<void> metadata() async {
    final selected = path;
    try {
      final attrs = await widget.remote.stat(selected);
      if (!mounted || path != selected) return;
      final modified = attrs.modifyTime;
      final mode = attrs.mode;
      final tr = context.tr;
      final lines = [
        selected,
        if (attrs.size != null) '${tr("Size", "Tamanho")}: ${attrs.size} bytes',
        if (modified != null)
          '${tr("Modified", "Modificação")}: ${DateTime.fromMillisecondsSinceEpoch(modified * 1000)}',
        if (mode != null)
          '${tr("Permissions", "Permissões")}: ${(mode.value & 4095).toRadixString(8)}',
        if (attrs.userID != null) 'UID: ${attrs.userID}',
        if (attrs.groupID != null) 'GID: ${attrs.groupID}',
      ];
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(tr('File details', 'Detalhes do arquivo')),
          content: SingleChildScrollView(
            child: SelectableText(lines.join('\n\n')),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: Text(tr('Close', 'Fechar')),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted)
        message(context.tr('Details unavailable', 'Detalhes indisponíveis'));
    }
  }

  KeyEventResult keyboard(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (event.logicalKey == LogicalKeyboardKey.keyS &&
        (keys.isControlPressed || keys.isMetaPressed) &&
        file?.isText == true) {
      save();
      return KeyEventResult.handled;
    }
    if (editing.hasFocus && !keys.isAltPressed) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      go(index - 1);
    } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      go(index + 1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void swipe(int direction) => go(index + direction);

  Widget content() {
    final current = file;
    if (current == null && busy && placeholder != null) {
      return Stack(
        fit: StackFit.expand,
        children: [
          RawImage(image: placeholder, fit: BoxFit.contain),
          const Align(
            alignment: Alignment.topCenter,
            child: LinearProgressIndicator(),
          ),
        ],
      );
    }
    if (current == null) {
      return Center(
        child: busy
            ? const CircularProgressIndicator()
            : Text(
                context.tr(
                  'Preview unavailable. You can still download this file.',
                  'Prévia indisponível. Você ainda pode baixar o arquivo.',
                ),
              ),
      );
    }
    return switch (current.type) {
      FileType.text => TextWindow(
        controller: editor,
        focus: editing,
        readOnly: busy,
      ),
      FileType.image => ImageWindow(
        key: ObjectKey(current),
        image: current,
        preview: placeholder,
        onSwipe: swipe,
      ),
      _ => VideoWindow(key: ObjectKey(current), video: current, onSwipe: swipe),
    };
  }

  Widget navigation() => SafeArea(
    top: false,
    child: Listener(
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent ||
            event.scrollDelta.dy == 0 ||
            wheel.elapsedMilliseconds < 240 ||
            saving)
          return;
        wheel.reset();
        go(index + event.scrollDelta.dy.sign.toInt());
      },
      child: SizedBox(
        height: 60,
        child: Row(
          children: [
            IconButton(
              tooltip: context.tr('Previous file', 'Arquivo anterior'),
              onPressed: saving || index == 0 ? null : () => go(index - 1),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: ListView.builder(
                controller: strip,
                scrollDirection: Axis.horizontal,
                itemExtent: 144,
                itemCount: widget.names.length,
                itemBuilder: (_, i) => Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 8,
                  ),
                  child: Material(
                    color: i == index
                        ? Theme.of(context).colorScheme.secondaryContainer
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                    child: InkWell(
                      onTap: saving ? null : () => go(i),
                      child: Center(
                        child: Text(
                          widget.names[i],
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: context.tr('Next file', 'Próximo arquivo'),
              onPressed: saving || index == widget.names.length - 1
                  ? null
                  : () => go(index + 1),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    return PopScope<void>(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (popped, _) async {
        if (!popped && await leave() && mounted) Navigator.of(context).pop();
      },
      child: Focus(
        autofocus: true,
        onKeyEvent: keyboard,
        child: Scaffold(
          appBar: AppBar(
            title: Text(dirty ? '* $name' : name),
            actions: [
              if (file?.isText == true)
                IconButton(
                  tooltip: tr('Save on server', 'Salvar no servidor'),
                  onPressed: dirty && !busy ? save : null,
                  icon: const Icon(Icons.save),
                ),
              IconButton(
                tooltip: tr(
                  'Download server file',
                  'Baixar arquivo do servidor',
                ),
                onPressed: busy
                    ? null
                    : () => downloadFile(context, widget.remote, path),
                icon: const Icon(Icons.download),
              ),
              IconButton(
                tooltip: tr('File details', 'Detalhes do arquivo'),
                onPressed: busy ? null : metadata,
                icon: const Icon(Icons.info_outline),
              ),
            ],
          ),
          body: content(),
          bottomNavigationBar: navigation(),
        ),
      ),
    );
  }

  @override
  void dispose() {
    final source = file?.data;
    if (source is MediaSource) source.closeIfUnattached();
    placeholder?.dispose();
    editor.dispose();
    editing.dispose();
    strip.dispose();
    super.dispose();
  }
}
