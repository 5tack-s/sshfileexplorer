import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/repository/server_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('saved servers survive reload and update per user and port', () async {
    FlutterSecureStorage.setMockInitialValues({'settings_language': 'english'});
    final repository = ServerRepository();
    const home = (host: 'home.local', port: 22, user: 'alex', key: 'home');
    const updated = (host: 'home.local', port: 22, user: 'alex', key: null);
    const other = (host: 'home.local', port: 22, user: 'sam', key: null);
    const alternate = (host: 'home.local', port: 2222, user: 'alex', key: 'work');

    await repository.save(home);
    expect(await ServerRepository().load(), [home]);
    await repository.save(other);
    await repository.save(alternate);
    await repository.save(updated);
    expect(await repository.load(), unorderedEquals([updated, other, alternate]));
    await repository.remove(updated);
    expect(await repository.load(), unorderedEquals([other, alternate]));
  });
}
