import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sshfileexplorer/repository/prober_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('named pairs remain separate and cannot be overwritten', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final keys = ProberRepository();
    await keys.save('home', 'secret1', 'public1');
    await keys.save('work', 'secret2', 'public2');
    expect(await keys.part('home', 0), 'secret1');
    expect(await keys.part('work', 1), 'public2');
    await expectLater(keys.save('home', 'other', 'new'), throwsStateError);
    await expectLater(keys.save('../home', 'other', 'new'), throwsFormatException);
    expect(await keys.part('home', 0), 'secret1');
  });
}
