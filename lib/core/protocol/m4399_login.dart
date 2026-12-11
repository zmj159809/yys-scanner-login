import 'dart:convert';

import 'package:dio/dio.dart';

import 'http.dart';

/// 4399 OAuth 协议。对齐上游 `m4399Login/*`。
class M4399Login {
  M4399Login(this.dio);

  final Dio dio;

  static const oauthApi = 'https://m.4399api.com/openapiv2/oauth.html';
  static const refreshApi =
      'https://m.4399api.com/openapiv2/oauth-getinfobyrefresh.html';
  static const callbackHost = 'm.4399api.com';
  static const callbackPath = '/openapi/oauth-callback.html';
  static const ua =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36';

  Future<String> getLoginUrl({
    required String gameKey,
    required String bid,
    required String canal,
    required String sdkVersion,
    required String udid,
  }) async {
    final device = M4399Device(
      gameKey: gameKey,
      bid: bid,
      canal: canal,
      sdkVersion: sdkVersion,
      udid: udid,
    );
    final json = await _postForm(device, {'top_bar': '1'});
    final code = json['code']?.toString() ?? '';
    final result = (json['result'] as Map?)?.cast<String, dynamic>();
    final url =
        result?['login_url']?.toString() ??
        result?['login_url_backup']?.toString() ??
        '';
    if (code != '607' || url.isEmpty) {
      throw ProtocolException('m4399_oauth', '未返回登录页（code=$code）');
    }
    return url;
  }

  M4399Callback? parseCallback(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.host.toLowerCase() != callbackHost ||
        uri.path.replaceAll(RegExp(r'/+$'), '') != callbackPath) {
      return null;
    }
    return M4399Callback(
      url: url,
      refreshToken: uri.queryParameters['refresh_token'] ?? '',
      expiredAt: int.tryParse(uri.queryParameters['expired_at'] ?? ''),
      expiresIn: int.tryParse(uri.queryParameters['expires_in'] ?? ''),
    );
  }

  M4399Credential? credentialFromBody(String body) {
    try {
      final json = jsonDecode(body.trim()) as Map<String, dynamic>;
      final code = json['code']?.toString() ?? '';
      final result = (json['result'] as Map?)?.cast<String, dynamic>();
      if ((code == '100' || code == '200') && result != null) {
        return _credential(json, result);
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  Future<M4399Credential?> refreshByToken({
    required M4399Device device,
    required String uid,
    required String refreshToken,
  }) async {
    if (uid.isEmpty || refreshToken.isEmpty) return null;
    final json = await _postForm(
      device,
      {'refresh_token': refreshToken, 'source': '4399', 'cloud_ext': ''},
      uid: uid,
      url: refreshApi,
    );
    final result = (json['result'] as Map?)?.cast<String, dynamic>();
    final code = json['code']?.toString() ?? '';
    if ((code == '100' || code == '200') && result != null) {
      return _credential(json, result);
    }
    return null;
  }

  Future<M4399Credential?> refreshByState({
    required M4399Device device,
    required String state,
  }) async {
    if (state.isEmpty) return null;
    final json = await _postForm(device, {
      'state': state,
      'source': '4399',
      'refresh': '1',
    });
    final result = (json['result'] as Map?)?.cast<String, dynamic>();
    final code = json['code']?.toString() ?? '';
    if ((code == '100' || code == '200') && result != null) {
      return _credential(json, result);
    }
    return null;
  }

  M4399Credential _credential(
    Map<String, dynamic> json,
    Map<String, dynamic> result,
  ) {
    final uid = result['uid']?.toString() ?? '';
    final state = result['state']?.toString() ?? '';
    final accessToken = result['access_token']?.toString() ?? '';
    if (uid.isEmpty || state.isEmpty || accessToken.isEmpty) {
      throw ProtocolException('m4399_oauth', '登录结果缺少 uid/state/access_token');
    }
    return M4399Credential(
      uid: uid,
      state: state,
      accessToken: accessToken,
      nick: result['nick']?.toString() ?? result['username']?.toString() ?? '',
      raw: json,
    );
  }

  Future<Map<String, dynamic>> _postForm(
    M4399Device device,
    Map<String, String> extra, {
    String uid = '',
    String url = oauthApi,
  }) async {
    final body = _encodeForm(device, extra, uid: uid);
    final res = await dio.post<String>(
      url,
      data: body,
      options: Options(
        contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
        headers: {'User-Agent': ua},
      ),
    );
    try {
      return jsonDecode(res.data ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException('m4399_oauth', '响应非 JSON', raw: res.data);
    }
  }

  String _encodeForm(
    M4399Device device,
    Map<String, String> extra, {
    String uid = '',
  }) {
    final parts = <String>[
      'device=${Uri.encodeQueryComponent(jsonEncode(device.toJson(uid: uid)))}',
      for (final e in extra.entries)
        '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
    ];
    return parts.join('&');
  }
}

class M4399Device {
  const M4399Device({
    required this.gameKey,
    required this.bid,
    required this.canal,
    required this.sdkVersion,
    required this.udid,
  });

  final String gameKey;
  final String bid;
  final String canal;
  final String sdkVersion;
  final String udid;

  Map<String, Object?> toJson({String uid = ''}) => {
    'DEVICE_IDENTIFIER': 'yys-$udid',
    'PLATFORM_TYPE': 'android',
    'SDK_VERSION': sdkVersion,
    'GAME_KEY': gameKey,
    'GAME_VERSION': '1.0.286',
    'GAME_VERSION_CODE': 286,
    'BID': bid,
    'RUNTIME': 'android',
    'CANAL_IDENTIFIER': canal,
    'UDID': udid,
    'DEBUG': 'false',
    'VIP_INFO': '',
    'TEAM': 0,
    'UID': uid,
    'SCREEN_RESOLUTION': '1080*1920',
    'DEVICE_MODEL': 'M2102K1AC',
    'SYSTEM_VERSION': '12',
    'NETWORK_TYPE': 'wifi',
  };
}

class M4399Callback {
  const M4399Callback({
    required this.url,
    required this.refreshToken,
    this.expiredAt,
    this.expiresIn,
  });

  final String url;
  final String refreshToken;
  final int? expiredAt;
  final int? expiresIn;
}

class M4399Credential {
  const M4399Credential({
    required this.uid,
    required this.state,
    required this.accessToken,
    required this.nick,
    required this.raw,
  });

  final String uid;
  final String state;
  final String accessToken;
  final String nick;
  final Map<String, dynamic> raw;
}
