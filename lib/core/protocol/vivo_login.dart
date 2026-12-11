import 'dart:convert';

import 'package:dio/dio.dart';

import '../util/json_value.dart';
import 'http.dart';

/// vivo 网页登录后的换票接口。对齐上游 `vivoLogin/vivoChannel.py`。
///
/// WebView 只负责拿到 `joint.vivo.com.cn` 的登录 Cookie；后续 get/use
/// 都是普通 HTTPS 表单，可在 Dart 侧完成。
class VivoLogin {
  VivoLogin(this.dio);

  final Dio dio;

  static const base = 'https://joint.vivo.com.cn';
  static const ua =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  Future<VivoAccount> fetchAccount({
    required String cookieHeader,
    required String gamePackage,
  }) async {
    final res = await dio.get<String>(
      '$base/h5/union/get',
      queryParameters: {'gamePackage': gamePackage},
      options: Options(headers: {'Cookie': cookieHeader, 'User-Agent': ua}),
    );
    final json = _decode(res.data, 'vivo_union_get');
    if (asInt(json['code']) != 0) {
      throw ProtocolException(
        'vivo_union_get',
        (json['msg'] ?? 'code != 0').toString(),
        code: asInt(json['code']),
      );
    }
    final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? {};
    final openId = data['openId']?.toString() ?? '';
    final accounts = (data['subAccounts'] as List? ?? const [])
        .whereType<Map>()
        .map((e) => VivoSubAccount.fromJson(e.cast<String, dynamic>()))
        .toList();
    if (openId.isEmpty || accounts.isEmpty) {
      throw ProtocolException('vivo_union_get', '响应缺少 openId/subAccounts');
    }
    return VivoAccount(
      openId: openId,
      nickName: data['nickName']?.toString() ?? '',
      subAccounts: accounts,
    );
  }

  Future<String> openSubAccount({
    required String cookieHeader,
    required String gamePackage,
    required String subOpenId,
  }) async {
    final res = await dio.post<String>(
      '$base/h5/union/use',
      data: {
        'noLoading': 'true',
        'subOpenId': subOpenId,
        'gamePackage': gamePackage,
      },
      options: Options(
        contentType: 'application/x-www-form-urlencoded',
        headers: {'Cookie': cookieHeader, 'User-Agent': ua},
      ),
    );
    final json = _decode(res.data, 'vivo_union_use');
    if (asInt(json['code']) != 0) {
      throw ProtocolException(
        'vivo_union_use',
        (json['msg'] ?? 'code != 0').toString(),
        code: asInt(json['code']),
      );
    }
    final token = json['data']?.toString() ?? '';
    if (token.isEmpty) {
      throw ProtocolException('vivo_union_use', '响应缺少 openToken');
    }
    return token;
  }

  static Map<String, dynamic> _decode(String? text, String stage) {
    try {
      return jsonDecode(text ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: text);
    }
  }
}

class VivoAccount {
  const VivoAccount({
    required this.openId,
    required this.nickName,
    required this.subAccounts,
  });

  final String openId;
  final String nickName;
  final List<VivoSubAccount> subAccounts;

  VivoSubAccount get preferred {
    for (final a in subAccounts) {
      if (a.lastLogin) return a;
    }
    return subAccounts.first;
  }
}

class VivoSubAccount {
  const VivoSubAccount({
    required this.subOpenId,
    required this.nickName,
    required this.openToken,
    required this.lastLogin,
  });

  final String subOpenId;
  final String nickName;
  final String openToken;
  final bool lastLogin;

  static VivoSubAccount fromJson(Map<String, dynamic> json) => VivoSubAccount(
    subOpenId: json['subOpenId']?.toString() ?? '',
    nickName: json['nickName']?.toString() ?? '默认帐号',
    openToken: json['openToken']?.toString() ?? '',
    lastLogin:
        json['lastLogin'] == true ||
        json['lastLogin'] == 1 ||
        json['lastLogin'] == 'true',
  );
}
