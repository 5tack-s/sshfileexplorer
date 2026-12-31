import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/model/file.dart';
import 'package:sshfileexplorer/repository/sftp_repository.dart';
import 'package:sshfileexplorer/service/sftp_service.dart';

void main() {
  test('remote paths always use POSIX separators', () {
    expect(remotePath('/', '..'), '/');
    expect(remotePath('/home/user', '..'), '/home');
    expect(remotePath('/home', 'a b'), '/home/a b');
    for (final name in ['', '.', '..', '/etc', '../foo', 'a\x00b']) {
      expect(validEntry(name), isFalse);
    }
  });

  test('extension matching uses the final suffix', () {
    expect(classify('a.MpG'), FileType.video);
    expect(classify('a.FLAC'), FileType.audio);
    expect(classify('a.JPEG'), FileType.image);
    expect(classify('a.mp4.txt'), FileType.text);
  });

  test('HTTP seek, suffix and invalid ranges', () {
    expect(parseRange(null, 10), (start: 0, end: 9));
    expect(parseRange('bytes=8-', 10), (start: 8, end: 9));
    expect(parseRange('bytes=-4', 10), (start: 6, end: 9));
    expect(parseRange('bytes=4-88', 10), (start: 4, end: 9));
    for (final range in ['bytes=-0', 'bytes=10-', 'bytes=4-2', 'bytes=1-2,4-5']) {
      expect(parseRange(range, 10), isNull);
    }
  });
}
