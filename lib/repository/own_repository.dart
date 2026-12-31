import '../model/file.dart' as F;

import 'dart:io';

class OwnRepository {
  Future<void> delete(File file) async {
    await file.delete();
  }
}
