import 'dart:convert';

import 'package:dio/dio.dart';

import 'ysdk_qq.dart';

enum WechatRefreshFailure { reauthorize, retry }

bool canRefreshWechat(MyappSession session) =>
    session.rtk?.trim().isNotEmpty == true;

/// 返回原对象表示无需写回。请求 URL 包含凭据，禁止将原始异常传递给 UI。
Future<MyappSession> refreshWechatIfNeeded(
  Dio dio,
  String appId,
  MyappSession session,
) async {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (session.issuedAt + session.atkExpire - now > 600) return session;
  if (!canRefreshWechat(session)) {
    if (session.isValid) return session;
    throw WechatRefreshFailure.reauthorize;
  }
  try {
    final response = await dio.get<String>(
      'https://api.weixin.qq.com/sns/oauth2/refresh_token',
      queryParameters: {
        'appid': appId,
        'grant_type': 'refresh_token',
        'refresh_token': session.rtk,
      },
      options: Options(
        responseType: ResponseType.plain,
        followRedirects: false,
        validateStatus: (s) => s == 200,
      ),
    );
    final data = jsonDecode(response.data ?? '');
    if (data is! Map) throw WechatRefreshFailure.retry;
    final error = data['errcode'];
    if (error == 40030 || error == 42002) {
      throw WechatRefreshFailure.reauthorize;
    }
    final access = data['access_token'];
    final refresh = data['refresh_token'];
    final ttl = data['expires_in'];
    if ((error != null && error != 0) ||
        data['openid'] != session.openid ||
        access is! String ||
        access.trim().isEmpty ||
        refresh is! String ||
        refresh.trim().isEmpty ||
        ttl is! int ||
        ttl <= 0) {
      throw WechatRefreshFailure.retry;
    }
    return MyappSession.fromJson({
      ...session.toJson(),
      'atk': access,
      'rtk': refresh,
      'issued_at': now,
      'atk_expire': ttl,
    });
  } on DioException {
    throw WechatRefreshFailure.retry;
  } on FormatException {
    throw WechatRefreshFailure.retry;
  }
}
