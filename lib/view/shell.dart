import 'dart:async';
import 'dart:convert';

import '../service/ssh_worker.dart';
import 'package:flutter/material.dart';
import 'package:xterm/xterm.dart';

import '../service/terminal_queries.dart';
import '../service/terminal_output.dart';
import '../strings.dart';

class Shell extends StatefulWidget {
  const Shell(this.client, {super.key});
  final SshWorker client;

  @override
  State<Shell> createState() => _Shell();
}

class _Shell extends State<Shell> {
  Terminal terminal = Terminal(maxLines: 2000);
  WorkerShell? session;
  String? failure;
  int? exitCode;
  bool ended = false;
  int width = 0;
  int height = 0;

  @override
  void initState() {
    super.initState();
    start();
  }

  void resize(int columns, int rows, int x, int y) {
    if (columns < 1 || rows < 1) return;
    width = x;
    height = y;
    session?.resizeTerminal(columns, rows, x, y);
  }

  Future<void> start() async {
    final screen = terminal;
    screen.onResize = resize;
    var stage = 'PTY';
    try {
      final channel = await widget.client.shell();
      if (!mounted) {
        channel.close();
        return;
      }
      session = channel;
      stage = 'I/O';
      void send(String text) {
        if (mounted && session == channel) channel.write(utf8.encode(text));
      }
      screen.onOutput = send;
      resize(screen.viewWidth, screen.viewHeight, width, height);
      Future<void> consume(Stream<List<int>> stream) async {
        const theme = TerminalThemes.defaultTheme;
        final queries = TerminalQueries(
          reply: send,
          dimensions: () => (width, height),
          foreground: theme.foreground.toARGB32(),
          background: theme.background.toARGB32(),
        );
        await for (final text in queries.decode(stream)) {
          if (!mounted || session != channel) break;
          writeTerminalOutput(screen.write, text, (stack) {
            debugPrint('SSH terminal renderer RangeError\n$stack');
          });
        }
      }

      await Future.wait([consume(channel.stdout), consume(channel.stderr)],
          eagerError: true);
      exitCode = channel.exitCode;
    } catch (error, stack) {
      failure = '$stage · ${error.runtimeType}';
      debugPrint('SSH shell $failure\n$stack');
    } finally {
      screen.onOutput = null;
      screen.onResize = null;
      final old = session;
      session = null;
      old?.close();
      if (mounted) setState(() => ended = true);
    }
  }

  void retry() {
    setState(() {
      terminal = Terminal(maxLines: 2000);
      failure = null;
      exitCode = null;
      ended = false;
    });
    start();
  }

  @override
  void dispose() {
    session?.close();
    session = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tr = context.tr;
    final reason = failure != null
        ? tr('Shell error ($failure)', 'Erro no terminal ($failure)')
        : tr('Shell exited', 'Terminal encerrado') +
            (exitCode == null ? '' : ' ($exitCode)');
    return Scaffold(
      appBar: AppBar(title: const Text('Terminal')),
      body: SafeArea(child: Column(children: [
        if (ended)
          ListTile(
            title: Text(reason),
            trailing: TextButton.icon(
              onPressed: retry,
              icon: const Icon(Icons.refresh),
              label: Text(tr('Reopen', 'Reabrir')),
            ),
          ),
        Expanded(child: TerminalView(terminal,
            key: ObjectKey(terminal), autofocus: true)),
      ])),
    );
  }
}
