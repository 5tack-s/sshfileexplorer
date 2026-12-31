import 'dart:typed_data';

// extract the JPEG stored in TIFF IFD1, bounded by its APP1 segment.
Uint8List? jpegPreview(Uint8List bytes) {
  if (bytes.length < 4 || bytes[0] != 255 || bytes[1] != 216) return null;
  final data = ByteData.sublistView(bytes);
  var cursor = 2;
  while (cursor + 4 <= bytes.length && bytes[cursor] == 255) {
    final marker = bytes[cursor + 1];
    if (marker == 0xda || marker == 0xd9) return null;
    final length = data.getUint16(cursor + 2);
    final start = cursor + 4;
    cursor += 2 + length;
    if (length < 2 || cursor > bytes.length) return null;
    if (marker != 0xe1 ||
        length < 16 ||
        data.getUint32(start) != 0x45786966 ||
        data.getUint16(start + 4) != 0) {
      continue;
    }
    final base = start + 6;
    final signature = data.getUint16(base);
    if (signature != 0x4949 && signature != 0x4d4d) return null;
    final endian = signature == 0x4949 ? Endian.little : Endian.big;
    int u16(int index) => data.getUint16(index, endian);
    int u32(int index) => data.getUint32(index, endian);
    if (u16(base + 2) != 42) return null;
    final first = base + u32(base + 4);
    if (first < base + 8 || first + 2 > cursor) return null;
    final link = first + 2 + 12 * u16(first);
    if (link + 4 > cursor) return null;
    final second = base + u32(link);
    if (second < base + 8 || second + 2 > cursor) return null;
    final end = second + 2 + 12 * u16(second);
    if (end > cursor) return null;
    var offset = 0;
    var count = 0;
    for (var i = second + 2; i < end; i += 12) {
      if (u16(i + 2) != 4 || u32(i + 4) != 1) continue;
      if (u16(i) == 0x201) offset = base + u32(i + 8);
      if (u16(i) == 0x202) count = u32(i + 8);
    }
    if (offset < base ||
        count < 4 ||
        offset + count > cursor ||
        data.getUint16(offset) != 0xffd8)
      return null;
    return Uint8List.sublistView(bytes, offset, offset + count);
  }
  return null;
}
