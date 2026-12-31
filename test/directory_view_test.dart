import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/controller/directory_view.dart';

void main() {
  const entries = <EntryInfo>[
    (name: 'z.jpg', folder: false, size: 5, modified: 10),
    (name: 'Photos', folder: true, size: null, modified: null),
    (name: 'a.MP4', folder: false, size: 15, modified: 1),
    (name: 'B.jpg', folder: false, size: 1, modified: 20),
  ];

  List<String> names(SortBy sort, {bool reverse = false, String query = ''}) =>
      directoryView<EntryInfo>(entries, (entry) => entry,
          sort: sort, query: query, descending: reverse)
          .map((entry) => entry.name).toList();

  test('search matches names without case or surrounding whitespace', () {
    expect(names(SortBy.name, query: '  .JPG '), ['B.jpg', 'z.jpg']);
    expect(names(SortBy.name, query: 'photo'), ['Photos']);
    expect(names(SortBy.name, query: 'Photos/a.MP4'), isEmpty);
    expect(names(SortBy.name), ['Photos', 'a.MP4', 'B.jpg', 'z.jpg']);
  });

  test('folders stay first and extension ties resolve by name', () {
    expect(names(SortBy.type), ['Photos', 'B.jpg', 'z.jpg', 'a.MP4']);
    expect(names(SortBy.name, reverse: true), ['Photos', 'z.jpg', 'B.jpg', 'a.MP4']);
    expect(names(SortBy.size, reverse: true), ['Photos', 'a.MP4', 'z.jpg', 'B.jpg']);
    expect(names(SortBy.modified), ['Photos', 'a.MP4', 'z.jpg', 'B.jpg']);
    expect(entries.first.name, 'z.jpg');
  });
}
