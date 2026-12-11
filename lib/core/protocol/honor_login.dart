import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../config/channel_config.dart';
import '../util/json_value.dart';
import 'http.dart';
import 'qr_login.dart';
import 'ysdk_qq.dart';

/// 荣耀账号扫码 + 游戏中心登录。对齐上游 `honorLogin/*`。
class HonorLogin {
  HonorLogin(this.dio, {required this.deviceId});

  final Dio dio;
  final String deviceId;

  /// 荣耀二维码状态绑定在 `getqrInfo` 建立的 HTTP 会话上：`async` 会校验
  /// Cookie 中的 qRCode/JSESSIONID。Dio 默认不保存 Cookie，不手动带回时
  /// 轮询会立即返回 103000201（Parameter qrCode is invalid），表现为
  /// “二维码光速过期”。
  final Map<String, Map<String, String>> _cookiesByHost = {};

  static const accountVersion = '9.0.2.351';
  static const interfaceVersion = '60101';
  static const accountAppId = 'com.hihonor.id';
  static const gameCenterApi =
      'https://gamecenter-api-drcn.hispace.hihonorcloud.com';
  static const apkVer = 20014303;
  static const coreVersion = 80014303;

  static const _sites = <String, List<String>>{
    '1': [
      'hnid-drcn.cloud.hihonor.com',
      'hnid-drcn.platform.hihonorcloud.com',
      'login.platform.hihonorcloud.com',
    ],
    '5': [
      'hnid-dra.cloud.hihonor.com',
      'hnid-dra.platform.hihonorcloud.com',
      'hnoauth-login-dra.cloud.hihonor.com',
    ],
    '7': [
      'hnid-dre.cloud.hihonor.com',
      'hnid-dre.platform.hihonorcloud.com',
      'hnoauth-login-dre.cloud.hihonor.com',
    ],
    '8': [
      'hnid-drru.cloud.hihonor.com',
      'hnid-drru.platform.hihonorcloud.com',
      'hnoauth-login-drru.cloud.hihonor.com',
    ],
  };

  Future<HonorQr> createQr() async {
    // 每次刷新二维码都开启全新会话，避免沿用上一次的 qRCode/JSESSIONID。
    _cookiesByHost.clear();
    final json = await _accountPost(
      site: '1',
      hostIndex: 0,
      path: '/DimensionalCode/getqrInfo',
      data: {
        'version': interfaceVersion,
        'appID': accountAppId,
        'loginChannel': '7000700',
        'reqClientType': '701',
        'confirmFlag': '1',
        'lang': 'zh_CN',
      },
    );
    final content = json['content']?.toString() ?? '';
    final uri = Uri.tryParse(content);
    final qrCode = uri?.queryParameters['qRCode'] ?? '';
    final siteId = uri?.queryParameters['qrSiteID'] ?? '1';
    final qrToken = json['qrToken']?.toString() ?? '';
    if (content.isEmpty || qrCode.isEmpty || qrToken.isEmpty) {
      throw ProtocolException('honor_qr_info', '响应缺少 content/qrCode/qrToken');
    }
    return HonorQr(
      content: content,
      qrCode: qrCode,
      qrToken: qrToken,
      siteId: siteId,
      deviceId: deviceId,
    );
  }

