import 'package:sshfileexplorer/repository/own_repository.dart';
import 'package:sshfileexplorer/model/file.dart' as f;

import 'dart:io';

class OwnController {
  final OwnRepository or;

  OwnController(this.or);

  Future<void> delete(f.File file) async {
    var deletee = File(file.path);

    if (await deletee.exists()) {
      await or.delete(deletee);
    }
  }
}
