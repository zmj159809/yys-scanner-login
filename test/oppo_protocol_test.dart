import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/channel_unisdk.dart';
import 'package:yys_scanner_login/core/protocol/netease_sauth.dart';
import 'package:yys_scanner_login/core/protocol/oppo_consts.dart';
import 'package:yys_scanner_login/core/protocol/oppo_game_sdk.dart';
import 'package:yys_scanner_login/core/protocol/oppo_login.dart';
import 'package:yys_scanner_login/core/protocol/oppo_open_account.dart';

Uint8List _varint(int value) {
  final out = <int>[];
  var v = value;
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return Uint8List.fromList(out);
}

Uint8List _tag(int field, int wire) => _varint((field << 3) | wire);

Uint8List _stringField(int field, String value) {
  final bytes = utf8.encode(value);
  return Uint8List.fromList([
    ..._tag(field, 2),
    ..._varint(bytes.length),
    ...bytes,
  ]);
}

Uint8List _messageField(int field, List<int> body) =>
    Uint8List.fromList([..._tag(field, 2), ..._varint(body.length), ...body]);

Uint8List _intField(int field, int value) =>
    Uint8List.fromList([..._tag(field, 0), ..._varint(value)]);

class _FakeSauth extends NeteaseSauth {
  _FakeSauth() : super(Dio());

  @override
  Future<String> myIp() async => '127.0.0.1';

  @override
  Future<Map<String, dynamic>> uniSauth({
    required Map<String, Object?> payload,
    required String gameId,
    required String logKey,
    bool customEncodeBody = true,
  }) async => {'username': 'tester'};
}

void _addAdapterEncodingTest() {
  test('OPPO 只编码 SAUTH_STR.sessionid', () async {
    const ticket = 'abc+def/ghi=';
    final data = await buildChannelUnisdkData(
      sauth: _FakeSauth(),
      device: const DeviceProfile(udid: '0123456789abcdef'),
      gameId: 'g37',
      logKey: 'k',
      loginChannel: 'oppo',
      appChannel: 'oppo',
      uid: 'acct',
      session: ticket,
      sdkVersion: '6070105',
      resultUserId: 'acct',
      resultToken: ticket,
      customData: {
        'get_access_token': '1',
        'extra_data': '{"adv_channel": "0", "adid": "0"}',
        'realname': '{"realname_type": 0, "age": 22}',
      },
      extraData: '{"adv_channel": "0", "adid": "0"}',
      realname: '{"realname_type": 0, "age": 22}',
      encodeSauthValues: true,
      encodeSauthFields: const {'sessionid'},
      plusEncodeSauthValues: false,
      versions: const ClientVersions(gv: '1', gvn: '1', cv: '1'),
    );
    final extra = jsonDecode(data['extra_unisdk_data'] as String) as Map;
    final sauthStr = utf8.decode(base64.decode(extra['SAUTH_STR'] as String));
    final sauthJson = utf8.decode(base64.decode(extra['SAUTH_JSON'] as String));
    expect(sauthStr, contains('sessionid=abc%2Bdef%2Fghi%3D'));
    expect(sauthStr, contains('gameid=g37'));
    expect(sauthJson, contains('"sessionid": "abc+def/ghi="'));
  });
}

class _FakeOpenAccount extends OppoOpenAccount {
  _FakeOpenAccount() : super(Dio(), guid: 'g', guidUuid: 'u');

  int authorizeCalls = 0;
  int refreshCalls = 0;

  @override
  Future<OppoAuthorizeResult> authorize({
    required String idToken,
    required String deviceId,
    String sessionTicket = '',
  }) async {
    authorizeCalls++;
    return const OppoAuthorizeResult(
      success: true,
      raw: {'success': true},
      bizToken: {},
      deviceId: 'device-1',
      sessionTicket: 'session-1',
    );
  }

