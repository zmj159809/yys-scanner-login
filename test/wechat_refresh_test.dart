import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/protocol/wechat_refresh.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';

void main() {
  late Dio client;
  late int calls;
  late Map<String, Object> reply;
  setUp(() {
    calls = 0;
    reply = {
      'openid': 'user',
      'access_token': 'new',
      'refresh_token': 'rotated',
      'expires_in': 7200,
    };
    client = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            expect(options.followRedirects, isFalse);
            expect(options.queryParameters['refresh_token'], 'refresh');
            if (reply.isEmpty) {
              handler.reject(
                DioException.connectionTimeout(
                  timeout: Duration.zero,
                  requestOptions: options,
                ),
              );
            } else {
              handler.resolve(
                Response(requestOptions: options, data: jsonEncode(reply)),
              );
            }
          },
        ),
      );
  });
  MyappSession session(int remaining, {String? rtk = 'refresh'}) =>
      MyappSession(
        atk: 'original',
        rtk: rtk,
        openid: 'user',
        pfKey: 'channel',
        atkExpire: 7200,
        issuedAt:
            DateTime.now().millisecondsSinceEpoch ~/ 1000 - 7200 + remaining,
      );
  Future<MyappSession> run(MyappSession old) =>
      refreshWechatIfNeeded(client, 'app', old);

  test('有效期充足或尚有效但缺刷新凭据时不请求', () async {
    for (final old in [session(900), session(120, rtk: null)]) {
      expect(await run(old), same(old));
    }
    expect(calls, 0);
  });
  for (final remaining in [600, -1]) {
    test('剩余 $remaining 秒时刷新并保留渠道字段', () async {
      final updated = await run(session(remaining));
      expect(calls, 1);
      expect(updated.isValid, isTrue);
      expect(updated.atk, 'new');
      expect(updated.rtk, 'rotated');
      expect(updated.pfKey, 'channel');
    });
  }
  test('缺失或失效刷新凭据提示重新授权', () async {
    final matcher = throwsA(WechatRefreshFailure.reauthorize);
    await expectLater(run(session(-1, rtk: null)), matcher);
    expect(calls, 0);
    for (final code in [40030, 42002]) {
      reply = {'errcode': code};
      await expectLater(run(session(-1)), matcher);
    }
  });
  test('账号不符、响应不完整或超时均保留凭据并允许重试', () async {
    final old = session(-1);
    for (final invalid in [
      {...reply, 'openid': 'other'},
      {...reply, 'refresh_token': ''},
      <String, Object>{},
    ]) {
      reply = invalid;
      await expectLater(run(old), throwsA(WechatRefreshFailure.retry));
      expect(old.rtk, 'refresh');
    }
  });
}
