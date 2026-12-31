import '../service/prober_service.dart';
import '../service/sftp_service.dart';

class SftpController {
  SftpController(this.ps);
  final ProberService ps;

  Future<RemoteFiles> start() => ps.session!.files();
}
