import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yys_scanner_login/channels/impl/bilibili_adapter.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/bilibili_login.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';
import 'package:yys_scanner_login/core/protocol/netease_sauth.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/ui/bilibili_login_page.dart';

void main() {
  group('Bilibili login signing', () {
    test('sorts parameter names and excludes sign', () {
      final first = BilibiliLogin.sign({
        'timestamp': '1700000000',
        'game_id': '166',
      }, 'appkey');
      final reordered = BilibiliLogin.sign({
        'game_id': '166',
        'timestamp': '1700000000',
        'sign': 'ignored',
      }, 'appkey');
      expect(first, reordered);
      expect(first, hasLength(32));
    });

    test('omits null values from the signature source', () {
      expect(
        BilibiliLogin.sign({'a': '1', 'b': null}, 'key'),
        BilibiliLogin.sign({'a': '1'}, 'key'),
      );
    });
  });

  testWidgets(
    'continues polling until phone confirmation and returns account',
    (tester) async {
      final dio = Dio();
      final pollResponses = <Map<String, Object?>>[
        {'code': 122022, 'message': '等待扫码'},
        {'code': '122024', 'message': '扫码成功，请在手机上确认'},
        {
          'code': 0,
          'data': {'uid': 42, 'access_key': 'test-key', 'uname': '测试账号'},
        },
      ].iterator;
      var polls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            final Map<String, Object?> response;
            if (options.path == BilibiliLogin.generateUrl) {
              response = {'code': 0, 'ticket': 'test-ticket'};
            } else {
              expect(options.path, BilibiliLogin.pollUrl);
              expect(pollResponses.moveNext(), isTrue);
              polls++;
              response = pollResponses.current;
            }
            handler.resolve(
              Response(requestOptions: options, data: jsonEncode(response)),
            );
          },
        ),
      );
      final adapter = BilibiliAdapter(
        entry: const ChannelEntry(
          appChannel: BilibiliAdapter.id,
          packageName: '',
          logKey: '',
          params: {'bili_game_id': '166', 'app_key': 'test-key'},
        ),
        device: const DeviceProfile(udid: 'test-device'),
        sauth: NeteaseSauth(dio),
      );
      ({MyappSession session, String? nickname})? account;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  account = await BilibiliLoginPage.open(
                    context,
                    adapter: adapter,
                    login: BilibiliLogin(dio),
                  );
                },
                child: const Text('登录'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('登录'));
      await tester.pumpAndSettle();

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('等待扫码；如已扫码，请在手机上确认登录。'), findsOneWidget);
      expect(account, isNull);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('已扫码，请在手机上确认登录…'), findsOneWidget);
      expect(account, isNull);

      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(polls, 3);
      expect(find.byType(BilibiliLoginPage), findsNothing);
      expect(account?.session.openid, '42');
      expect(account?.nickname, '测试账号');
    },
  );

  test('does not treat a failed authorization as waiting', () async {
    final dio = Dio();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.resolve(
            Response(
              requestOptions: options,
              data: '{"code":12345,"message":"授权失败"}',
            ),
          );
        },
      ),
    );

    await expectLater(
      BilibiliLogin(dio).pollQr(ticket: 'test', gameId: '166', appKey: 'test'),
      throwsA(
        isA<ProtocolException>().having((error) => error.code, 'code', 12345),
      ),
    );
  });
}
