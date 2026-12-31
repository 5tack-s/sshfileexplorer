import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/service/terminal_queries.dart';
import 'package:sshfileexplorer/service/terminal_output.dart';
import 'package:xterm/xterm.dart';

void main() {
  test('display errors do not drop subsequent shell output', () {
    final output = <String>[];
    final errors = <StackTrace>[];
    void render(String chunk) {
      if (chunk == 'bad') throw RangeError('invalid terminal offset');
      output.add(chunk);
    }
    for (final chunk in ['bad', 'prompt']) {
      writeTerminalOutput(render, chunk, errors.add);
    }
    expect(errors, hasLength(1));
    expect(output, ['\x1b[0m\x1b[?25h', 'prompt']);
  });

  test('Fastfetch color blocks and resets on a narrow terminal', () async {
    final terminal = Terminal()..resize(24, 12);
    final queries = TerminalQueries(
      reply: (_) {}, dimensions: () => (240, 180),
      foreground: 0xffffffff, background: 0xff000000,
    );
    final output = [
      for (final base in [40, 100]) ...[
        for (var i = 0; i < 8; i++) '\x1b[${base + i}m   ',
        '\x1b[m\r\n',
      ],
      '\x1b[?25hprompt',
    ].join();
    final stream = Stream<Uint8List>.fromIterable(
      utf8.encode(output).map((b) => Uint8List.fromList([b])),
    );
    final rendered = StringBuffer();
    await for (final text in queries.decode(stream)) {
      rendered.write(text);
      terminal.write(text);
    }
    expect(rendered.toString(), output.replaceAll('\x1b[m', '\x1b[0m'));
  });

  test('SSH byte packets preserve split UTF-8 and terminal commands', () async {
    final replies = <String>[];
    final queries = TerminalQueries(
      reply: replies.add, dimensions: () => (720, 360),
      foreground: 0xffffffff, background: 0xff000000,
    );
    final input = Stream<Uint8List>.fromIterable(
      utf8.encode('Olá\x1b[14t\x1b[?25h').map((b) => Uint8List.fromList([b])),
    );
    expect(await queries.decode(input).join(), 'Olá\x1b[?25h');
    expect(replies, ['\x1b[4;360;720t']);
  });

  test('Fastfetch replies survive every SSH packet split', () {
    const input = 'A\x1b[14t\x1b]10;?\x1b\\\x1b]11;?\x07B\x1b[?25h';
    for (var i = 0; i <= input.length; i++) {
      final replies = <String>[];
      final queries = TerminalQueries(
        reply: replies.add, dimensions: () => (800, 480),
        foreground: 0xffabcdef, background: 0xff000000,
      );
      final result = queries.filter(input.substring(0, i)) +
          queries.filter(input.substring(i));
      expect(result, 'AB\x1b[?25h');
      expect(replies, [
        '\x1b[4;480;800t',
        '\x1b]10;rgb:abab/cdcd/efef\x1b\\',
        '\x1b]11;rgb:0000/0000/0000\x1b\\',
      ]);
    }
  });
}
