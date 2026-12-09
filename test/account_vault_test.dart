import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/core/storage/account_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  MyappSession session(String openid, String atk) => MyappSession(
    atk: atk,
    openid: openid,
    atkExpire: 3600,
    issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  );

  test(
    'retains the latest saved account for each independent channel',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-one', 'qq-atk-one'),
        nickname: 'QQ 账号一',
      );
      await vault.saveSession(
        adapterId: 'bilibili',
        session: session('bili-one', 'bili-atk-one'),
        nickname: '哔哩哔哩账号一',
      );
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-two', 'qq-atk-two'),
        nickname: 'QQ 账号二',
      );

      final accounts = await vault.loadLatestSessions(
        adapterIds: const ['qq', 'bilibili'],
      );

      expect(accounts.keys, containsAll(['qq', 'bilibili']));
      expect(accounts['qq']?.session.openid, 'qq-two');
      expect(accounts['qq']?.session.atk, 'qq-atk-two');
      expect(accounts['qq']?.nickname, 'QQ 账号二');
      expect(accounts['bilibili']?.session.openid, 'bili-one');
      expect(accounts['bilibili']?.session.atk, 'bili-atk-one');
      expect(accounts['bilibili']?.nickname, '哔哩哔哩账号一');
    },
  );

  test(
    'deleting a channel account retains other channel credentials',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq', 'qq-atk'),
      );
      await vault.saveSession(
        adapterId: 'bilibili',
        session: session('bili', 'bili-atk'),
      );

      await vault.delete(adapterId: 'qq', openid: 'qq');

      expect(await vault.loadLatestSession(adapterId: 'qq'), isNull);
      expect(
        (await vault.loadLatestSession(adapterId: 'bilibili'))?.session.atk,
        'bili-atk',
      );
    },
  );
}
