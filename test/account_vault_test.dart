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

  test(
    'lists multiple accounts per channel ordered active-first and includes empty channels',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'atk-1'),
        nickname: '大号',
      );
      await vault.saveSession(
        adapterId: 'bilibili',
        session: session('bili-1', 'bili-atk-1'),
        nickname: 'B站号',
      );
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-2', 'atk-2'),
        nickname: '小号',
      );

      final qqList = await vault.listSessions(adapterId: 'qq');
      expect(qqList.map((e) => e.session.openid).toList(), ['qq-2', 'qq-1']);
      expect(qqList.map((e) => e.nickname).toList(), ['小号', '大号']);

      final all = await vault.loadAllSessions(
        adapterIds: const ['official', 'qq', 'bilibili'],
      );
      expect(all.keys, containsAll(['official', 'qq', 'bilibili']));
      expect(all['official'], isEmpty);
      expect(all['qq']?.map((e) => e.session.openid).toList(), ['qq-2', 'qq-1']);
      expect(all['bilibili']?.map((e) => e.session.openid).toList(), ['bili-1']);
    },
  );

  test(
    'setActiveAccount persists active selection across reloads and is idempotent',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'atk-1'),
        nickname: '账号一',
      );
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-2', 'atk-2'),
        nickname: '账号二',
      );

      await vault.setActiveAccount(adapterId: 'qq', openid: 'qq-1');
      await vault.setActiveAccount(adapterId: 'qq', openid: 'qq-1');
      await vault.setActiveAccount(adapterId: 'qq', openid: 'non-existent');

      final reloaded = AccountVault();
      final list = await reloaded.listSessions(adapterId: 'qq');
      expect(list.map((e) => e.session.openid).toList(), ['qq-1', 'qq-2']);
      expect(
        (await reloaded.loadLatestSession(adapterId: 'qq'))?.session.openid,
        'qq-1',
      );
    },
  );

  test(
    'deleting one account retains sibling accounts in the same channel and other channels',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'atk-1'),
        nickname: '大号',
      );
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-2', 'atk-2'),
        nickname: '小号',
      );
      await vault.saveSession(
        adapterId: 'bilibili',
        session: session('bili-1', 'bili-atk'),
        nickname: 'B站号',
      );

      await vault.delete(adapterId: 'qq', openid: 'qq-2');

      final qqRemaining = await vault.listSessions(adapterId: 'qq');
      expect(qqRemaining.map((e) => e.session.openid).toList(), ['qq-1']);
      expect(
        (await vault.loadLatestSession(adapterId: 'qq'))?.session.openid,
        'qq-1',
      );
      expect(
        (await vault.loadLatestSession(adapterId: 'bilibili'))?.session.openid,
        'bili-1',
      );
    },
  );
}
