import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yys_scanner_login/channels/channel_adapter.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';
import 'package:yys_scanner_login/core/protocol/netease_qr.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/ui/confirm_login_sheet.dart';

void main() {
  const session = MyappSession(
    atk: 'fake-atk',
    openid: 'fake-openid',
    atkExpire: 3600,
    issuedAt: 0,
  );
  const config = ChannelConfig(
    gameId: 'g37',
    logKey: 'fake-log-key',
    channels: {},
    clientVersions: ClientVersions(gv: '157', gvn: '1.5.80', cv: 'a1.5.0'),
  );

  Dio buildDio({
    required String? gameAlias,
    String gameName = '阴阳师',
    String longId = 'aecflsysdmaaaag3-g-g37',
  }) {
    final dio = Dio(BaseOptions(validateStatus: (_) => true));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          if (options.path.endsWith('/qrcode/scan')) {
            return handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode({
                  'qrcode_info': {
                    'action': 1,
                    'uuid': '1234567890',
                    'game': {
                      'game_alias': ?gameAlias,
                      'name': gameName,
                      'qrcode_channel_name': '桌面模拟器',
                      'id': longId,
                    },
                  },
                }),
              ),
            );
          }
          if (options.path.endsWith('/qrcode/confirm_login')) {
            return handler.resolve(
              Response(requestOptions: options, statusCode: 200, data: '{}'),
            );
          }
          return handler.next(options);
        },
      ),
    );
    return dio;
  }

  Future<void> openSheet(
    WidgetTester tester,
    Dio dio, {
    ChannelAdapter? adapter,
    ChannelConfig targetConfig = config,
  }) async {
    final qrCode = NeteaseQr.parse(
      'https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=1234567890',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => ConfirmLoginSheet.show(
                  context,
                  qrCode: qrCode,
                  adapter: adapter ?? _FakeAdapter(),
                  session: session,
                  config: targetConfig,
                  qr: NeteaseQr(dio),
                  nickname: '测试账号',
                ),
                child: const Text('打开确认框'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开确认框'));
    await tester.pumpAndSettle();
  }

  testWidgets('先展示服务端核验出的游戏与二维码生成端，再允许确认登录', (tester) async {
    await openSheet(tester, buildDio(gameAlias: 'g37'));

    expect(find.text('服务端核验结果'), findsOneWidget);
    expect(find.text('阴阳师（g37）'), findsOneWidget);
    expect(find.text('桌面模拟器'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认登录'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '确认登录'));
    await tester.pumpAndSettle();
    expect(find.text('登录成功，请回到 PC 端查看。'), findsOneWidget);
  });

  testWidgets('服务端返回其它游戏时拒绝进入确认登录', (tester) async {
    await openSheet(tester, buildDio(gameAlias: 'other-game'));

    expect(find.text('无法核验二维码'), findsOneWidget);
    expect(find.textContaining('二维码属于其它游戏'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认登录'), findsNothing);
  });

  testWidgets('服务端未返回游戏身份时禁止确认登录', (tester) async {
    await openSheet(tester, buildDio(gameAlias: null));

    expect(find.text('无法核验二维码'), findsOneWidget);
    expect(find.textContaining('服务端未返回游戏身份信息'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认登录'), findsNothing);
  });

  testWidgets('第五人格配置下允许同游戏确认登录', (tester) async {
    const h55Config = ChannelConfig(
      gameId: 'h55',
      name: '第五人格',
      logKey: 'SvShWXDcmogbZJoU3YWe3Su3Ci-mCRcw',
      channels: {},
      clientVersions: ClientVersions(
        gv: '251881013',
        gvn: '2025.0707.1013',
        cv: 'a5.10.0',
      ),
    );

    await openSheet(
      tester,
      buildDio(gameAlias: 'h55', gameName: '第五人格', longId: 'h55'),
      targetConfig: h55Config,
    );
    expect(find.text('第五人格（h55）'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认登录'), findsOneWidget);
  });

  testWidgets('第五人格配置下误扫阴阳师二维码时禁止确认', (tester) async {
    const h55Config = ChannelConfig(
      gameId: 'h55',
      name: '第五人格',
      logKey: 'SvShWXDcmogbZJoU3YWe3Su3Ci-mCRcw',
      channels: {},
      clientVersions: ClientVersions(
        gv: '251881013',
        gvn: '2025.0707.1013',
        cv: 'a5.10.0',
      ),
    );

    await openSheet(
      tester,
      buildDio(gameAlias: 'g37', gameName: '阴阳师'),
      targetConfig: h55Config,
    );
    expect(find.text('无法核验二维码'), findsOneWidget);
    expect(find.textContaining('请返回首页从左侧边栏切换游戏后，重新选号扫码'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '确认登录'), findsNothing);
  });

  testWidgets('prepare 失败时展示渠道、阶段、状态码与原始响应', (tester) async {
    await openSheet(
      tester,
      buildDio(gameAlias: 'g37'),
      adapter: _ThrowingAdapter(),
    );

    expect(find.text('无法核验二维码'), findsOneWidget);
    expect(find.textContaining('user unactivated'), findsOneWidget);
    expect(find.textContaining('渠道：测试服（fake）'), findsOneWidget);
    expect(find.textContaining('阶段：uni_sauth'), findsOneWidget);
    expect(find.textContaining('code=400 subcode=1'), findsOneWidget);
    expect(find.textContaining('原始响应：'), findsOneWidget);
    // 已知状态给出可操作的提示。
    expect(find.textContaining('网易侧判定该账号未激活'), findsOneWidget);
  });
}

/// 模拟渠道侧换取凭据失败（如 uni_sauth 返回 "user unactivated"）。
class _ThrowingAdapter implements ChannelAdapter {
  @override
  String get adapterId => 'fake';

  @override
  String get loginChannel => 'fake';

  @override
  String get displayName => '测试服';

  @override
  String? get loginUrl => null;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async => throw ProtocolException(
    'uni_sauth',
    'user unactivated',
    code: 400,
    subcode: 1,
    raw: '{"code":400,"subcode":1,"status":"user unactivated"}',
  );
}

class _FakeAdapter implements ChannelAdapter {
  @override
  String get adapterId => 'fake';

  @override
  String get loginChannel => 'fake';

  @override
  String get displayName => '测试服';

  @override
  String? get loginUrl => null;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async => {'token': 'fake-token'};
}
