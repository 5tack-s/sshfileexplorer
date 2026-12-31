import 'dart:convert';

// only consume the exact device queries we can answer so leave cursor control,
// screen updates and keyboard handling to xterm.
class TerminalQueries {
  TerminalQueries({
    required this.reply,
    required this.dimensions,
    required this.foreground,
    required this.background,
  });

  final void Function(String) reply;
  final (int, int) Function() dimensions;
  final int foreground;
  final int background;

  static const _reset = '\x1b[m';
  static const _size = '\x1b[14t';
  static const _queries = [
    _size,
    _reset,
    '\x1b]10;?\x07',
    '\x1b]10;?\x1b\\',
    '\x1b]11;?\x07',
    '\x1b]11;?\x1b\\',
  ];
  String _partial = '';

  String _rgb(int value) => [
    for (final shift in [16, 8, 0])
      (((value >> shift) & 255) * 257).toRadixString(16).padLeft(4, '0'),
  ].join('/');

  Stream<String> decode(Stream<List<int>> input) async* {
    // ssh emits Uint8List. adapt the actual stream before binding the decoder.
    final decoded = input.cast<List<int>>().transform(
      const Utf8Decoder(allowMalformed: true),
    );
    await for (final chunk in decoded) {
      final visible = filter(chunk);
      if (visible.isNotEmpty) yield visible;
    }
    if (_partial.isNotEmpty) yield _partial;
  }

  String filter(String chunk) {
    final input = _partial + chunk;
    _partial = '';
    final output = StringBuffer();
    var start = 0;
    while (true) {
      final escape = input.indexOf('\x1b', start);
      if (escape < 0) {
        output.write(input.substring(start));
        break;
      }
      output.write(input.substring(start, escape));
      String? match;
      for (final query in _queries) {
        if (input.startsWith(query, escape)) {
          match = query;
          break;
        }
        if (input.length - escape < query.length &&
            query.startsWith(input.substring(escape))) {
          _partial = input.substring(escape);
          return output.toString();
        }
      }
      if (match == null) {
        // keep split CSI parameters together instead of giving the terminal
        // an incomplete escape. Bound the carry for malformed input.
        if (input.startsWith('\x1b[', escape) && input.length - escape <= 128) {
          var i = escape + 2;
          while (i < input.length) {
            final byte = input.codeUnitAt(i);
            if (byte < 0x20 || byte > 0x3f) break;
            i++;
          }
          if (i == input.length) {
            _partial = input.substring(escape);
            return output.toString();
          }
        }
        output.write('\x1b');
        start = escape + 1;
        continue;
      }
      if (match == _reset) {
        output.write('\x1b[0m');
      } else if (match == _size) {
        final (width, height) = dimensions();
        reply('\x1b[4;$height;${width}t');
      } else {
        final code = match.substring(2, 4);
        final color = code == '10' ? foreground : background;
        reply('\x1b]$code;rgb:${_rgb(color)}\x1b\\');
      }
      start = escape + match.length;
    }
    return output.toString();
  }
}