  @override
  Future<OppoRefreshResult> refresh({
    required String refreshToken,
    required String ssoid,
    required String primaryToken,
    required String refreshTicket,
    required String accessToken,
    required Map<String, String> secondaryTokenMap,
    required String deviceId,
    String sessionTicket = '',
  }) async {
    refreshCalls++;
    return const OppoRefreshResult(
      success: true,
      raw: {'success': true},
      secondaryTokenMap: {'com.heytap.htms': 'new-secondary'},
      v3TokenResp: {},
      deviceId: 'device-1',
      sessionTicket: 'session-1',
    );
  }
}

class _FakeGameSdk extends OppoGameSdk {
  _FakeGameSdk() : super(Dio(), udid: '0123456789abcdef', vaid: 'v');

  bool failFirst = false;
  int userLoginCalls = 0;
  int latestRoleCalls = 0;

  @override
  Future<OppoUserLoginResult> userLogin({
    required String pkgName,
    required String secondaryToken,
  }) async {
    userLoginCalls++;
    if (failFirst && userLoginCalls == 1) {
      return const OppoUserLoginResult(
        code: '401',
        message: 'expired',
        ticket: '',
        traceId: '',
        age: 0,
        userId: '',
        userName: '',
      );
    }
    return const OppoUserLoginResult(
      code: '200',
      message: 'ok',
      ticket: 'ticket+abc/def=',
      traceId: 'trace',
      age: 22,
      userId: 'user-1',
      userName: 'tester',
    );
  }

  @override
  Future<OppoRolesResult> latestRoles({
    required String pkgName,
    required String secondaryToken,
  }) async {
    latestRoleCalls++;
    return const OppoRolesResult(
      code: '200',
      message: 'ok',
      accounts: [
        OppoGameAccount(
          accountId: 'acct-1',
          userId: 'user-1',
          roleId: 'role-1',
          roleName: '角色一',
          realmId: 'realm-1',
          realmName: '区服',
          loginTime: 1,
          roleLevel: 5,
          accountName: 'GU1',
        ),
      ],
    );
  }
}

Map<String, dynamic> _loginResp({String? secondary}) => {
  'accountToken': {
    'idToken': 'id-token',
    'accessToken': 'access-token',
    'refreshToken': 'refresh-token',
  },
  'secondaryTokenMap': {'com.heytap.htms': secondary ?? 'old-secondary'},
  'ssoid': 'ssoid',
  'primaryToken': 'primary',
  'refreshTicket': 'refresh-ticket',
  'deviceId': 'device-1',
};

void _addLoginOrchestrationTests() {
  test('首次登录执行 authorize 并签发 ticket', () async {
    final open = _FakeOpenAccount();
    final game = _FakeGameSdk();
    final login = OppoLogin(
      Dio(),
      udid: '0123456789abcdef',
      vaid: 'v',
      guid: 'g',
      guidUuid: 'u',
      openAccount: open,
      gameSdk: game,
    );
    final prepared = await login.prepare(
      loginResp: _loginResp(),
      state: const OppoOpenAccountState(),
    );
    expect(prepared.userLogin.ticket, 'ticket+abc/def=');
    expect(prepared.roles.single.accountId, 'acct-1');
    expect(open.authorizeCalls, 1);
    expect(game.userLoginCalls, 1);
  });

  test('secondary token 被拒绝时刷新一次并重试', () async {
    final open = _FakeOpenAccount();
    final game = _FakeGameSdk()..failFirst = true;
    final login = OppoLogin(
      Dio(),
      udid: '0123456789abcdef',
      vaid: 'v',
      guid: 'g',
      guidUuid: 'u',
      openAccount: open,
      gameSdk: game,
    );
    final prepared = await login.prepare(
      loginResp: _loginResp(),
      state: const OppoOpenAccountState(),
    );
    expect(prepared.userLogin.ticket, 'ticket+abc/def=');
    expect(open.refreshCalls, 1);
    expect(game.userLoginCalls, 2);
    expect(
      prepared.state.secondaryTokenMap['com.heytap.htms'],
      'new-secondary',
    );
  });

  test('已保存角色不存在时拒绝签发', () async {
    final login = OppoLogin(
      Dio(),
      udid: '0123456789abcdef',
      vaid: 'v',
      guid: 'g',
      guidUuid: 'u',
      openAccount: _FakeOpenAccount(),
      gameSdk: _FakeGameSdk(),
    );
    await expectLater(
      login.issueTicket(
        loginResp: _loginResp(),
        state: const OppoOpenAccountState(),
        accountId: 'missing',
      ),
      throwsA(isA<Exception>()),
    );
  });
}

