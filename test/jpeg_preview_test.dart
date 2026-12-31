import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/service/jpeg_preview.dart';

void main() {
  final bytes = Uint8List.fromList([
    255, 216, 255, 225, 0, 56, 69, 120, 105, 102, 0, 0,
    73, 73, 42, 0, 8, 0, 0, 0,
    0, 0, 14, 0, 0, 0,
    2, 0,
    1, 2, 4, 0, 1, 0, 0, 0, 44, 0, 0, 0,
    2, 2, 4, 0, 1, 0, 0, 0, 4, 0, 0, 0,
    0, 0, 0, 0, 255, 216, 255, 217,
  ]);

  test('finds embedded JPEG without reading the main image', () {
    expect(jpegPreview(bytes), [255, 216, 255, 217]);
  });

  test('truncated segments and oversized offsets fall back safely', () {
    for (var n = 0; n < bytes.length; n++) {
      expect(jpegPreview(Uint8List.sublistView(bytes, 0, n)), isNull);
    }
    final malformed = Uint8List.fromList(bytes)..[39] = 255;
    expect(jpegPreview(malformed), isNull);
  });
}