  Future<HonorPoll> poll(HonorQr qr) async {
    final json = await _accountPost(
      site: qr.siteId,
      hostIndex: 0,
      path: '/DimensionalCode/async',
      data: {'qrToken': qr.qrToken},
    );
    final code = json['resultCode']?.toString() ?? '0';
    debugPrint('[honor] poll resultCode=$code error=${json['errorDesc']}');
    if (code == '103000201') return const HonorPoll(HonorPollStatus.expired);
    if (code == '103000202') return const HonorPoll(HonorPollStatus.scanned);
    if (code == '0' &&
        (json['userID']?.toString().isNotEmpty ?? false) &&
        (json['code']?.toString().isNotEmpty ?? false)) {
      return HonorPoll(
        HonorPollStatus.confirmed,
        userID: json['userID']?.toString() ?? '',
        userAccount: json['userAccount']?.toString() ?? '',
        authCode: json['code']?.toString() ?? '',
        siteId: (json['siteID']?.toString().isNotEmpty ?? false)
            ? json['siteID']!.toString()
            : qr.siteId,
        accountType: (json['accountType']?.toString().isNotEmpty ?? false)
            ? json['accountType']!.toString()
            : '0',
        riskToken: json['riskToken']?.toString() ?? '',
      );
    }
    if (code == '0' || code == '103000200') {
      return const HonorPoll(HonorPollStatus.waiting);
    }
    return HonorPoll(HonorPollStatus.failed, message: '荣耀扫码失败（code=$code）');
  }

  Future<HonorAccount> exchange(HonorQr qr, HonorPoll scan) async {
    final builder = XmlBuilder();
    builder.element(
      'LoginByQrCodeReq',
      nest: () {
        void item(String name, String value) =>
            builder.element(name, nest: value);
        item('version', interfaceVersion);
        item('accountType', scan.accountType);
        item('userAccount', scan.userAccount);
        item('userID', scan.userID);
        item('qrCode', qr.qrCode);
        item('qrSiteID', qr.siteId);
        item('code', scan.authCode);
        item('appID', accountAppId);
        item('reqClientType', '7');
        item('loginChannel', '7000000');
        item('osVersion', '12');
        item('plmn', '');
        item('uuid', qr.deviceId);
        item('languageCode', 'zh_CN');
        item('deviceSecure', '0');
        item('mainAcctLogin', '1');
        item('clientID', '');
        item('riskToken', scan.riskToken);
        builder.element(
          'deviceInfo',
          nest: () {
            item('deviceID', qr.deviceId);
            item('deviceType', '6');
            item('terminalType', 'Android');
          },
        );
        item('loginType', '1');
      },
    );
    final body = await _accountPostRaw(
      site: scan.siteId,
      hostIndex: 1,
      path: '/AccountServer/IDM/loginByQrCode',
      body: builder.buildDocument().toXmlString(),
      contentType: 'text/html; charset=UTF-8',
    );
    XmlDocument doc;
    try {
      doc = XmlDocument.parse(body);
    } on XmlParserException {
      throw ProtocolException('honor_login_by_qr', '响应不是有效 XML', raw: body);
    }
    final resultCode = doc.rootElement.getAttribute('resultCode') ?? '0';
    if (resultCode != '0') {
      throw ProtocolException(
        'honor_login_by_qr',
        'resultCode=$resultCode',
        raw: body,
      );
    }
    String find(String name) {
      final values = doc.findAllElements(name);
      return values.isEmpty ? '' : values.first.innerText;
    }

    final serviceToken = find('serviceToken');
    if (serviceToken.isEmpty) {
      throw ProtocolException('honor_login_by_qr', '响应缺少 serviceToken');
    }
    return HonorAccount(
      serviceToken: serviceToken,
      siteId: scan.siteId,
      deviceId: qr.deviceId,
      userId: find('userID'),
      nickName: find('nickName'),
    );
  }

  /// 首次/重新授权前的 SDK 配置请求（官方 SDK 初始化顺序）。
  /// 失败不阻断登录，只用于让服务端登记本次设备与应用会话。
  Future<void> gameConfig(ChannelEntry entry) async {
    final package =
        entry.params['package_name']?.toString() ?? entry.packageName;
    final body = <String, Object?>{
      'amsPackageName': 'com.hihonor.gameassistant.gameservice',
      'appVersionCode': asInt(entry.params['app_version_code']) ?? 0,
      'tInfo': _terminalInfo(package: package, openId: '', accessToken: ''),
    };
    try {
      final res = await dio.post<String>(
        '$gameCenterApi/game/union/sdk/v1/aggregate/config',
        data: jsonEncode(body),
        options: Options(
          contentType: 'application/json',
          headers: {
            'apkVer': '$apkVer',
            'core-version': '$coreVersion',
            'Area-Id': '1',
            'sdk-version': '$coreVersion',
            'x-uuid': deviceId,
          },
        ),
      );
      final json = _decode(res.data, 'honor_game_config');
      _checkErrorCode(json, 'honor_game_config');
    } catch (e) {
      debugPrint('[honor] gameConfig ignored: $e');
    }
  }

