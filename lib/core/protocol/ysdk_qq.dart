import 'dart:convert';

import 'package:dio/dio.dart';

import '../crypto/sign.dart';
import '../util/json_value.dart';
import 'http.dart';

/// 应用宝（YSDK）QQ 登录。对齐上游 `qqLogin/qqChannel_windows.py`。
///
/// 两条流程：
/// * **code flow**：WebView 拦到 `auth://tauth.qq.com/?code=...`
///   → `POST ysdk.qq.com/cmd/QQCodeLogin` 换取 **60 天** token；
/// * **implicit flow**：拦到 `imgcache.qq.com/.../proxy.htm#access_token=...`
///   → `GET ysdk.qq.com/auth/qq_verify_login` 校验，TTL 通常 7200s。
class YsdkQq {
  YsdkQq(this.dio);

  final Dio dio;

  /// 上游硬编码的 sig 盐值（QQ / 微信共用）。
  static const sigMagic = r'5C2F##3[6$^(68#%#D3E96;]35q#FB46';

  /// `/cmd/QQCodeLogin` 的 HMAC key。
  static const codeLoginKey = 'yyb@cloud_game:CQ8FA#';

  static String ysdkSig(String tsMs) => md5Hex('$tsMs$sigMagic');

  /// QQ OAuth 授权页。`redirect_uri=auth://tauth.qq.com/` 是拦截点。
  ///
  /// **安全决策：默认且只提供扫码授权，不提供账号密码登录。**
  ///
  /// `style=qr` 会让 QQ 跳到 `xui.ptlogin2.qq.com/cgi-bin/xlogin?...&force_qr=1`
  /// 展示登录二维码；用户用手机 QQ「扫一扫 → 相册」识别截图即可授权，
  /// **全程不必把 QQ 密码输入本 App 的 WebView**。
  ///
  /// 反之 `display=mobile` 会渲染账密表单。虽然页面本身是腾讯域名，
  /// 但宿主 App 具备注入 JS / 读取 DOM 的能力，用户无法自证清白，
  /// 属于不必要的凭据泄露面，故本项目**主动放弃**该形态。
  ///
  /// [allowPasswordForm] 仅为协议研究保留，UI 不暴露；默认 false。
  static String oauthUrl(String qqAppId, {bool allowPasswordForm = false}) {
    const base = 'https://openmobile.qq.com/oauth2.0/m_authorize';
    final common = '?client_id=$qqAppId&scope=all'
        '&redirect_uri=auth://tauth.qq.com/&response_type=code';
    final tail = allowPasswordForm ? '&display=mobile' : '&style=qr';
    return '$base$common$tail';
  }

  /// 解析 WebView 回调 URL；不是回调则返回 null。
  static QqCallback? parseCallback(String url) {
    var uri = Uri.tryParse(url);
    if (uri == null) return null;

    // QQ 有时返回 `http://auth://tauth.qq.com/`，Chromium 会规范化成
    // `http://auth//tauth.qq.com/`（host=auth，path=//tauth.qq.com/）。
    // 必须在 DNS 解析前拦下并还原，否则 WebView 会去解析不存在的主机 "auth"。
    // 对齐上游 browser_runtime.py:318-329。
    if (uri.scheme == 'http' &&
        uri.host.toLowerCase() == 'auth' &&
        (uri.path == '//tauth.qq.com' || uri.path == '//tauth.qq.com/')) {
      uri = Uri(
        scheme: 'auth',
        host: 'tauth.qq.com',
        path: '/',
        query: uri.query.isEmpty ? null : uri.query,
        fragment: uri.fragment.isEmpty ? null : uri.fragment,
      );
    }

    // code flow
    if (uri.scheme == 'auth' &&
        uri.host == 'tauth.qq.com' &&
        (uri.path.isEmpty || uri.path == '/')) {
      final code = uri.queryParameters['code'];
      if (code != null && code.isNotEmpty) {
        return QqCallback.code(
          code: code,
          pf: uri.queryParameters['pf'],
          pfkey: uri.queryParameters['pfkey'],
        );
      }
    }

    // implicit flow：参数在 fragment 里，不是 query。
    if (uri.scheme == 'https' &&
        uri.host == 'imgcache.qq.com' &&
        uri.path == '/open/connect/widget/mobile/login/proxy.htm') {
      final frag = Uri.splitQueryString(uri.fragment);
      final atk = frag['access_token'];
      final openid = frag['openid'];
      if (atk != null && atk.isNotEmpty && openid != null && openid.isNotEmpty) {
        return QqCallback.implicit(
          accessToken: atk,
          openid: openid,
          payToken: frag['pay_token'],
          expiresIn: int.tryParse(frag['expires_in'] ?? ''),
        );
      }
    }
    return null;
  }

