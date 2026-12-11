import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/protocol/honor_login.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';
import 'package:yys_scanner_login/core/protocol/huawei_login.dart';
import 'package:yys_scanner_login/core/protocol/m4399_login.dart';
import 'package:yys_scanner_login/core/protocol/netease_sauth.dart';
import 'package:yys_scanner_login/core/protocol/qr_login.dart';
import 'package:yys_scanner_login/core/protocol/vivo_login.dart';
import 'package:yys_scanner_login/core/protocol/wechat_login.dart';
import 'package:yys_scanner_login/core/protocol/xiaomi_login.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';

void main() {
  test('渠道配置的标量块仍保留为参数', () {
    final entry = ChannelEntry.fromJson({
      'app_channel': 'xiaomi_app',
      'package_name': 'com.netease.onmyoji',
      'log_key': 'k',
      'xiaomi_app': 'mi_2882303761517467169',
    });
    expect(entry.params['xiaomi_app'], 'mi_2882303761517467169');
  });

  test('MyappSession 的渠道私有 extra 会随 JSON 持久化', () {
    const session = MyappSession(
      atk: 'token',
      openid: 'uid',
      atkExpire: 60,
      issuedAt: 10,
      extra: {
        'refreshToken': 'rt',
        'nested': {'a': 1},
      },
    );
    final restored = MyappSession.fromJson(
      jsonDecode(jsonEncode(session.toJson())) as Map<String, dynamic>,
    );
    expect(restored.extra['refreshToken'], 'rt');
    expect((restored.extra['nested'] as Map)['a'], 1);
  });

  test('微信扫码先取 YSDK 二维码再取微信 qrcode/uuid', () async {
    final dio = Dio();
    var calls = 0;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          if (calls == 1) {
            expect(options.path, 'https://ysdk.qq.com/auth/wx_scan_code_login');
            expect(options.queryParameters['appid'], 'wx_test');
            handler.resolve(
              Response(
                requestOptions: options,
                data: jsonEncode({
                  'ret': 0,
                  'msg': 'ok',
                  'noncestr': 'n',
                  'scope': 's',
                  'wx_appid': 'wx_test',
                  'loginplatform': '2',
                  'sig': 'sig',
                  'appid': 'wx_test',
                  'timestamp': '123',
                }),
              ),
            );
            return;
          }
          expect(
            options.path,
            'https://open.weixin.qq.com/connect/sdk/qrconnect',
          );
          handler.resolve(
            Response(
              requestOptions: options,
              data: jsonEncode({
                'uuid': 'qr-uuid',
                'qrcode': {'qrcodebase64': 'aGVsbG8='},
              }),
            ),
          );
        },
      ),
    );
    final qr = await WechatLogin(dio)
        .createQr(wxAppId: 'wx_test', offerId: 'offer');
    expect(qr.uuid, 'qr-uuid');
    expect(qr.imageBase64, 'aGVsbG8=');
    expect(qr.offerId, 'offer');
  });

  test('小米 AES-ECB 加密可往返', () {
    const plain = 'fuid=abc&devAppId=123&toke=st';
    final encrypted = XiaomiLogin.encryptAesEcb(plain);
    expect(XiaomiLogin.decryptAesEcb(encrypted), plain);
  });

  test('小米响应按 MIME Base64（76 字符换行）也能解密', () {
    const plain =
        '{"code":0,"uuid":"0123456789abcdef0123456789abcdef",'
        '"st":"abcdefghijklmnopqrstuvwxyz012345","nickname":"tester"}';
    final encrypted = XiaomiLogin.encryptAesEcb(plain);
    final wrapped = StringBuffer();
    for (var i = 0; i < encrypted.length; i += 76) {
      final end = i + 76 < encrypted.length ? i + 76 : encrypted.length;
      wrapped
        ..write(encrypted.substring(i, end))
        ..write('\r\n');
    }
    expect(wrapped.length, greaterThan(encrypted.length));
    expect(XiaomiLogin.decryptAesEcb(wrapped.toString()), plain);
    final json = XiaomiLogin.decryptResponse(wrapped.toString());
    expect(json['uuid'], '0123456789abcdef0123456789abcdef');
  });

  test('小米响应解密失败时异常携带原始报文', () {
    expect(
      () => XiaomiLogin.decryptResponse('<!doctype html>'),
      throwsA(
        isA<ProtocolException>()
            .having((e) => e.stage, 'stage', 'xiaomi_decrypt')
            .having((e) => e.raw, 'raw', '<!doctype html>'),
      ),
    );
  });

  test('uni_sauth 可按渠道选择 CustomEncoder 或标准 JSON', () async {
    final bodies = <String>[];
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          bodies.add(options.data as String);
          handler.resolve(
            Response(
              requestOptions: options,
              data: jsonEncode({
                'unisdk_login_json': base64Encode(
                  utf8.encode(jsonEncode({'username': 'u'})),
                ),
              }),
            ),
          );
        },
      ),
    );
    final sauth = NeteaseSauth(dio);
    await sauth.uniSauth(payload: {'path': 'a/b'}, gameId: 'g37', logKey: 'k');
    await sauth.uniSauth(
      payload: {'path': 'a/b'},
      gameId: 'g37',
      logKey: 'k',
      customEncodeBody: false,
    );
    expect(bodies[0], contains(r'a\/b'));
    expect(bodies[1], contains('a/b'));
  });

  test('4399 只认精确 callback 路径并提取 refresh_token', () {
    final login = M4399Login(Dio());
    final cb = login.parseCallback(
      'https://m.4399api.com/openapi/oauth-callback.html'
      '?refresh_token=rt&expires_in=3600',
    );
    expect(cb?.refreshToken, 'rt');
    expect(cb?.expiresIn, 3600);
    expect(
      login.parseCallback('https://m.4399api.com/other.html?refresh_token=x'),
      isNull,
    );
  });

  test('4399 callback JSON 解析出 uid/state/access_token', () {
    final login = M4399Login(Dio());
    final c = login.credentialFromBody(
      jsonEncode({
        'code': 200,
        'result': {
          'uid': '42',
          'state': 'business-state',
          'access_token': 'at',
          'nick': '玩家',
        },
      }),
    );
    expect(c?.uid, '42');
    expect(c?.state, 'business-state');
    expect(c?.accessToken, 'at');
    expect(c?.nick, '玩家');
  });

  test('vivo 多小号优先最近登录', () {
    final account = VivoAccount(
      openId: 'parent',
      nickName: '父账号',
      subAccounts: const [
        VivoSubAccount(
          subOpenId: 'a',
          nickName: 'A',
          openToken: '',
          lastLogin: false,
        ),
        VivoSubAccount(
          subOpenId: 'b',
          nickName: 'B',
          openToken: '',
          lastLogin: true,
        ),
      ],
    );
    expect(account.preferred.subOpenId, 'b');
  });

  test('华为二维码轮询延续会话 Cookie 并区分已扫码/已确认', () async {
    final cookies = <String?>[];
    var calls = 0;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          if (calls == 1) {
            expect(options.path, endsWith('/DimensionalCode/getqrInfo'));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                headers: Headers.fromMap({
                  'set-cookie': [
                    'JSESSIONID=sess; Path=/DimensionalCode; Secure; HttpOnly',
                    'qRCode=QrCode_x; Path=/DimensionalCode; Secure; HttpOnly',
                  ],
                }),
                data: jsonEncode({
                  'content': 'https://id1.cloud.huawei.com/qrcode/login.jsp?qRCode=QrCode_x',
                  'qrCode': 'QrCode_x',
                  'qrToken': 'token',
                  'expiredTime':
                      '${DateTime.now().millisecondsSinceEpoch + 180000}',
                }),
              ),
            );
            return;
          }
          cookies.add(options.headers['Cookie']?.toString());
          final body = calls == 2
              ? {'resultCode': '103000202'}
              : {
                  'resultCode': '0',
                  'userID': 'uid',
                  'userAccount': 'acc',
                  'code': 'c',
                  'siteID': '1',
                  'accountType': '0',
                };
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode(body),
            ),
          );
        },
      ),
    );
    final login = HuaweiLogin(
      dio,
      device: const HuaweiDevice(
        uuid: 'uuid',
        deviceId: 'device',
        brand: 'HUAWEI',
        manufacturer: 'HUAWEI',
        phoneType: 'phone',
        androidVersion: '12',
        romVersion: 'rom',
      ),
    );
    final qr = await login.createQr();
    final scanned = await login.poll(qr);
    expect(scanned.status, HuaweiPollStatus.scanned);
    expect(cookies.single, contains('JSESSIONID=sess'));
    expect(cookies.single, contains('qRCode=QrCode_x'));
    final confirmed = await login.poll(qr);
    expect(confirmed.status, HuaweiPollStatus.confirmed);
    expect(confirmed.scan?.userId, 'uid');
    expect(cookies.last, contains('JSESSIONID=sess'));
  });

  test('荣耀二维码轮询延续 getqrInfo 会话 Cookie', () async {
    final cookies = <String?>[];
    var calls = 0;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          if (calls == 1) {
            expect(options.path, endsWith('/DimensionalCode/getqrInfo'));
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                headers: Headers.fromMap({
                  'set-cookie': [
                    'JSESSIONID=sess; Path=/; Secure; HttpOnly',
                    'qRCode=QrCode_y; Path=/DimensionalCode/; Secure; HttpOnly',
                  ],
                }),
                data: jsonEncode({
                  'content':
                      'https://hnid-drcn.cloud.hihonor.com/qrcode/login.jsp'
                      '?qRCode=QrCode_y&qrSiteID=1',
                  'qrToken': 'token',
                }),
              ),
            );
            return;
          }
          cookies.add(options.headers['Cookie']?.toString());
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode({'resultCode': '103000200'}),
            ),
          );
        },
      ),
    );
    final login = HonorLogin(dio, deviceId: 'uuid');
    final qr = await login.createQr();
    expect(qr.qrCode, 'QrCode_y');
    final poll = await login.poll(qr);
    expect(poll.status, HonorPollStatus.waiting);
    expect(cookies.single, contains('JSESSIONID=sess'));
    expect(cookies.single, contains('qRCode=QrCode_y'));
  });

  test('荣耀 OAuth 授权地址包含 PKCE 与回调参数', () {
    final entry = ChannelEntry.fromJson({
      'app_channel': 'honor_sdk',
      'package_name': 'com.netease.onmyoji.honor',
      'log_key': 'k',
      'honor_sdk': {
        'app_id': '104451104',
        'package_name': 'com.netease.onmyoji.honor',
      },
    });
    final request = HonorLogin(
      Dio(),
      deviceId: 'uuid',
    ).createOAuthRequest(entry);
    final uri = Uri.parse(request.url);
    expect(uri.host, 'login.platform.hihonorcloud.com');
    expect(uri.path, '/oauth2/v3/authorize');
    expect(uri.queryParameters['client_id'], '104451104');
    expect(uri.queryParameters['redirect_uri'], 'honorid://redirect_url');
    expect(uri.queryParameters['response_type'], 'code');
    expect(uri.queryParameters['code_challenge_method'], 'S256');
    expect(uri.queryParameters['code_challenge'], isNotEmpty);
    expect(uri.queryParameters['state'], request.state);
    expect(uri.queryParameters['state'], isNotEmpty);
    expect(uri.queryParameters['scope'], contains('openid'));
  });

  test('荣耀静默换票失败时带上服务端错误详情', () async {
    var calls = 0;
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          calls++;
          if (options.path.endsWith('/aggregate/config')) {
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({'errorCode': 0}),
              ),
            );
            return;
          }
          expect(options.path, endsWith('/oauth2/v3/silent_token'));
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode({
                'error': 'invalid_grant',
                'error_description': 'service token invalid',
              }),
            ),
          );
        },
      ),
    );
    final entry = ChannelEntry.fromJson({
      'app_channel': 'honor_sdk',
      'package_name': 'com.netease.onmyoji.honor',
      'log_key': 'k',
      'honor_sdk': {
        'app_id': '104451104',
        'package_name': 'com.netease.onmyoji.honor',
      },
    });
    final login = HonorLogin(dio, deviceId: 'uuid');
    const account = HonorAccount(
      serviceToken: '0123456789abcdefghij',
      siteId: '1',
      deviceId: 'uuid',
      userId: 'uid',
      nickName: '',
    );
    await expectLater(
      () => login.authorizationCode(account, entry),
      throwsA(
        isA<ProtocolException>().having(
          (e) => e.message,
          'message',
          allOf(contains('invalid_grant'), contains('service token invalid')),
        ),
      ),
    );
    expect(calls, 2);
  });

  test('荣耀静默换票失败后走网页授权兜底', () async {
    final login = _FakeHonorLogin();
    final flow = HonorQrFlow(
      login: login,
      entry: _honorEntry(),
      authorize: (url, state) async {
        login.events.add('oauth:$url:$state');
        return 'oauth-code';
      },
    );
    final challenge = await flow.start();
    final result = await flow.poll(challenge);
    expect(result.status, QrPollStatus.success);
    expect(result.session?.openid, 'openid');
    expect(login.events, [
      'silent',
      'oauth:https://auth.example:state',
      'login:oauth-code',
    ]);
  });
}

