import 'dart:convert';

import 'package:dio/dio.dart';

import '../crypto/sign.dart';
import 'http.dart';

/// Bilibili Game SDK QR login protocol for the g37 client.
class BilibiliLogin {
  BilibiliLogin(this.dio);

  final Dio dio;

  static const generateUrl =
      'https://wpg-api.biligame.com/api/pcg/qrcode/login/generate';
  static const pollUrl =
      'https://wpg-api.biligame.com/api/pcg/qrcode/login/status/poll';
  static const autoLoginUrl = 'https://wpg-api.biligame.com/api/pcg/auto.login';

  static String sign(Map<String, Object?> params, String appKey) {
    final keys = params.keys.where((key) => key != 'sign').toList()..sort();
    final values = keys
        .map((key) => params[key])
        .where((value) => value != null)
        .map((value) => value.toString())
        .join();
    return md5Hex('$values$appKey');
  }

  Future<BilibiliQrTicket> generateQr({
    required String gameId,
    required String appKey,
  }) async {
    final params = <String, Object?>{
      'game_id': gameId,
      'timestamp': _timestamp,
    };
    params['sign'] = sign(params, appKey);
    final json = await _postForm(generateUrl, params, 'bilibili_qr_generate');
    final ticket = json['ticket']?.toString();
    if (_code(json['code']) != 0 || ticket == null || ticket.isEmpty) {
      throw ProtocolException(
        'bilibili_qr_generate',
        json['message']?.toString() ?? '未能获取二维码 ticket',
        code: _code(json['code']),
      );
    }
    final redirect =
        json['redirect_url']?.toString() ??
        'https://game.bilibili.com/sdk/scanH5/';
    final baseId = json['game_base_id']?.toString() ?? '';
    final uri = Uri.parse(redirect).replace(
      queryParameters: {'ticket': ticket, 'fromNative': 'false', 'id': baseId},
    );
    return BilibiliQrTicket(ticket: ticket, content: uri.toString());
  }

  Future<BilibiliLoginResult?> pollQr({
    required String ticket,
    required String gameId,
    required String appKey,
    void Function(String status)? onWaiting,
  }) async {
    final params = <String, Object?>{
      'game_id': gameId,
      'is_gov_ver': '1',
      'merchant_id': '',
      'ticket': ticket,
      'timestamp': _timestamp,
      'zone_id': '',
    };
    params['sign'] = sign(params, appKey);
    final json = await _postForm(pollUrl, params, 'bilibili_qr_poll');
    final code = _code(json['code']);
    final message = json['message']?.toString().trim();
    if (code != 0) {
      if (code == 122024) {
        onWaiting?.call('已扫码，请在手机上确认登录…');
        return null;
      }
      if (code == 122022) {
        onWaiting?.call('等待扫码；如已扫码，请在手机上确认登录。');
        return null;
      }
      throw ProtocolException(
        'bilibili_qr_poll',
        message ?? '二维码登录请求失败',
        code: code,
      );
    }
    final data = json['data'];
    final fields = data is Map<String, dynamic> ? {...json, ...data} : json;
    final accessKey = fields['access_key']?.toString();
    final uid = fields['uid']?.toString();
    if (accessKey == null || accessKey.isEmpty || uid == null || uid.isEmpty) {
      onWaiting?.call('等待手机端完成授权…');
      return null;
    }
    return BilibiliLoginResult(
      accessKey: accessKey,
      uid: uid,
      nickname: fields['uname']?.toString(),
      expiresAt: _integer(fields['expires']),
    );
  }

  Future<BilibiliLoginResult> validateToken({
    required String accessKey,
    required String gameId,
    required String appKey,
  }) async {
    final params = <String, Object?>{
      'access_key': accessKey,
      'game_id': gameId,
      'is_gov_ver': 1,
    };
    params['sign'] = sign(params, appKey);
    final response = await dio.post<String>(
      autoLoginUrl,
      queryParameters: params,
    );
    final json = _decode(response.data, 'bilibili_auto_login');
    if (_code(json['code']) != 0) {
      throw ProtocolException(
        'bilibili_auto_login',
        json['message']?.toString() ?? 'Bilibili token 验证失败',
        code: _code(json['code']),
      );
    }
    final refreshedKey = json['access_key']?.toString();
    final uid = json['uid']?.toString();
    if (uid == null || uid.isEmpty) {
      throw ProtocolException('bilibili_auto_login', '响应缺少 uid');
    }
    return BilibiliLoginResult(
      accessKey: refreshedKey == null || refreshedKey.isEmpty
          ? accessKey
          : refreshedKey,
      uid: uid,
      nickname: json['uname']?.toString(),
      expiresAt: _integer(json['expires']),
    );
  }

  Future<Map<String, dynamic>> _postForm(
    String url,
    Map<String, Object?> params,
    String stage,
  ) async {
    final response = await dio.post<String>(
      url,
      data: params.map((key, value) => MapEntry(key, value?.toString() ?? '')),
      options: Options(contentType: Headers.formUrlEncodedContentType),
    );
    return _decode(response.data, stage);
  }

  static Map<String, dynamic> _decode(String? text, String stage) {
    try {
      return jsonDecode(text ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: text);
    }
  }

  static int? _code(Object? value) => int.tryParse(value?.toString() ?? '');

  static int? _integer(Object? value) => int.tryParse(value?.toString() ?? '');

  static String get _timestamp =>
      (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
}

class BilibiliQrTicket {
  const BilibiliQrTicket({required this.ticket, required this.content});

  final String ticket;
  final String content;
}

class BilibiliLoginResult {
  const BilibiliLoginResult({
    required this.accessKey,
    required this.uid,
    this.nickname,
    this.expiresAt,
  });

  final String accessKey;
  final String uid;
  final String? nickname;
  final int? expiresAt;
}