  Future<String> authorizationCode(
    HonorAccount account,
    ChannelEntry entry,
  ) async {
    final package =
        entry.params['package_name']?.toString() ?? entry.packageName;
    final clientId = entry.params['app_id']?.toString() ?? '';
    if (clientId.isEmpty) {
      throw ProtocolException('honor_silent_token', '配置缺少 app_id');
    }
    if (account.serviceToken.length < 20) {
      throw ProtocolException('honor_silent_token', 'serviceToken 长度异常，请重新登录');
    }
    // 官方 SDK 顺序：gameConfig → service_token → aggregate/login。
    await gameConfig(entry);
    final siteId = account.siteId.isEmpty ? '1' : account.siteId;
    final transformed = package == accountAppId
        ? account.serviceToken
        : account.serviceToken.substring(0, 20) +
              sha256
                  .convert(utf8.encode('${account.serviceToken}:$package'))
                  .toString();
    final json = await _accountPost(
      site: siteId,
      hostIndex: 2,
      path: '/oauth2/v3/silent_token',
      data: {
        'grant_type': 'service_token',
        'service_token': transformed,
        'scope': 'openid',
        'device_type': '6',
        'package_name': package,
        'siteId': siteId,
        'device_id': account.deviceId,
        'need_code': 'true',
        'app_version': entry.params['app_version']?.toString() ?? '',
        'client_id': clientId,
      },
      query: {'client_id': clientId},
      gameHeaders: {'PKG': package, 'APPID': clientId, 'UID': account.userId},
    );
    final code = json['code']?.toString() ?? '';
    if (code.isEmpty) {
      final detail = _silentErrorDetail(json);
      debugPrint('[honor] silent_token failed: ${jsonEncode(json)}');
      throw ProtocolException(
        'honor_silent_token',
        detail.isEmpty ? '未返回授权 code' : '未返回授权 code（$detail）',
        raw: jsonEncode(json),
      );
    }
    return code;
  }

  static String _silentErrorDetail(Map<String, dynamic> json) {
    final parts = <String>[];
    for (final key in const [
      'error',
      'error_description',
      'errorCode',
      'errorDesc',
      'message',
    ]) {
      final value = json[key];
      if (value == null) continue;
      final text = value.toString();
      if (text.isEmpty) continue;
      parts.add('$key=$text');
    }
    return parts.join('; ');
  }

  Future<HonorUnionToken> gameCenterLogin({
    required String oauthCode,
    required ChannelEntry entry,
  }) => _gameCenter(entry: entry, oauthCode: oauthCode, token: null);

  Future<HonorUnionToken> configLogin({
    required ChannelEntry entry,
    required HonorUnionToken token,
  }) => _gameCenter(entry: entry, oauthCode: null, token: token);

  /// 构造荣耀 OAuth 授权页地址（PKCE）。静默换票失败时用网页授权兜底。
  HonorOAuthRequest createOAuthRequest(ChannelEntry entry) {
    final clientId = entry.params['app_id']?.toString() ?? '';
    if (clientId.isEmpty) {
      throw ProtocolException('honor_oauth', '配置缺少 app_id');
    }
    final verifier = _randomToken(32);
    final challenge = base64Url
        .encode(sha256.convert(utf8.encode(verifier)).bytes)
        .replaceAll('=', '');
    final state = _randomUuid();
    final url = Uri.https(
      'login.platform.hihonorcloud.com',
      '/oauth2/v3/authorize',
      {
        'access_type': 'offline',
        'response_type': 'code',
        'client_id': clientId,
        'redirect_uri': 'honorid://redirect_url',
        'scope':
            'openid https://www.hihonor.com/auth/account/base.profile '
            'https://www.hihonor.com/auth/account/country',
        'code_challenge': challenge,
        'code_challenge_method': 'S256',
        'nonce': _randomUuid(),
        'display': 'touch',
        'state': state,
      },
    ).toString();
    return HonorOAuthRequest(url: url, state: state);
  }