class _FakeHonorLogin extends HonorLogin {
  _FakeHonorLogin() : super(Dio(), deviceId: 'uuid');

  final events = <String>[];

  @override
  Future<HonorQr> createQr() async => const HonorQr(
    content: 'https://hnid-drcn.cloud.hihonor.com/qrcode/login.jsp?qRCode=Q',
    qrCode: 'Q',
    qrToken: 'token',
    siteId: '1',
    deviceId: 'uuid',
  );

  @override
  Future<HonorPoll> poll(HonorQr qr) async => const HonorPoll(
    HonorPollStatus.confirmed,
    userID: 'uid',
    userAccount: 'acc',
    authCode: 'auth',
    siteId: '1',
  );

  @override
  Future<HonorAccount> exchange(HonorQr qr, HonorPoll scan) async =>
      const HonorAccount(
        serviceToken: '0123456789abcdefghij',
        siteId: '1',
        deviceId: 'uuid',
        userId: 'uid',
        nickName: 'nick',
      );

  @override
  Future<String> authorizationCode(
    HonorAccount account,
    ChannelEntry entry,
  ) async {
    events.add('silent');
    throw ProtocolException('honor_silent_token', '未返回授权 code');
  }

  @override
  HonorOAuthRequest createOAuthRequest(ChannelEntry entry) =>
      const HonorOAuthRequest(url: 'https://auth.example', state: 'state');

  @override
  Future<HonorUnionToken> gameCenterLogin({
    required String oauthCode,
    required ChannelEntry entry,
  }) async {
    events.add('login:$oauthCode');
    return const HonorUnionToken(
      openId: 'openid',
      token: 'token',
      displayName: 'nick',
    );
  }
}

ChannelEntry _honorEntry() => ChannelEntry.fromJson({
  'app_channel': 'honor_sdk',
  'package_name': 'com.netease.onmyoji.honor',
  'log_key': 'k',
  'honor_sdk': {
    'app_id': '104451104',
    'package_name': 'com.netease.onmyoji.honor',
  },
});
