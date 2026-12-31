import 'package:flutter_secure_storage/flutter_secure_storage.dart';

// Keep the existing namespace. A failed read must not reset saved SSH keys.
const appSecureStorage = FlutterSecureStorage(
  aOptions: AndroidOptions(resetOnError: false),
);
