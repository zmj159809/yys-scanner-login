import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../config/channel_config.dart';
import '../device/device_profile.dart';
import '../util/json_value.dart';
import 'http.dart';

/// 官服 MPay 注册设备结果。
class MpayDeviceInfo {
  const MpayDeviceInfo({
    required this.deviceId,
    this.key,
    this.ursDeviceId,
  });

  final String deviceId;
  final String? key;
  final String? ursDeviceId;
}

/// 官服 MPay 换票后得到的用户会话。
class OfficialUserSession {
  const OfficialUserSession({
    required this.userId,
    required this.token,
    required this.extAccessToken,
    required this.deviceId,
    this.displayUsername,
    this.realnameStatus,
    this.needAas = false,
  });

  final String userId;
  final String token;
  final String extAccessToken;
  final String deviceId;
  final String? displayUsername;
  final int? realnameStatus;
  final bool needAas;
}

/// 网易官服 MPay 协议客户端（基于「网易大神预授权 + 明文扫码」链路）。
///
/// 协议规格见 `docs/PROTOCOL_g37.md` §6（2026-12-10 端到端实测通过）：
/// 1. `POST /mpay/games/{gameId}/devices`：首次注册设备获取 `device_id`；
/// 2. `POST /mpay/api/users/login/urs_preauth_token`：申请 32 位 `access_token`；
/// 3. URL Scheme `neteaseglauthlogin://applinks?...` 拉起正版网易大神确认授权；
/// 4. `POST /mpay/api/users/login/urs_token_login`：换取官服长期 `token`；
/// 5. `GET /mpay/api/qrcode/scan` + `POST /mpay/api/qrcode/confirm_login`：扫码登录 PC 端。
class NeteaseMpayOfficial {
  NeteaseMpayOfficial(
    this.dio, {
    this.gameConfig = OfficialGameConfig.g37,
  });

  final Dio dio;
  final OfficialGameConfig gameConfig;

  static const gameId = 'aecflsysdmaaaag3-g-g37';
  static const jfGameId = 'g37';
  static const gv = '260814';
  static const gvn = '2.8.80';
  static const cv = 'a5.18.0';
  static const sv = '35';
  static const appType = 'games';
  static const appMode = '2';
  static const pkgChannel = 'netease';
  static const appChannel = 'netease.wyzymnqsd_cps_dev';
  static const packageName = 'com.netease.onmyoji.wyzymnqsd_cps';
  static const scp = 'a';
  static const mcountAppKey = 'EEkEEXLymcNjM42yLY3Bn6AO15aGy4yq';
  static const cloudExtraBase64 = 'e30=';
  static const sc = '1';

  static const devicesUrl =
      'https://service.mkey.163.com/mpay/games/$gameId/devices';
  static const preauthUrl =
      'https://service.mkey.163.com/mpay/api/users/login/urs_preauth_token';
  static const tokenLoginUrl =
      'https://service.mkey.163.com/mpay/api/users/login/urs_token_login';
  static const scanUrl = 'https://service.mkey.163.com/mpay/api/qrcode/scan';
  static const confirmUrl =
      'https://service.mkey.163.com/mpay/api/qrcode/confirm_login';

  String get gameDevicesUrl =>
      'https://service.mkey.163.com/mpay/games/${gameConfig.gameId}/devices';

  String gameUserInfoUrl(String deviceId, String userId) =>
      'https://service.mkey.163.com/mpay/games/${gameConfig.gameId}/devices/$deviceId/users/$userId';

  static String userInfoUrl(String deviceId, String userId) =>
      'https://service.mkey.163.com/mpay/games/$gameId/devices/$deviceId/users/$userId';

  String buildUserAgent(DeviceProfile device) =>
      '${gameConfig.packageName}/${gameConfig.gv} NeteaseMobileGame/${gameConfig.cv} (${device.deviceModel};${gameConfig.sv})';

