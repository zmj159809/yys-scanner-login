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

      storage.failingKeys.add('vault.game.g37.qq.qq-1');
      final saved = await vault.saveSession(
        adapterId: 'qq',
        session: session('qq-1', 'new-atk'),
        nickname: '新昵称',
      );

      expect(saved.customName, isNull);
      expect(storage.values['vault.game.g37.qq.qq-1'], contains('new-atk'));
      expect(storage.values['vault.index'], contains('game:g37:qq:qq-1'));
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

  test(
    'isolates sessions, device ids, and channel values across games',
    () async {
      final vault = AccountVault();
      await vault.saveSession(
        gameId: 'g37',
        adapterId: 'bilibili_sdk',
        session: session('same-user', 'g37-atk'),
        nickname: '阴阳师B站号',
      );
      await vault.saveSession(
        gameId: 'h55',
        adapterId: 'bilibili_sdk',
        session: session('same-user', 'h55-atk'),
        nickname: '第五人格B站号',
      );
      await vault.setCustomName(
        gameId: 'g37',
        adapterId: 'bilibili_sdk',
        openid: 'same-user',
        name: '痒痒鼠大号',
      );

      await vault.saveMpayDeviceId('g37-dev', gameId: 'g37');
      await vault.saveMpayDeviceId('h55-dev', gameId: 'h55');

      final g37List = await vault.listSessions(
        gameId: 'g37',
        adapterId: 'bilibili_sdk',
      );
      final h55List = await vault.listSessions(
        gameId: 'h55',
        adapterId: 'bilibili_sdk',
      );

      expect(g37List, hasLength(1));
      expect(g37List.single.session.atk, 'g37-atk');
      expect(g37List.single.customName, '痒痒鼠大号');
      expect(h55List, hasLength(1));
      expect(h55List.single.session.atk, 'h55-atk');
      expect(h55List.single.customName, isNull);

      expect(await vault.loadMpayDeviceId(gameId: 'g37'), 'g37-dev');
      expect(await vault.loadMpayDeviceId(gameId: 'h55'), 'h55-dev');

      await vault.delete(
        gameId: 'h55',
        adapterId: 'bilibili_sdk',
        openid: 'same-user',
      );
      expect(
        await vault.listSessions(gameId: 'h55', adapterId: 'bilibili_sdk'),
        isEmpty,
      );
      expect(
        (await vault.listSessions(
          gameId: 'g37',
          adapterId: 'bilibili_sdk',
        )).single.session.atk,
        'g37-atk',
      );
    },
  );

  test(
    'migrates legacy unprefixed data only to g37, preserving remarks/order, idempotently without overwriting',
    () async {
      final storage = _ReadFailingStorage();
      storage.values['vault.index'] =
          '["qq:u1","qq:u2","game:g37:bilibili_sdk:b1"]';
      storage.values['vault.qq.u1'] =
          '{"atk":"old-atk-1","openid":"u1","atkExpire":3600,"issuedAt":1,"nickname":"一号","customName":"备注一"}';
      storage.values['vault.qq.u2'] =
          '{"atk":"old-atk-2","openid":"u2","atkExpire":3600,"issuedAt":1,"nickname":"二号"}';
      storage.values['vault.game.g37.bilibili_sdk.b1'] =
          '{"atk":"new-bili","openid":"b1","atkExpire":3600,"issuedAt":1,"nickname":"B站新"}';
      storage.values['vault.bilibili_sdk.b1'] =
          '{"atk":"stale-bili","openid":"b1","atkExpire":3600,"issuedAt":1}';
      storage.values['vault.mpay.device_id'] = 'legacy-mpay-dev';

      final vault = AccountVault(storage: storage);
      await vault.migrateLegacyDataIfNeeded();
      await vault.migrateLegacyDataIfNeeded();

      final g37Qq = await vault.listSessions(gameId: 'g37', adapterId: 'qq');
      expect(g37Qq.map((e) => e.session.openid).toList(), ['u2', 'u1']);
      expect(g37Qq.last.customName, '备注一');

      final g37Bili = await vault.listSessions(
        gameId: 'g37',
        adapterId: 'bilibili_sdk',
      );
      expect(g37Bili.single.session.atk, 'new-bili');

      final h55Qq = await vault.listSessions(gameId: 'h55', adapterId: 'qq');
      expect(h55Qq, isEmpty);

      expect(await vault.loadMpayDeviceId(gameId: 'g37'), 'legacy-mpay-dev');
      expect(await vault.loadMpayDeviceId(gameId: 'h55'), isNull);
    },
  );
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

  @override
  Future<void> delete({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    values.remove(key);
  }
}
