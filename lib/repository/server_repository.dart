import 'dart:convert';

import 'secure_storage.dart';

typedef ServerProfile = ({String host, int port, String user, String? key});

class ServerRepository {
  static const _storage = appSecureStorage;
  static const _prefix = 'saved_server_';

  String _id(ServerProfile profile) {
    final identity = jsonEncode([profile.host, profile.port, profile.user]);
    return _prefix + base64Url.encode(utf8.encode(identity));
  }

  Future<void> save(ServerProfile profile) => _storage.write(
    key: _id(profile),
    value: jsonEncode({
      'host': profile.host,
      'port': profile.port,
      'user': profile.user,
      'key': profile.key,
    }),
  );

  Future<void> remove(ServerProfile profile) =>
      _storage.delete(key: _id(profile));

  Future<List<ServerProfile>> load() async {
    final profiles = <ServerProfile>[];
    for (final entry in (await _storage.readAll()).entries) {
      if (!entry.key.startsWith(_prefix)) continue;
      final data = jsonDecode(entry.value) as Map<String, dynamic>;
      profiles.add((
        host: data['host'] as String,
        port: data['port'] as int,
        user: data['user'] as String,
        key: data['key'] as String?,
      ));
    }
    return profiles..sort((a, b) => a.host.compareTo(b.host));
  }
}