  static String userAgent(DeviceProfile device) =>
      '$packageName/$gv NeteaseMobileGame/$cv (${device.deviceModel};$sv)';

  /// 构造拉起正版网易大神确认授权的 URL Scheme。
  Uri buildDashenAuthUri(String accessToken) => dashenAuthUri(
        accessToken,
        fromGameId: gameConfig.jfGameId,
      );

  /// 构造拉起正版网易大神确认授权的 URL Scheme。
  static Uri dashenAuthUri(
    String accessToken, {
    String fromGameId = jfGameId,
  }) =>
      Uri(
        scheme: 'neteaseglauthlogin',
        host: 'applinks',
        queryParameters: {
          'action': 'authlogin',
          'code': accessToken,
          'from': fromGameId,
        },
      );

  /// 从官服 `token`（格式 `1-<base64(json)>`）中兜底提取 `s` 字段作为 `EXT_ACCESS_TOKEN`。
  static String? extractExtTokenFromMpayToken(String token) {
    final dash = token.indexOf('-');
    if (dash <= 0 || dash == token.length - 1) return null;
    final b64 = token.substring(dash + 1).trim();
    try {
      final normalized = base64.normalize(b64);
      final decoded = utf8.decode(base64.decode(normalized));
      final json = jsonDecode(decoded);
      if (json is Map<String, dynamic>) {
        final s = json['s']?.toString();
        if (s != null && s.isNotEmpty) return s;
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  /// 由固定 `udid` 确定性派生 40 位小写 hex `urs_udid`。
  static String deriveUrsUdid(String udid) =>
      sha1.convert(utf8.encode('yys_urs_$udid')).toString();

  static String _txId(String udid, [int? nowMs]) {
    final ts = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final rand = Random.secure().nextInt(900000000) + 100000000;
    return '${udid}_${ts}_$rand';
  }

  Map<String, String> buildCommonParams(
    DeviceProfile device, {
    String? transId,
    String? mcountTxId,
  }) {
    final tid = transId ?? _txId(device.udid);
    final mtid = mcountTxId ?? _txId(device.udid);
    return {
      'game_id': gameConfig.gameId,
      'gv': gameConfig.gv,
      'gvn': gameConfig.gvn,
      'cv': gameConfig.cv,
      'sv': gameConfig.sv,
      'app_type': gameConfig.appType,
      'app_mode': gameConfig.appMode,
      'jf_game_id': gameConfig.jfGameId,
      'pkg_channel': gameConfig.pkgChannel,
      'app_channel': gameConfig.appChannel,
      'scp': gameConfig.scp,
      'transid': tid,
      'mcount_app_key': gameConfig.mcountAppKey,
      'mcount_transaction_id': mtid,
      '_cloud_extra_base64': gameConfig.cloudExtraBase64,
      'sc': gameConfig.sc,
    };
  }

  static Map<String, String> commonParams(
    DeviceProfile device, {
    String? transId,
    String? mcountTxId,
  }) {
    final tid = transId ?? _txId(device.udid);
    final mtid = mcountTxId ?? _txId(device.udid);
    return {
      'game_id': gameId,
      'gv': gv,
      'gvn': gvn,
      'cv': cv,
      'sv': sv,
      'app_type': appType,
      'app_mode': appMode,
      'jf_game_id': jfGameId,
      'pkg_channel': pkgChannel,
      'app_channel': appChannel,
      'scp': scp,
      'transid': tid,
      'mcount_app_key': mcountAppKey,
      'mcount_transaction_id': mtid,
      '_cloud_extra_base64': cloudExtraBase64,
      'sc': sc,
    };
  }

  Options _mpayOptions(DeviceProfile device, {bool isPost = false}) => Options(
        contentType: isPost ? Headers.formUrlEncodedContentType : null,
        headers: {
          'Accept-Charset': 'UTF-8',
          'Accept-Language': 'zh-cn',
          'User-Agent': buildUserAgent(device),
          if (!isPost) 'Content-Type': Headers.formUrlEncodedContentType,
        },
      );

  /// Step 1：首次向网易 MPay 注册设备，签发持久 `device_id`。
  Future<MpayDeviceInfo> registerDevice(DeviceProfile device) async {
    final body = {
      ...buildCommonParams(device),
      'system_name': device.osName,
      'system_version': device.osVer,
      'device_name': device.deviceModel,
      'device_model': device.deviceModel,
      'resolution': device.resolution,
      'unique_id': device.udid,
      'device_type': '1',
    };
    final res = await dio.post<String>(
      gameDevicesUrl,
      data: body,
      options: _mpayOptions(device, isPost: true),
    );
    final json = _decodeJson(res, 'mpay/devices');
    final dev = json['device'];
    if (dev is! Map<String, dynamic>) {
      throw ProtocolException(
        'mpay/devices',
        _errorMessage(json, '注册设备失败'),
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    final id = dev['id']?.toString() ?? '';
    if (id.isEmpty) {
      throw ProtocolException('mpay/devices', '响应缺少 device.id', raw: res.data);
    }
    return MpayDeviceInfo(
      deviceId: id,
      key: dev['key']?.toString(),
      ursDeviceId: dev['urs_device_id']?.toString(),
    );
  }

  /// Step 2：申请网易大神预授权码（32 位 `access_token`）。
  Future<String> requestPreauthToken({
    required DeviceProfile device,
    required String deviceId,
  }) async {
    final body = {
      ...buildCommonParams(device),
      'device_id': deviceId,
      'urs_udid': deriveUrsUdid(device.udid),
      'package_name': gameConfig.packageName,
      'device_name': device.deviceModel,
      'system_version': device.osVer,
      'resolution': device.resolution,
      'device_model': device.deviceModel,
      'unique_id': device.udid,
    };
    final res = await dio.post<String>(
      preauthUrl,
      data: body,
      options: _mpayOptions(device, isPost: true),
    );
    final json = _decodeJson(res, 'mpay/urs_preauth_token');
    final token = json['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw ProtocolException(
        'mpay/urs_preauth_token',
        _errorMessage(json, '获取预授权码失败'),
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    return token;
  }

  /// Step 4：用已在网易大神确认授权的 `access_token` 换取官服长期 `token`。
  Future<OfficialUserSession> exchangeUrsToken({
    required DeviceProfile device,
    required String deviceId,
    required String accessToken,
  }) async {
    final body = {
      ...buildCommonParams(device),
      'opt_fields':
          'nickname,avatar,realname_status,mobile_bind_status,exit_popup_info,'
              'mask_related_mobile,related_login_status,detect_is_new_user',
      'device_id': deviceId,
      'access_token': accessToken,
      'package_name': gameConfig.packageName,
      'device_name': device.deviceModel,
      'system_version': device.osVer,
      'resolution': device.resolution,
      'device_model': device.deviceModel,
      'unique_id': device.udid,
    };
    final res = await dio.post<String>(
      tokenLoginUrl,
      data: body,
      options: _mpayOptions(device, isPost: true),
    );
    final json = _decodeJson(res, 'mpay/urs_token_login');
    final user = json['user'];
    if (user is! Map<String, dynamic>) {
      throw ProtocolException(
        'mpay/urs_token_login',
        _errorMessage(json, '尚未完成网易大神授权或预授权已过期'),
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    final userId = user['id']?.toString() ?? '';
    final token = user['token']?.toString() ?? '';
    if (userId.isEmpty || token.isEmpty) {
      throw ProtocolException(
        'mpay/urs_token_login',
        '响应缺少 user.id 或 user.token',
        raw: res.data,
      );
    }
    final extToken = (user['ext_access_token']?.toString() ?? '').isNotEmpty
        ? user['ext_access_token'].toString()
        : (extractExtTokenFromMpayToken(token) ?? '');
    if (extToken.isEmpty) {
      throw ProtocolException(
        'mpay/urs_token_login',
        '无法解析 EXT_ACCESS_TOKEN',
        raw: res.data,
      );
    }
    final display = (user['client_username']?.toString() ?? '').isNotEmpty
        ? user['client_username'].toString()
        : user['display_username']?.toString();
    return OfficialUserSession(
      userId: userId,
      token: token,
      extAccessToken: extToken,
      deviceId: deviceId,
      displayUsername: display,
      realnameStatus: asInt(user['realname_status']),
      needAas: user['need_aas'] == true,
    );
  }

  /// 可选：主动检查官服持久化 `token` 是否仍有效。
  Future<bool> verifyUserToken({
    required DeviceProfile device,
    required String deviceId,
    required String userId,
    required String token,
  }) async {
    final query = {
      ...buildCommonParams(device),
      'token': token,
      'opt_fields': 'realname_status',
      'verify_status': '0',
      'login_for': '2',
    };
    final res = await dio.get<String>(
      gameUserInfoUrl(deviceId, userId),
      queryParameters: query,
      options: _mpayOptions(device),
    );
    if (res.statusCode != 200) return false;
    try {
      final json = jsonDecode(res.data ?? '') as Map<String, dynamic>;
      return json['user'] is Map;
    } catch (_) {
      return false;
    }
  }

  /// Step 5a：官服扫码 (`GET /mpay/api/qrcode/scan`)。
  Future<Map<String, dynamic>> scan({
    required DeviceProfile device,
    required String uuid,
  }) async {
    final query = {
      ...buildCommonParams(device),
      'uuid': uuid,
    };
    final res = await dio.get<String>(
      scanUrl,
      queryParameters: query,
      options: _mpayOptions(device),
    );
    final json = _decodeJson(res, 'qrcode/scan');
    if (res.statusCode != null && res.statusCode! >= 400 ||
        json['qrcode_info'] is! Map) {
      throw ProtocolException(
        'qrcode/scan',
        _errorMessage(json, '扫码失败'),
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    return json;
  }

  /// Step 5b：官服确认登录 (`POST /mpay/api/qrcode/confirm_login`)。
  ///
  /// 必须经用户二次确认后调用。标准 `application/x-www-form-urlencoded` 编码，
  /// 不传 `enc_uuid`（2026-12-10 已实测通过）。
  Future<Map<String, dynamic>> confirmLogin({
    required DeviceProfile device,
    required String uuid,
    required String deviceId,
    required String token,
    required String extAccessToken,
  }) async {
    final body = {
      ...buildCommonParams(device),
      'uuid': uuid,
      'scene': '',
      'device_id': deviceId,
      'login_channel': gameConfig.pkgChannel,
      'token': token,
      'udid': device.udid,
      'pay_channel': gameConfig.pkgChannel,
      'extra_unisdk_data': jsonEncode({'EXT_ACCESS_TOKEN': extAccessToken}),
      'is_remember': '0',
    };
    final res = await dio.post<String>(
      confirmUrl,
      data: body,
      options: _mpayOptions(device, isPost: true),
    );
    final text = (res.data ?? '').trim();
    if (res.statusCode == 200 && (text.isEmpty || text == '{}')) {
      return <String, dynamic>{};
    }
    final json = _decodeJson(res, 'confirm_login');
    if (res.statusCode != null && res.statusCode! >= 400) {
      throw ProtocolException(
        'confirm_login',
        _errorMessage(json, '确认登录失败'),
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    return json;
  }

  static Map<String, dynamic> _decodeJson(Response<String> res, String stage) {
    final text = res.data ?? '';
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(
        stage,
        '响应非 JSON (HTTP ${res.statusCode})',
        raw: text,
      );
    }
  }

  static String _errorMessage(Map<String, dynamic> json, String fallback) {
    return (json['reason'] ?? json['status'] ?? json['message'] ?? fallback)
        .toString();
  }
}