  Future<HonorUnionToken> _gameCenter({
    required ChannelEntry entry,
    required String? oauthCode,
    required HonorUnionToken? token,
  }) async {
    final package =
        entry.params['package_name']?.toString() ?? entry.packageName;
    final appId = entry.params['app_id']?.toString() ?? '';
    final path = oauthCode == null
        ? 'aggregate/configLogin'
        : 'aggregate/login';
    final appVersionCode = asInt(entry.params['app_version_code']) ?? 0;
    final body = <String, Object?>{
      'amsPackageName': 'com.hihonor.gameassistant.gameservice',
      if (oauthCode == null) 'appVersionCode': appVersionCode,
      'realNameAuthMode': 0,
      'scene': 0,
      'trackingStr': '',
      'tInfo': _terminalInfo(
        package: package,
        openId: token?.openId ?? '',
        accessToken: token?.token ?? '',
      ),
    };
    if (oauthCode != null) {
      body['appId'] = appId;
      body['oauthCode'] = oauthCode;
    }
    final res = await dio.post<String>(
      '$gameCenterApi/game/union/sdk/v1/$path',
      data: jsonEncode(body),
      options: Options(
        contentType: 'application/json',
        headers: {
          'apkVer': '$apkVer',
          'core-version': '$coreVersion',
          'Area-Id': '1',
          'sdk-version': '$coreVersion',
          'x-uuid': deviceId,
        },
      ),
    );
    final json = _decode(res.data, 'honor_game_center');
    _checkErrorCode(json, 'honor_game_center');
    final wrapper = (json['loginData'] ?? json['data']) as Map?;
    final wrapperMap = wrapper?.cast<String, dynamic>() ?? json;
    _checkErrorCode(wrapperMap, 'honor_game_center.loginData');
    final data = (wrapperMap['data'] ?? wrapperMap).cast<String, dynamic>();
    final union = (data['unionToken'] as Map?)?.cast<String, dynamic>();
    final openId = union?['openId']?.toString() ?? '';
    final accessToken = union?['token']?.toString() ?? '';
    if (openId.isEmpty || accessToken.isEmpty) {
      throw ProtocolException('honor_game_center', '响应缺少 unionToken');
    }
    final expire = asInt(union?['expireTimeout']);
    return HonorUnionToken(
      openId: openId,
      token: accessToken,
      displayName: data['displayName']?.toString() ?? '',
      expireSeconds: expire != null && expire > 0 ? expire : null,
    );
  }

  static void _checkErrorCode(Map<String, dynamic> json, String stage) {
    final code = asInt(json['errorCode']);
    if (code != null && code != 0) {
      throw ProtocolException(stage, 'errorCode=$code', code: code);
    }
  }

  Map<String, Object?> _terminalInfo({
    required String package,
    required String openId,
    required String accessToken,
  }) => {
    'openId': openId,
    'accessToken': accessToken,
    'randomId': deviceId,
    'chId': 'HONOR_01',
    'pName': package,
    'apkVer': apkVer,
    'apkVerName': '2.0.14.301',
    'hman': 'HONOR',
    'htype': 'M2102K1AC',
    'osVer': '12',
    'language': 'zh_CN',
  };

  Future<Map<String, dynamic>> _accountPost({
    required String site,
    required int hostIndex,
    required String path,
    required Map<String, String> data,
    Map<String, String>? query,
    Map<String, String>? gameHeaders,
  }) async {
    final text = await _accountPostRaw(
      site: site,
      hostIndex: hostIndex,
      path: path,
      body: Uri(queryParameters: data).query,
      query: query,
      gameHeaders: gameHeaders,
    );
    return _decode(text, 'honor_account');
  }

