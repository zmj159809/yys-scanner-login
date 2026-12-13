import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/channels/impl/official_netease_adapter.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';
import 'package:yys_scanner_login/core/protocol/netease_mpay_official.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/core/storage/account_vault.dart';

void main() {
  const device = DeviceProfile(udid: '0123456789abcdef');

  group('NeteaseMpayOfficial helpers', () {
    test('builds valid Dashen auth URI', () {
      final uri = NeteaseMpayOfficial.dashenAuthUri('abc123token');
      expect(uri.scheme, 'neteaseglauthlogin');
      expect(uri.host, 'applinks');
      expect(uri.queryParameters['action'], 'authlogin');
      expect(uri.queryParameters['code'], 'abc123token');
      expect(uri.queryParameters['from'], 'g37');
    });

    test('extracts s field from 1-<b64> token as fallback EXT_ACCESS_TOKEN', () {
      final payload = base64.encode(utf8.encode(jsonEncode({'s': 'ext_xyz'})));
      expect(
        NeteaseMpayOfficial.extractExtTokenFromMpayToken('1-$payload'),
        'ext_xyz',
      );
      expect(NeteaseMpayOfficial.extractExtTokenFromMpayToken('invalid'), isNull);
    });

    test('deriveUrsUdid produces deterministic 40-char lowercase hex', () {
      final a = NeteaseMpayOfficial.deriveUrsUdid(device.udid);
      final b = NeteaseMpayOfficial.deriveUrsUdid(device.udid);
      expect(a, b);
      expect(a, matches(RegExp(r'^[0-9a-f]{40}$')));
    });
  });

  group('OfficialNeteaseAdapter end-to-end protocol flow', () {
    Future<void> exerciseFlow(OfficialGameConfig config) async {
      FlutterSecureStorage.setMockInitialValues({});
      final vault = AccountVault();
      final dioClient = Dio(BaseOptions(validateStatus: (_) => true));
      final mpay = NeteaseMpayOfficial(dioClient, gameConfig: config);
      final requests = <RequestOptions>[];

      dioClient.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            final values = options.method == 'GET' ? options.queryParameters : options.data as Map;
            expect(values['game_id'], config.gameId);
            expect(values['jf_game_id'], config.jfGameId);
            if (options.path == mpay.gameDevicesUrl) {
              final data = options.data as Map<String, dynamic>;
              expect(data['system_name'], 'android');
              expect(data['device_type'], '1');
              expect(data['unique_id'], device.udid);
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 201,
                  data: jsonEncode({
                    'device': {
                      'id': 'syn_device_123-d',
                      'key': 'k1',
                      'urs_device_id': 'u1',
                    },
                  }),
                ),
              );
            }
            if (options.path == NeteaseMpayOfficial.preauthUrl) {
              final data = options.data as Map<String, dynamic>;
              expect(data['device_id'], 'syn_device_123-d');
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({'access_token': 'preauth_32hex'}),
                ),
              );
            }
            if (options.path == NeteaseMpayOfficial.tokenLoginUrl) {
              final data = options.data as Map<String, dynamic>;
              expect(data['device_id'], 'syn_device_123-d');
              expect(data['access_token'], 'preauth_32hex');
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'user': {
                      'id': 'syn_user_001',
                      'token': '1-eyJzIjogImZhbGxiYWNrX3MifQ==',
                      'ext_access_token': 'yd_ext_token_123',
                      'client_username': '185****0000',
                      'realname_status': 1,
                      'need_aas': false,
                    },
                  }),
                ),
              );
            }
            if (options.path == NeteaseMpayOfficial.scanUrl) {
              expect(options.queryParameters['uuid'], '1234567890');
              expect(options.queryParameters['game_id'], config.gameId);
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'qrcode_info': {
                      'action': 1,
                      'uuid': '1234567890',
                      'game': {'game_alias': config.jfGameId, 'id': config.gameId},
                    },
                  }),
                ),
              );
            }
            if (options.path == NeteaseMpayOfficial.confirmUrl) {
              final data = options.data as Map<String, dynamic>;
              expect(data.containsKey('enc_uuid'), isFalse);
              expect(data['login_channel'], 'netease');
              expect(data['pay_channel'], 'netease');
              expect(data['device_id'], 'syn_device_123-d');
              expect(data['uuid'], '1234567890');
              expect(
                jsonDecode(data['extra_unisdk_data'] as String),
                {'EXT_ACCESS_TOKEN': 'yd_ext_token_123'},
              );
              return handler.resolve(
                Response(requestOptions: options, statusCode: 200, data: '{}'),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final adapter = OfficialNeteaseAdapter(
        device: device,
        mpay: mpay,
        vault: vault,
      );

      // 1. Prepare auth -> registers device once + requests preauth token
      final prep = await adapter.prepareDashenAuth();
      expect(prep.deviceId, 'syn_device_123-d');
      expect(prep.accessToken, 'preauth_32hex');
      expect(await vault.loadMpayDeviceId(gameId: config.jfGameId), 'syn_device_123-d');

      // Second prepare reuses persisted device_id without hitting /devices
      await adapter.prepareDashenAuth();
      expect(
        requests.where((r) => r.path == mpay.gameDevicesUrl).length,
        1,
      );

      // 2. Exchange token
      final loginRes = await adapter.completeLogin(
        deviceId: prep.deviceId,
        accessToken: prep.accessToken,
      );
      expect(loginRes.session.openid, 'syn_user_001');
      expect(loginRes.session.pf, 'syn_device_123-d');
      expect(loginRes.session.payToken, 'yd_ext_token_123');
      expect(loginRes.nickname, '185****0000');

      // 3. Scan & confirm
      final stages = <String>[];
      final confirmRes = await adapter.scanAndConfirm(
        uuid: '1234567890',
        session: loginRes.session,
        onStage: stages.add,
      );
      expect(confirmRes, isEmpty);
      expect(stages, ['扫码 (qrcode/scan)...', '确认登录 (confirm_login)...']);
      if (config.jfGameId == 'h55') {
        expect(await vault.loadMpayDeviceId(gameId: 'g37'), isNull);
      }
    }

    test('registers device once, exchanges token, and confirms without enc_uuid',
        () => exerciseFlow(OfficialGameConfig.g37));

    // Only the short ID is real. Never ship this synthetic fixture in assets.
    test('h55 synthetic official flow stays isolated from g37 (offline)', () async {
      const fixture = OfficialGameConfig(
        gameId: 'mock-only-h55',
        jfGameId: 'h55',
        gv: '999',
        gvn: '9.9.9',
        cv: 'mock',
        sv: '35',
        appChannel: 'mock',
        packageName: 'invalid.example.mock',
        mcountAppKey: 'mock-only',
      );
      await exerciseFlow(fixture);
    });



    test('throws ProtocolException when QR belongs to another game', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final vault = AccountVault();
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode({
                'qrcode_info': {
                  'action': 1,
                  'game': {'game_alias': 'h55'},
                },
              }),
            ),
          ),
        ),
      );
      final adapter = OfficialNeteaseAdapter(
        device: device,
        mpay: NeteaseMpayOfficial(dio),
        vault: vault,
      );
      const session = MyappSession(
        atk: '1-eyJzIjogInMxIn0=',
        openid: 'u1',
        payToken: 'ext1',
        pf: 'dev-d',
        atkExpire: 3600,
        issuedAt: 1700000000,
      );
      expect(
        () => adapter.scanAndConfirm(
          uuid: '1234567890',
          session: session,
          onStage: (_) {},
        ),
        throwsA(isA<ProtocolException>()),
      );
    });

    test('re-registers device_id when cached device_id is rejected on preauth', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final vault = AccountVault();
      await vault.saveMpayDeviceId('stale_device-d');

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final data = options.data as Map<String, dynamic>;
            if (options.path == NeteaseMpayOfficial.preauthUrl) {
              if (data['device_id'] == 'stale_device-d') {
                return handler.resolve(
                  Response(
                    requestOptions: options,
                    statusCode: 400,
                    data: jsonEncode({'code': 1003, 'reason': 'invalid device'}),
                  ),
                );
              }
              expect(data['device_id'], 'fresh_device-d');
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({'access_token': 'new_preauth_token'}),
                ),
              );
            }
            if (options.path == NeteaseMpayOfficial.devicesUrl) {
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 201,
                  data: jsonEncode({
                    'device': {'id': 'fresh_device-d'},
                  }),
                ),
              );
            }
            return handler.reject(DioException(requestOptions: options));
          },
        ),
      );

      final adapter = OfficialNeteaseAdapter(
        device: device,
        mpay: NeteaseMpayOfficial(dio),
        vault: vault,
      );
      final prep = await adapter.prepareDashenAuth();
      expect(prep.deviceId, 'fresh_device-d');
      expect(prep.accessToken, 'new_preauth_token');
      expect(await vault.loadMpayDeviceId(), 'fresh_device-d');
    });

    test('parameterizes URLs, User-Agent, and Dashen URI from OfficialGameConfig', () async {
      const customConfig = OfficialGameConfig(
        gameId: 'custom-long-game-id',
        jfGameId: 'x99',
        gv: '999',
        gvn: '9.9.9',
        cv: 'a9.9.0',
        sv: '35',
        appChannel: 'netease.custom_dev',
        packageName: 'com.netease.custom',
        mcountAppKey: 'custom_mcount_key',
      );
      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      final mpay = NeteaseMpayOfficial(dio, gameConfig: customConfig);

      expect(
        mpay.gameDevicesUrl,
        'https://service.mkey.163.com/mpay/games/custom-long-game-id/devices',
      );
      expect(
        mpay.gameUserInfoUrl('dev1', 'user1'),
        'https://service.mkey.163.com/mpay/games/custom-long-game-id/devices/dev1/users/user1',
      );
      expect(
        mpay.buildUserAgent(device),
        startsWith('com.netease.custom/999 NeteaseMobileGame/a9.9.0'),
      );
      expect(
        mpay.buildDashenAuthUri('tok').queryParameters['from'],
        'x99',
      );
      final params = mpay.buildCommonParams(device);
      expect(params['game_id'], 'custom-long-game-id');
      expect(params['jf_game_id'], 'x99');
      expect(params['mcount_app_key'], 'custom_mcount_key');
    });
  });
}
