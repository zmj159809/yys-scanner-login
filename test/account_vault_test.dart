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

  test('lists multiple accounts per channel ordered active-first and includes empty channels', () async {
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
  });

  test('setActiveAccount persists active selection across reloads and is idempotent', () async {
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
  });

  test(
    'saveSession writes new credentials even if the old record cannot be read',
    () async {
      final storage = _ReadFailingStorage();
      final vault = AccountVault(storage: storage);
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'old-atk'),
        nickname: '旧昵称',
      );

      storage.failingKeys.add('vault.qq.qq-1');
      final saved = await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'new-atk'),
        nickname: '新昵称',
      );

      expect(saved.customName, isNull);
      expect(storage.values['vault.qq.qq-1'], contains('new-atk'));
      expect(storage.values['vault.index'], contains('qq:qq-1'));
    },
  );

  test(
    'renaming preserves credentials and account order across reloads',
    () async {
      final vault = AccountVault();
      final original = session('qq-1', 'atk-1');
      await vault.saveSession(
        adapterId: 'qq',
        session: original,
        nickname: '渠道昵称',
      );
      await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-2', 'atk-2'),
      );
      await vault.saveSession(
        adapterId: 'bilibili',
        session: session('qq-1', 'bili-atk'),
      );

      await vault.setCustomName(
        adapterId: 'qq',
        openid: 'qq-1',
        name: '  我的账号  ',
      );

      final reloaded = AccountVault();
      final list = await reloaded.listSessions(adapterId: 'qq');
      expect(list.map((e) => e.session.openid), ['qq-2', 'qq-1']);
      expect(list.last.session.toJson(), original.toJson());
      expect(list.last.nickname, '渠道昵称');
      expect(list.last.customName, '我的账号');
      expect(list.first.customName, isNull);
      expect(
        (await reloaded.loadLatestSession(adapterId: 'bilibili'))?.customName,
        isNull,
      );

      final refreshed = await reloaded.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'new-atk'),
        nickname: '新渠道昵称',
      );
      expect(refreshed.customName, '我的账号');
      expect(
        (await AccountVault().loadLatestSession(adapterId: 'qq'))?.customName,
        '我的账号',
      );

      await reloaded.setCustomName(adapterId: 'qq', openid: 'qq-1', name: '  ');
      final cleared = await AccountVault().loadLatestSession(adapterId: 'qq');
      expect(cleared?.customName, isNull);
      expect(cleared?.nickname, '新渠道昵称');
      expect(cleared?.session.atk, 'new-atk');
    },
  );

  test('deleting one account retains sibling accounts in the same channel and other channels', () async {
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
  });
}

class _ReadFailingStorage extends FlutterSecureStorage {
  final values = <String, String>{};
  final failingKeys = <String>{};

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (failingKeys.contains(key)) {
      throw StateError('keystore unavailable');
    }
    return values[key];
  }

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }
}