  Future<String> _accountPostRaw({
    required String site,
    required int hostIndex,
    required String path,
    required String body,
    String contentType = 'application/x-www-form-urlencoded; charset=UTF-8',
    Map<String, String>? query,
    Map<String, String>? gameHeaders,
  }) async {
    final hosts = _sites[site] ?? _sites['1']!;
    final host = hosts[min(hostIndex, hosts.length - 1)];
    final cookie = _cookieHeader(host);
    final ctr = '${DateTime.now().millisecondsSinceEpoch}${_randomDigits(19)}';
    final headers = <String, String>{
      'Content-Type': contentType,
      'x-apk-version': accountVersion,
      'PKG': accountAppId,
      'UUID': deviceId,
      ...?gameHeaders,
    };
    if (gameHeaders == null) {
      headers['Authorization'] = '${DateTime.now().millisecondsSinceEpoch}';
    }
    if (cookie != null) headers['Cookie'] = cookie;
    final res = await dio.post<String>(
      'https://$host$path',
      queryParameters: {
        'Version': interfaceVersion,
        'cVersion': 'HiHonorID_$accountVersion',
        'blackScreen': '0',
        'appBrand': 'HONOR',
        'ctrID': ctr,
        ...?query,
      },
      data: body,
      options: Options(headers: headers),
    );
    _captureCookies(host, res);
    if ((res.statusCode ?? 500) >= 400) {
      throw ProtocolException(
        'honor_account',
        'HTTP ${res.statusCode}',
        raw: res.data,
      );
    }
    return res.data ?? '';
  }