void _addNativeBridgeTests() {
  test('原生桥解析 ok / cancelled / error', () async {
    const channel = MethodChannel('test.oppo');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var response = <String, Object?>{
      'status': 'ok',
      'loginResp': jsonEncode({
        'accountToken': {'idToken': 'id'},
      }),
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'login');
      expect(call.arguments, isA<Map>());
      return response;
    });
    final bridge = OppoNativeBridge(channel: channel);

    final ok = await bridge.login('{}');
    expect(ok.isOk, isTrue);
    expect(ok.loginResp!['accountToken'], isA<Map>());

    response = {'status': 'cancelled'};
    expect((await bridge.login('{}')).isCancelled, isTrue);

    response = {'status': 'error', 'code': 'NETWORK', 'message': 'offline'};
    final error = await bridge.login('{}');
    expect(error.isOk, isFalse);
    expect(error.code, 'NETWORK');
    expect(error.message, 'offline');

    messenger.setMockMethodCallHandler(channel, null);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('OPPO OpenAccount sign', () {
    test('与上游 Java 风格排序规则一致', () {
      final source = <String, Object?>{
        'bizk': 'bizk-value',
        'timestamp': 123,
        'envInfo': '{"appId":"31288517"}',
        'accountIdToken': 'id-token',
        'bizAppKey': 'biz-key',
      };
      expect(oppoSignRequest(source), '84d1fd756e689ac29be6c48482cd34f0');
    });

    test('过滤空值和 sign 字段', () {
      expect(
        oppoSignRequest({
          'sign': 'ignored',
          'empty': '',
          'blank': '   ',
          'none': null,
          'bizk': 'x',
        }),
        oppoSignRequest({'bizk': 'x'}),
      );
    });
  });

  group('OPPO 常量', () {
    test('envParam 使用紧凑 JSON 并 percent-encode', () {
      final encoded = OppoNativeConsts.buildEnvParam(nowMs: 123, uptimeMs: 456);
      expect(encoded.startsWith('%7B%22SysInfo%22%3A'), isTrue);
      expect(encoded.contains('%22curTime%22%3A123'), isTrue);
      expect(encoded.contains('%22upTime%22%3A456'), isTrue);
    });

    test('vipHeaders 包含会话设备字段', () {
      final headers = OppoNativeConsts.vipHeaders(
        guid: 'com.heytap.htms0123456789abcdef0123456789abcdef',
        guidUuid: '0123456789abcdef0123456789abcdef',
        deviceId: 'device-1',
      );
      expect(headers['X-Client-GUID'], contains('com.heytap.htms'));
      expect(headers['X-Client-Device'], 'device-1');
      expect(headers['X-SDK-VERSION'], '2.2.2');
    });

    test('nativeConfig 填充 deviceId 且 envInfo 非空非双重编码', () {
      const guid = 'com.heytap.htms0123456789abcdef0123456789abcdef';
      const uuid = '0123456789abcdef0123456789abcdef';
      final cfg = OppoNativeConsts.nativeConfig(
        guid: guid,
        guidUuid: uuid,
        deviceId: '',
        nowMs: 1700000000000,
        uptimeMs: 1234,
      );
      expect(cfg['deviceId'], guid);
      final sdkConfig = cfg['sdkConfig'] as Map<String, Object?>;
      final envInfoRaw = sdkConfig['envInfo'] as String;
      final envInfo = jsonDecode(envInfoRaw) as Map<String, dynamic>;
      expect(envInfo['deviceId'], guid);
      expect(envInfo['envParam'], isA<String>());
      expect((envInfo['envParam'] as String), isNotEmpty);
      expect(
        Uri.decodeComponent(envInfo['envParam'] as String),
        contains('"curTime":1700000000000'),
      );
    });
  });

  group('OPPO login tokens', () {
    test('解析必要 token 与 secondaryTokenMap', () {
      final tokens = OppoLoginTokens.fromJson({
        'accountToken': {
          'idToken': 'id',
          'accessToken': 'at',
          'refreshToken': 'rt',
        },
        'secondaryTokenMap': {'com.heytap.htms': 'sec'},
        'ssoid': 'ssoid',
        'primaryToken': 'primary',
        'refreshTicket': 'ticket',
        'deviceId': 'dev',
      });
      expect(tokens.idToken, 'id');
      expect(tokens.secondaryTokenMap['com.heytap.htms'], 'sec');
      expect(tokens.deviceId, 'dev');
    });

    test('缺少必要字段时拒绝', () {
      expect(
        () => OppoLoginTokens.fromJson({
          'accountToken': {'idToken': 'id'},
          'ssoid': 'ssoid',
        }),
        throwsA(isA<Exception>()),
      );
    });

    test('OpenAccount state 可序列化并保留 secondary token', () {
      final state = OppoOpenAccountState.fromJson({
        'authorize': {'success': true},
        'secondaryTokenMap': {'com.heytap.htms': 'sec'},
        'deviceId': 'dev',
        'sessionTicket': 'session',
      });
      expect(state.authorizeSuccess, isTrue);
      expect(state.pickSecondaryToken('com.heytap.htms'), 'sec');
      final restored = OppoOpenAccountState.fromJson(state.toJson());
      expect(restored.deviceId, 'dev');
      expect(restored.sessionTicket, 'session');
    });
  });

  group('OPPO adapter', () {
    _addAdapterEncodingTest();
  });

  group('OPPO login orchestration', () {
    _addLoginOrchestrationTests();
  });

  group('OPPO native bridge', () {
    _addNativeBridgeTests();
  });

  group('OPPO GameSDK protobuf', () {
    final sdk = OppoGameSdk(
      Dio(),
      udid: '0123456789abcdef',
      vaid: '260217170123456789abcdef0123456789abcdef',
    );

    test('解析 user/login 的 ticket、code、userDto.age', () {
      final user = Uint8List.fromList([
        ..._stringField(11, 'user-1'),
        ..._stringField(12, 'tester'),
        ..._intField(18, 22),
      ]);
      final bytes = Uint8List.fromList([
        ..._stringField(1, '200'),
        ..._stringField(2, 'ok'),
        ..._messageField(11, user),
        ..._stringField(15, 'ticket+abc/def='),
        ..._stringField(19, 'trace-1'),
      ]);
      final result = sdk.parseGameAccounts(bytes);
      expect(result.ok, isTrue);
      expect(result.ticket, 'ticket+abc/def=');
      expect(result.age, 22);
      expect(result.userId, 'user-1');
      expect(result.traceId, 'trace-1');
    });

    test('解析 account-latest-role 的多个角色', () {
      Uint8List account(String id, String role, int loginTime) =>
          Uint8List.fromList([
            ..._stringField(11, 'user-$id'),
            ..._stringField(12, id),
            ..._stringField(13, 'realm-$id'),
            ..._stringField(14, '区服'),
            ..._stringField(15, 'role-$id'),
            ..._stringField(16, role),
            ..._intField(17, loginTime),
            ..._intField(18, 5),
            ..._stringField(19, 'GU$id'),
          ]);
      final bytes = Uint8List.fromList([
        ..._stringField(1, '200'),
        ..._stringField(2, 'ok'),
        ..._messageField(11, account('a1', '角色一', 100)),
        ..._messageField(11, account('a2', '角色二', 200)),
      ]);
      final result = sdk.parseLatestRoles(bytes);
      expect(result.ok, isTrue);
      expect(result.accounts.length, 2);
      expect(result.accounts[0].accountId, 'a1');
      expect(result.accounts[0].roleName, '角色一');
      expect(result.accounts[1].loginTime, 200);
    });
  });
}
