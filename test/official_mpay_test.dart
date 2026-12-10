import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/channels/impl/official_netease_adapter.dart';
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
    test('registers device once, exchanges token, and confirms without enc_uuid', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final vault = AccountVault();
      final requests = <RequestOptions>[];

      final dio = Dio(BaseOptions(validateStatus: (_) => true));
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            if (options.path == NeteaseMpayOfficial.devicesUrl) {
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
              expect(options.queryParameters['game_id'], NeteaseMpayOfficial.gameId);
              return handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: jsonEncode({
                    'qrcode_info': {
                      'action': 1,
                      'uuid': '1234567890',
                      'game': {'game_alias': 'g37', 'id': NeteaseMpayOfficial.gameId},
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
        mpay: NeteaseMpayOfficial(dio),
        vault: vault,
      );

      // 1. Prepare auth -> registers device once + requests preauth token
      final prep = await adapter.prepareDashenAuth();
      expect(prep.deviceId, 'syn_device_123-d');
      expect(prep.accessToken, 'preauth_32hex');
      expect(await vault.loadMpayDeviceId(), 'syn_device_123-d');

      // Second prepare reuses persisted device_id without hitting /devices
      await adapter.prepareDashenAuth();
      expect(
        requests.where((r) => r.path == NeteaseMpayOfficial.devicesUrl).length,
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
  });
}
