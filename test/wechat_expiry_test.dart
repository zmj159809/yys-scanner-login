import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/protocol/wechat_login.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/core/storage/account_vault.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final ttl in [null, 0, -1, 3600]) {
    test('微信 atk_expire=$ttl：解析并重新加载会话', () async {
      final dio = Dio();
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            handler.resolve(
              Response(
                requestOptions: options,
                data: jsonEncode({
                  'ret': 0,
                  'openid': 'mock-user',
                  'atk': 'mock-access',
                  'rtk': 'mock-refresh',
                  'atk_expire': ?ttl,
                }),
              ),
            );
          },
        ),
      );
      final credential = await WechatLogin(dio).verify(
        qr: const WechatQr(
          uuid: 'mock',
          imageBase64: '',
          timestamp: '1',
          sig: 'mock',
          offerId: 'mock',
          wxAppId: 'mock',
        ),
        code: 'mock',
      );
      final session = credential.session;
      expect(session.atkExpire, ttl != null && ttl > 0 ? ttl : 7200);
      const channel = 'myapp_wechat';
      await AccountVault().saveSession(adapterId: channel, session: session);
      final saved = await AccountVault().loadLatestSession(adapterId: channel);
      final restored = saved!.session;
      expect(restored.rtk, 'mock-refresh');
      expect(restored.issuedAt, session.issuedAt);
      expect(restored.atkExpire, session.atkExpire);
      expect(restored.isValid, isTrue);
    });
  }

  test('微信本地有效期：已满两小时即无效，即使存在刷新凭据', () {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    MyappSession aged(int seconds) => MyappSession(
      openid: 'mock-user',
      atk: 'mock-access',
      rtk: 'mock-refresh',
      issuedAt: now - seconds,
      atkExpire: 7200,
    );
    expect(aged(7140).isValid, isTrue);
    expect(aged(7200).isValid, isFalse);
    expect(aged(7201).isValid, isFalse);
  });
}
