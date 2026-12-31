import "dart:io";

import "package:path_provider/path_provider.dart";
import 'dart:convert';
import 'secure_storage.dart';

class ProberRepository {
  static const storage = appSecureStorage;
  static const prefix = 'ssh_pair_';

  Future<void> save(String name, String private, String public) async {
    if (!RegExp(r'^[a-zA-Z0-9_-]{1,48}$').hasMatch(name)) {
      throw const FormatException();
    }
    final key = '$prefix$name';
    final value = jsonEncode([private, public]);
    final old = await storage.read(key: key);
    if (old != null && old != value) throw StateError('Duplicate key');
    await storage.write(key: key, value: value);
    if (await storage.read(key: key) != value) throw StateError('Storage error');
  }

  Future<List<String>> names() async {
    final dir = await _sshDir();
    final legacy = File('${dir.path}/id_ed25519');
    final pub = File('${legacy.path}.pub');
    if (await legacy.exists()) {
      await save('id_ed25519', await legacy.readAsString(), await pub.readAsString());
      await legacy.delete();
    }
    return (await storage.readAll()).keys.where((k) => k.startsWith(prefix))
        .map((k) => k.substring(prefix.length)).toList()..sort();
  }

  Future<String> part(String name, int index) async {
    final value = await storage.read(key: '$prefix$name');
    return (jsonDecode(value!) as List)[index] as String;
  }


  Future<Directory> _sshDir() async {
    final dir = await getApplicationDocumentsDirectory();
    final sshdir = Directory('${dir.path}/sshfilexplorer/.ssh');
    if (!await sshdir.exists()) {
      await sshdir.create(recursive: true);
    }
    return sshdir;
  }

  Future<void> writeKnownHost(
    String host,
    String type,
    String fingerprint,
  ) async {
    final sshdir = await _sshDir();
    final knownhostsPath = File('${sshdir.path}/known_hosts');
    if (!await knownhostsPath.exists()) {
      await knownhostsPath.create(recursive: true);
    }

    await knownhostsPath.writeAsString(
      '$host $type $fingerprint\n',
      mode: FileMode.append,
    );
  }

  Future<String?> getKnownHostFingerprint(String host, String type) async {
    final sshdir = await _sshDir();

    final knownhostsPath = File('${sshdir.path}/known_hosts');
    if (!await knownhostsPath.exists()) {
      await knownhostsPath.create(recursive: true);
    }

    final lines = await knownhostsPath.readAsLines();
    for (final line in lines) {
      final parts = line.split(' ');
      if (parts.length == 3 && parts[0] == host && parts[1] == type) {
        return parts[2];
      }
    }
    return null;
  }
}
