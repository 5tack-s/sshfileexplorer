import 'dart:io';
import 'package:flutter/services.dart';
import 'package:multicast_dns/multicast_dns.dart';

typedef Endpoint = ({String host, int port});

Future<Set<Endpoint>> nearby() async {
  const channel = MethodChannel('ssh/discovery');
  if (Platform.isAndroid) await channel.invokeMethod<void>('start');
  try {
    return await _lookup();
  } finally {
    if (Platform.isAndroid) await channel.invokeMethod<void>('stop');
  }
}

Future<Set<Endpoint>> _lookup() async {
  final dns = MDnsClient();
  final results = <Endpoint>{};
  await dns.start();
  try {
    final names = await dns.lookup<PtrResourceRecord>(
      ResourceRecordQuery.serverPointer('_ssh._tcp.local'),
    ).map((r) => r.domainName).toSet();
    await Future.wait(names.map((name) async {
      await for (final srv in dns.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(name))) {
        final addresses = await dns.lookup<IPAddressResourceRecord>(
          ResourceRecordQuery.addressIPv4(srv.target)).toList();
        results.add((host: addresses.isEmpty ? srv.target : addresses.first.address.address,
          port: srv.port));
      }
    }));
    return results;
  } finally {
    dns.stop();
  }
}