  /// code flow：用 loginCode 换 accessToken（默认 60 天）。
  Future<MyappSession> exchangeCode({
    required String qqAppId,
    required String code,
    String? pf,
    String? pfkey,
  }) async {
    final ts = (DateTime.now().millisecondsSinceEpoch ~/ 1000).toString();
    final body = pyJsonEncode({'appID': qqAppId, 'loginCode': code});
    final signStr = 'POST\n/cmd/QQCodeLogin\njson\nysdk\n$ts\n$body';
    final res = await dio.post<String>(
      'https://ysdk.qq.com/cmd/QQCodeLogin?',
      data: body,
      options: Options(headers: {
        'Content-Type': 'json',
        'Auth-Secret-ID': 'ysdk',
        'Auth-Secret-Digest': hmacSha256Base64(key: codeLoginKey, message: signStr),
        'Auth-Request-Time': ts,
      }),
    );
    final json = _decode(res.data, 'QQCodeLogin');
    if (asInt(json['code']) != 0) {
      throw ProtocolException('QQCodeLogin', 'code != 0',
          code: asInt(json['code']), raw: res.data);
    }
    final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? {};
    if (asInt(data['ret']) != 0) {
      throw ProtocolException('QQCodeLogin', 'data.ret != 0',
          code: asInt(data['ret']), raw: res.data);
    }
    final atk = data['accessToken']?.toString();
    final openid = data['openID']?.toString();
    if (atk == null || openid == null) {
      throw ProtocolException('QQCodeLogin', '缺少 accessToken/openID', raw: res.data);
    }
    return MyappSession(
      atk: atk,
      openid: openid,
      payToken: data['payToken']?.toString(),
      atkExpire: asInt(data['expiresIn']) ?? 5184000,
      rtk: data['refreshToken']?.toString(),
      pf: pf ?? '',
      pfKey: pfkey ?? '',
      issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
  }

  /// implicit flow：YSDK 校验 QQ token，补齐 atk/pf/pfKey/rtk。
  Future<MyappSession> verifyLogin({
    required String qqAppId,
    required String accessToken,
    required String openid,
    String? payToken,
    int? expiresIn,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final params = <String, String>{
      'channel': '00000000',
      'offerid': qqAppId,
      'atk': accessToken,
      'ptk': payToken ?? '',
      'openid': openid,
      'loginType': '0',
      'loginplatform': '0',
      'platform': 'desktop_m_qq',
      'isCheckATK': '1',
      'isCheckPTK': '1',
      'version': '2.2.2',
      'sig': ysdkSig(ts),
      'timestamp': ts,
      'appid': qqAppId,
      'client_hope_switch': '1',
      'anti_hope_switch': '1',
      'visitor_switch': '-1',
      'regChannel': '',
    };
    final res = await dio.get<String>('https://ysdk.qq.com/auth/qq_verify_login',
        queryParameters: params);
    final json = _decode(res.data, 'qq_verify_login');
    if (asInt(json['ret']) != 0) {
      throw ProtocolException('qq_verify_login', 'ret != 0',
          code: asInt(json['ret']), raw: res.data);
    }
    // 上游注释：该接口不返回 atk/openid/atk_expire，需用 QQ 原始 token 补全。
    final ttl = expiresIn ?? 7200;
    if (ttl <= 0) {
      throw ProtocolException('qq_verify_login', 'expires_in 非法: $ttl');
    }
    return MyappSession(
      atk: json['atk']?.toString() ?? accessToken,
      openid: json['openid']?.toString() ?? openid,
      payToken: json['pay_token']?.toString() ?? payToken,
      atkExpire: asInt(json['atk_expire']) ?? ttl,
      rtk: json['rtk']?.toString(),
      pf: json['pf']?.toString() ?? '',
      pfKey: json['pfKey']?.toString() ?? '',
      issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
  }

  /// 取 QQ 昵称，失败不影响登录。
  Future<String?> nickname({
    required String qqAppId,
    required String atk,
    required String openid,
  }) async {
    try {
      final res = await dio.get<String>(
        'https://graph.qq.com/user/get_user_info',
        queryParameters: {
          'access_token': atk,
          'oauth_consumer_key': qqAppId,
          'openid': openid,
        },
      );
      final json = jsonDecode(res.data ?? '{}') as Map<String, dynamic>;
      final n = json['nickname'];
      return n is String && n.isNotEmpty ? n : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _decode(String? text, String stage) {
    try {
      return jsonDecode(text ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: text);
    }
  }
}

/// WebView 回调解析结果。
class QqCallback {
  const QqCallback.code({required this.code, this.pf, this.pfkey})
      : accessToken = null,
        openid = null,
        payToken = null,
        expiresIn = null,
        isCodeFlow = true;

  const QqCallback.implicit({
    required this.accessToken,
    required this.openid,
    this.payToken,
    this.expiresIn,
  })  : code = null,
        pf = null,
        pfkey = null,
        isCodeFlow = false;

  final bool isCodeFlow;
  final String? code;
  final String? pf;
  final String? pfkey;
  final String? accessToken;
  final String? openid;
  final String? payToken;
  final int? expiresIn;
}

/// 应用宝会话凭据。**属敏感数据，必须存 Keystore/Keychain，不得明文落盘或入日志。**
class MyappSession {
  const MyappSession({
    required this.atk,
    required this.openid,
    required this.atkExpire,
    required this.issuedAt,
    this.payToken,
    this.rtk,
    this.pf = '',
    this.pfKey = '',
    this.extra = const {},
  });

  final String atk;
  final String openid;
  final String? payToken;
  final String? rtk;
  final String pf;
  final String pfKey;

  /// 渠道私有凭据。不同渠道的 `atk` 语义不同，渠道恢复所需的
  /// refresh token、cookie、设备绑定 id、game ticket 等放这里。
  /// 该字段与 [atk] 同级敏感，只能写入 Keystore/Keychain。
  final Map<String, Object?> extra;

  /// TTL（秒），不是绝对到期时间。
  final int atkExpire;

  /// 取得凭据的时刻（unix 秒）。
  final int issuedAt;

  bool get isValid =>
      issuedAt + atkExpire > DateTime.now().millisecondsSinceEpoch ~/ 1000;

  Map<String, Object?> toJson() => {
        'atk': atk,
        'openid': openid,
        'pay_token': payToken,
        'rtk': rtk,
        'pf': pf,
        'pfKey': pfKey,
        'atk_expire': atkExpire,
        'issued_at': issuedAt,
        'extra': extra,
      };

  static MyappSession fromJson(Map<String, dynamic> json) => MyappSession(
        atk: json['atk'] as String,
        openid: json['openid'] as String,
        payToken: json['pay_token'] as String?,
        rtk: json['rtk'] as String?,
        pf: json['pf'] as String? ?? '',
        pfKey: json['pfKey'] as String? ?? '',
        atkExpire: asInt(json['atk_expire']) ?? 0,
        issuedAt: asInt(json['issued_at']) ?? 0,
        extra: (json['extra'] as Map?)?.cast<String, Object?>() ?? const {},
      );
}
