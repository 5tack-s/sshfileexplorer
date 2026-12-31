import 'dart:io';

import '../strings.dart';
import 'ssh_worker.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:cryptography/cryptography.dart';
import "package:flutter/material.dart";
import 'package:awesome_notifications/awesome_notifications.dart';

import '../repository/prober_repository.dart';
import '../view/navigator_key.dart';

class ProberService {
  // keep in sync with MainActivity.SSH_NOTIFICATION_ID.
  static const statusNotificationId = 42;
  SshWorker? session;
  ({String ip, int port, String username})? user;
  final Ed25519 ed25519 = Ed25519();
  final ValueNotifier<bool> isOpenNotifier = ValueNotifier(false);
  final ProberRepository keys = ProberRepository();
  void _setOpen(bool value) {
    isOpenNotifier.value = value;
  }

  void _watchConnection(SshWorker client) {
    void ended() {
      if (identical(session, client)) disconnect();
    }

    client.done.then((_) => ended(), onError: (Object _) => ended());
  }

  Future<void> _notify(SshWorker? client) async {
    try {
      final api = AwesomeNotifications();
      if (client == null) {
        await api.cancel(statusNotificationId);
        return;
      }
      if ((Platform.isAndroid || Platform.isIOS) &&
          !await api.isNotificationAllowed() &&
          !await api.requestPermissionToSendNotifications())
        return;
      final context = navigatorKey.currentContext;
      if (context == null || session != client) return;
      await api.createNotification(
        content: NotificationContent(
          id: statusNotificationId,
          channelKey: 'ssh_channel',
          title: context.tr('SSH connected', 'SSH conectado'),
          body: user?.ip,
          locked: true,
          autoDismissible: false,
        ),
      );
      if (session == null) await api.cancel(statusNotificationId);
    } catch (_) {
      debugPrint('Notification unavailable');
    }
  }

  void dispose() {
    disconnect();
    isOpenNotifier.dispose();
  }

  Future<void> disconnect() async {
    final client = session;
    session = null;
    user = null;

    _setOpen(false);
    client?.close();
    if (client != null) await _notify(null);
  }

  Future<String?> _passphrase() async {
    final context = navigatorKey.currentContext;
    if (context == null) return null;
    String password = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(c.tr('Key passphrase', 'Senha da chave')),
        content: TextField(obscureText: true, onChanged: (v) => password = v),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, password),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return result;
  }

  Future<bool> _onUnknownKey(String type, String key) async {
    final context = navigatorKey.currentContext;
    if (context == null) return false;

    final result =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(
              context.tr("Unknown host key", "Chave de servidor desconhecida"),
            ),
            content: SelectableText("$type — $key"),
            actions: [
              TextButton(
                child: Text(context.tr("Reject", "Recusar")),
                onPressed: () => Navigator.pop(context, false),
              ),

              TextButton(
                child: Text(context.tr("Trust", "Confiar")),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ) ??
        false;

    return result;
  }

  Future<bool> connectPassword(
    String? password,
    String username,
    String host, [
    int port = 22,
  ]) => _connect(username, host, port, password: password);

  Future<bool> connectKey(
    String username,
    String host,
    int port,
    String name,
  ) => _connect(username, host, port, name: name);

  Future<bool> _connect(
    String username,
    String host,
    int port, {
    String? password,
    String? name,
  }) async {
    try {
      await disconnect();
      final pem = name == null ? null : await keys.part(name, 0);
      String? phrase;
      if (pem != null && SSHKeyPair.isEncryptedPem(pem)) {
        phrase = await _passphrase();
        if (phrase == null) return false;
      }
      final endpoint = port == 22 ? host : '[$host]:$port';
      final client = await SshWorker.connect(
        host: host,
        port: port,
        username: username,
        password: password,
        pem: pem,
        passphrase: phrase,
        verify: (type, fingerprint) async {
          final known = await keys.getKnownHostFingerprint(endpoint, type);
          final fp = formatFingerprint(fingerprint);
          if (known != null) return known == fp;
          if (!await _onUnknownKey('$endpoint $type', fp)) return false;
          await keys.writeKnownHost(endpoint, type, fp);
          return true;
        },
      );
      user = (ip: host, port: port, username: username);
      session = client;
      _setOpen(true);
      _watchConnection(client);
      _notify(client);
      return true;
    } catch (_) {
      return false;
    }
  }

  String formatFingerprint(Uint8List fp) {
    final text = utf8.decode(fp, allowMalformed: true);
    return RegExp(r'^[!-~]+$').hasMatch(text) ? text : base64Encode(fp);
  }

  Future<void> generateKeypair(
    String name, {
    String? password,
    String? comment,
  }) async {
    final keyPair = await ed25519.newKeyPair();
    final privateBytes = await keyPair.extractPrivateKeyBytes();
    final publicKeyBytes = (await keyPair.extractPublicKey()).bytes;

    final publicKey = Uint8List.fromList(publicKeyBytes);
    final privateKey = Uint8List.fromList([...privateBytes, ...publicKeyBytes]);

    final kp = OpenSSHEd25519KeyPair(publicKey, privateKey, comment ?? '');
    final pem = kp.toPem(passphrase: password);
    final publicPem = [
      'ssh-ed25519',
      base64Encode(kp.toPublicKey().encode()),
      if (comment != null && comment.isNotEmpty) comment,
    ].join(' ');

    await keys.save(name, pem, publicPem);
  }
}
