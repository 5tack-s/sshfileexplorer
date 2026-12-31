enum SortBy { name, size, modified, type }

typedef EntryInfo = ({
  String name,
  bool folder,
  int? size,
  int? modified,
});

List<T> directoryView<T>(
  Iterable<T> entries,
  EntryInfo Function(T) describe, {
  String query = '',
  SortBy sort = SortBy.name,
  bool descending = false,
}) {
  final needle = query.trim().toLowerCase();
  final items = [
    for (final entry in entries) (entry: entry, info: describe(entry)),
  ]..removeWhere((item) => !item.info.name.toLowerCase().contains(needle));

  String extension(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  items.sort((left, right) {
    final a = left.info;
    final b = right.info;
    if (a.folder != b.folder) return a.folder ? -1 : 1;
    var order = switch (sort) {
      SortBy.name => 0,
      SortBy.size => (a.size ?? -1).compareTo(b.size ?? -1),
      SortBy.modified => (a.modified ?? -1).compareTo(b.modified ?? -1),
      SortBy.type => extension(a.name).compareTo(extension(b.name)),
    };
    if (order == 0) order = a.name.toLowerCase().compareTo(b.name.toLowerCase());
    if (order == 0) order = a.name.compareTo(b.name);
    return descending ? -order : order;
  });
  return [for (final item in items) item.entry];
}