  String? _cookieHeader(String host) {
    final jar = _cookiesByHost[host];
    if (jar == null || jar.isEmpty) return null;
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  void _captureCookies(String host, Response<dynamic> res) {
    final raw = res.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final jar = _cookiesByHost.putIfAbsent(host, () => <String, String>{});
    for (final item in raw) {
      final pair = item.split(';').first;
      final index = pair.indexOf('=');
      if (index <= 0) continue;
      final name = pair.substring(0, index).trim();
      if (name.isEmpty) continue;
      jar[name] = pair.substring(index + 1).trim();
    }
    debugPrint('[honor] cookies host=$host names=${jar.keys.toList()}');
  }

  static Map<String, dynamic> _decode(String? text, String stage) {
    try {
      return jsonDecode(text ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: text);
    }
  }

  static String _randomToken(int byteCount) {
    final rng = Random.secure();
    return base64Url
        .encode(List<int>.generate(byteCount, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  static String _randomUuid() {
    final rng = Random.secure();
    const hex = '0123456789abcdef';
    final raw = List.generate(32, (_) => hex[rng.nextInt(16)]).join();
    return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-'
        '${raw.substring(12, 16)}-${raw.substring(16, 20)}-${raw.substring(20)}';
  }

  static String _randomDigits(int n) {
    final rng = Random.secure();
    return List.generate(n, (_) => rng.nextInt(10)).join();
  }
}

class HonorQr {
  const HonorQr({
    required this.content,
    required this.qrCode,
    required this.qrToken,
    required this.siteId,
    required this.deviceId,
  });

  final String content;
  final String qrCode;
  final String qrToken;
  final String siteId;
  final String deviceId;
}

enum HonorPollStatus { waiting, scanned, confirmed, expired, failed }

class HonorPoll {
  const HonorPoll(
    this.status, {
    this.userID = '',
    this.userAccount = '',
    this.authCode = '',
    this.siteId = '',
    this.accountType = '0',
    this.riskToken = '',
    this.message,
  });

  final HonorPollStatus status;
  final String userID;
  final String userAccount;
  final String authCode;
  final String siteId;
  final String accountType;
  final String riskToken;
  final String? message;
}

class HonorAccount {
  const HonorAccount({
    required this.serviceToken,
    required this.siteId,
    required this.deviceId,
    required this.userId,
    required this.nickName,
  });

  final String serviceToken;
  final String siteId;
  final String deviceId;
  final String userId;
  final String nickName;
}

class HonorUnionToken {
  const HonorUnionToken({
    required this.openId,
    required this.token,
    required this.displayName,
    this.expireSeconds,
  });

  final String openId;
  final String token;
  final String displayName;
  final int? expireSeconds;
}

class HonorOAuthRequest {
  const HonorOAuthRequest({required this.url, required this.state});

  final String url;
  final String state;
}

class HonorQrFlow implements QrLoginFlow {
  HonorQrFlow({required this.login, required this.entry, this.authorize});

  final HonorLogin login;
  final ChannelEntry entry;

  /// 静默换票失败时打开荣耀 OAuth 网页授权的回调；返回 null 表示用户取消。
  final Future<String?> Function(String url, String expectedState)? authorize;
  HonorQr? _qr;

  @override
  String get title => '荣耀账号扫码登录';

  @override
  String get instruction => '请用荣耀账号 App 扫码并在手机上确认。首次使用可能需要在荣耀网页完成一次游戏授权。';

  @override
  Future<QrLoginChallenge> start() async {
    final qr = await login.createQr();
    _qr = qr;
    return QrLoginChallenge(content: qr.content, state: {'site': qr.siteId});
  }

  @override
  Duration get pollInterval => const Duration(milliseconds: 1500);

  @override
  Future<QrPollResult> poll(
    QrLoginChallenge challenge, {
    void Function(String message)? onStage,
  }) async {
    final qr = _qr;
    if (qr == null) {
      return const QrPollResult(QrPollStatus.failed, message: '二维码状态丢失，请刷新');
    }
    final scan = await login.poll(qr);
    switch (scan.status) {
      case HonorPollStatus.waiting:
        return const QrPollResult(QrPollStatus.waiting, message: '等待扫码…');
      case HonorPollStatus.scanned:
        return const QrPollResult(
          QrPollStatus.scanned,
          message: '已扫码，请在手机上确认…',
        );
      case HonorPollStatus.expired:
        return const QrPollResult(QrPollStatus.expired, message: '二维码已过期');
      case HonorPollStatus.failed:
        return QrPollResult(
          QrPollStatus.failed,
          message: scan.message ?? '荣耀扫码失败',
        );
      case HonorPollStatus.confirmed:
        onStage?.call('已确认，正在换取登录凭据…');
        final account = await login.exchange(qr, scan);
        HonorUnionToken token;
        try {
          final code = await login.authorizationCode(account, entry);
          token = await login.gameCenterLogin(oauthCode: code, entry: entry);
        } on ProtocolException catch (e) {
          if (!e.stage.startsWith('honor_silent_token') || authorize == null) {
            rethrow;
          }
          onStage?.call('需要在荣耀网页完成一次游戏授权…');
          final request = login.createOAuthRequest(entry);
          final oauthCode = await authorize!(request.url, request.state);
          if (oauthCode == null || oauthCode.isEmpty) {
            return const QrPollResult(
              QrPollStatus.failed,
              message: '已取消荣耀游戏授权',
            );
          }
          onStage?.call('授权完成，正在换取登录凭据…');
          token = await login.gameCenterLogin(
            oauthCode: oauthCode,
            entry: entry,
          );
        }
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final ttl = token.expireSeconds ?? 365 * 86400;
        return QrPollResult(
          QrPollStatus.success,
          nickname: token.displayName.isNotEmpty
              ? token.displayName
              : (account.nickName.isNotEmpty ? account.nickName : null),
          session: MyappSession(
            atk: token.token,
            openid: token.openId,
            atkExpire: ttl > 0 ? ttl : 365 * 86400,
            issuedAt: now,
            extra: {
              'serviceToken': account.serviceToken,
              'siteId': account.siteId,
              'accountUserId': account.userId,
              'deviceId': account.deviceId,
              'displayName': token.displayName,
            },
          ),
        );
    }
  }
}
