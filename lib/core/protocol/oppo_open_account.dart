import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import 'http.dart';
import 'oppo_consts.dart';

const _bizkSecretKey = '6CyfIPKEDKF0RIR3fdtFsQ==';

/// 复刻上游 `oppoOpenAccount/sign.py::sign_request`。
///
/// 注意排序依据是 **`name=value&` 整段字符串的小写形式**，不是字段名排序；
/// 空字符串、纯空白、空 Map/List 都会被过滤。
String oppoSignRequest(Map<String, Object?> values) {
  final parts = <String>[];
  for (final entry in values.entries) {
    if (entry.key == 'sign') continue;
    final value = entry.value;
    if (value == null) continue;
    if (value is String && value.trim().isEmpty) continue;
    if (value is List && value.isEmpty) continue;
    if (value is Map && value.isEmpty) continue;
    parts.add('${entry.key}=${_javaValue(value)}&');
  }
  if (parts.isEmpty) return _md5Hex('key=$_bizkSecretKey');
  parts.sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final source = parts.join();
  return _md5Hex('${source}key=$_bizkSecretKey');
}

String _javaValue(Object? value) {
  if (value is bool) return value ? 'true' : 'false';
  if (value == null) return 'null';
  if (value is Map) {
    final keys = value.keys.map((e) => e.toString()).toList()..sort();
    final body = keys
        .map((k) => '${_javaValue(k)}=${_javaValue(value[k])}')
        .join(', ');
    return '{$body}';
  }
  if (value is List) {
    return '[${value.map(_javaValue).join(', ')}]';
  }
  return value.toString();
}

String _md5Hex(String text) => md5.convert(utf8.encode(text)).toString();

class OppoLoginTokens {
  const OppoLoginTokens({
    required this.raw,
    required this.idToken,
    required this.accessToken,
    required this.refreshToken,
    required this.ssoid,
    required this.primaryToken,
    required this.refreshTicket,
    required this.deviceId,
    required this.secondaryTokenMap,
  });

  final Map<String, dynamic> raw;
  final String idToken;
  final String accessToken;
  final String refreshToken;
  final String ssoid;
  final String primaryToken;
  final String refreshTicket;
  final String deviceId;
  final Map<String, String> secondaryTokenMap;

  factory OppoLoginTokens.fromJson(Map<String, dynamic> json) {
    final accountToken = (json['accountToken'] as Map?)
        ?.cast<String, dynamic>();
    if (accountToken == null) {
      throw ProtocolException('oppo_login', '登录响应缺少 accountToken');
    }
    String str(Object? v) => v?.toString().trim() ?? '';
    final idToken = str(accountToken['idToken']);
    final accessToken = str(accountToken['accessToken']);
    final refreshToken = str(accountToken['refreshToken']);
    final ssoid = str(json['ssoid']);
    final primaryToken = str(json['primaryToken']);
    final refreshTicket = str(json['refreshTicket']);
    if (idToken.isEmpty ||
        accessToken.isEmpty ||
        refreshToken.isEmpty ||
        ssoid.isEmpty ||
        primaryToken.isEmpty ||
        refreshTicket.isEmpty) {
      throw ProtocolException('oppo_login', '登录响应缺少 OPPO 必要 token 字段');
    }
    final secMap = <String, String>{};
    final rawSec = json['secondaryTokenMap'];
    if (rawSec is Map) {
      for (final entry in rawSec.entries) {
        final value = entry.value?.toString().trim() ?? '';
        if (value.isNotEmpty) secMap[entry.key.toString()] = value;
      }
    }
    return OppoLoginTokens(
      raw: json,
      idToken: idToken,
      accessToken: accessToken,
      refreshToken: refreshToken,
      ssoid: ssoid,
      primaryToken: primaryToken,
      refreshTicket: refreshTicket,
      deviceId: str(json['deviceId']),
      secondaryTokenMap: secMap,
    );
  }
}

class OppoOpenAccountState {
  const OppoOpenAccountState({
    this.authorize = const {},
    this.authorizeSuccess = false,
    this.refresh = const {},
    this.bizToken = const {},
    this.secondaryTokenMap = const {},
    this.deviceId = '',
    this.sessionTicket = '',
  });

  final Map<String, dynamic> authorize;
  final bool authorizeSuccess;
  final Map<String, dynamic> refresh;
  final Map<String, dynamic> bizToken;
  final Map<String, String> secondaryTokenMap;
  final String deviceId;
  final String sessionTicket;

  factory OppoOpenAccountState.fromJson(Map<String, dynamic> json) {
    final auth =
        (json['authorize'] as Map?)?.cast<String, dynamic>() ?? const {};
    final sec = <String, String>{};
    final rawSec = json['secondaryTokenMap'];
    if (rawSec is Map) {
      for (final entry in rawSec.entries) {
        final value = entry.value?.toString().trim() ?? '';
        if (value.isNotEmpty) sec[entry.key.toString()] = value;
      }
    }
    return OppoOpenAccountState(
      authorize: auth,
      authorizeSuccess: auth['success'] == true,
      refresh: (json['refresh'] as Map?)?.cast<String, dynamic>() ?? const {},
      bizToken: (json['bizToken'] as Map?)?.cast<String, dynamic>() ?? const {},
      secondaryTokenMap: sec,
      deviceId: json['deviceId']?.toString() ?? '',
      sessionTicket: json['sessionTicket']?.toString() ?? '',
    );
  }

  Map<String, Object?> toJson() => {
    'authorize': authorize,
    'refresh': refresh,
    'bizToken': bizToken,
    'secondaryTokenMap': secondaryTokenMap,
    'deviceId': deviceId,
    'sessionTicket': sessionTicket,
  };

  String pickSecondaryToken(String pkgHost) {
    final fromState = secondaryTokenMap[pkgHost]?.trim() ?? '';
    if (fromState.isNotEmpty) return fromState;
    if (secondaryTokenMap.length == 1) {
      return secondaryTokenMap.values.first.trim();
    }
    return '';
  }

  OppoOpenAccountState copyWith({
    Map<String, dynamic>? authorize,
    bool? authorizeSuccess,
    Map<String, dynamic>? refresh,
    Map<String, dynamic>? bizToken,
    Map<String, String>? secondaryTokenMap,
    String? deviceId,
    String? sessionTicket,
  }) => OppoOpenAccountState(
    authorize: authorize ?? this.authorize,
    authorizeSuccess: authorizeSuccess ?? this.authorizeSuccess,
    refresh: refresh ?? this.refresh,
    bizToken: bizToken ?? this.bizToken,
    secondaryTokenMap: secondaryTokenMap ?? this.secondaryTokenMap,
    deviceId: deviceId ?? this.deviceId,
    sessionTicket: sessionTicket ?? this.sessionTicket,
  );
}

class OppoAuthorizeResult {
  const OppoAuthorizeResult({
    required this.success,
    required this.raw,
    required this.bizToken,
    required this.deviceId,
    required this.sessionTicket,
  });
  final bool success;
  final Map<String, dynamic> raw;
  final Map<String, dynamic> bizToken;
  final String deviceId;
  final String sessionTicket;
}

class OppoRefreshResult {
  const OppoRefreshResult({
    required this.success,
    required this.raw,
    required this.secondaryTokenMap,
    required this.v3TokenResp,
    required this.deviceId,
    required this.sessionTicket,
  });
  final bool success;
  final Map<String, dynamic> raw;
  final Map<String, String> secondaryTokenMap;
  final Map<String, dynamic> v3TokenResp;
  final String deviceId;
  final String sessionTicket;
}

class OppoOpenAccount {
  static final Stopwatch _uptime = Stopwatch()..start();

  OppoOpenAccount(this.dio, {required this.guid, required this.guidUuid});

  final Dio dio;
  final String guid;
  final String guidUuid;

  Future<OppoAuthorizeResult> authorize({
    required String idToken,
    required String deviceId,
    String sessionTicket = '',
  }) async {
    final envParam = OppoNativeConsts.buildEnvParam(
      nowMs: DateTime.now().millisecondsSinceEpoch,
      uptimeMs: _uptime.elapsedMilliseconds,
    );
    final envInfo = OppoNativeConsts.buildEnvInfo(
      appId: OppoNativeConsts.appId,
      deviceId: deviceId,
      envParam: envParam,
      pkgName: OppoNativeConsts.pkgAccountSdk,
      pkgNameSign: OppoNativeConsts.pkgNameSign,
    );
    final body = <String, Object?>{
      'bizk': OppoNativeConsts.bizk,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'sign': '',
      'envInfo': envInfo,
      'accountIdToken': idToken,
      'bizAppKey': OppoNativeConsts.bizAppKey,
    };
    body['sign'] = oppoSignRequest(body);

    final json = await _postPlainJson(
      'api/authorize',
      body,
      sessionTicket,
      deviceId,
    );
    final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    return OppoAuthorizeResult(
      success: json['success'] == true,
      raw: json,
      bizToken: (data['bizToken'] as Map?)?.cast<String, dynamic>() ?? const {},
      deviceId: data['deviceId']?.toString() ?? '',
      sessionTicket: _sessionTicket,
    );
  }

  Future<OppoRefreshResult> refresh({
    required String refreshToken,
    required String ssoid,
    required String primaryToken,
    required String refreshTicket,
    required String accessToken,
    required Map<String, String> secondaryTokenMap,
    required String deviceId,
    String sessionTicket = '',
  }) async {
    final envParam = OppoNativeConsts.buildEnvParam(
      nowMs: DateTime.now().millisecondsSinceEpoch,
      uptimeMs: _uptime.elapsedMilliseconds,
    );
    final envInfo = OppoNativeConsts.buildEnvInfo(
      appId: OppoNativeConsts.appId,
      deviceId: deviceId,
      envParam: envParam,
      pkgName: OppoNativeConsts.pkgAccountSdk,
      pkgNameSign: OppoNativeConsts.pkgNameSign,
    );
    final packageSignMap = <String, String>{};
    final sec = secondaryTokenMap[OppoNativeConsts.pkgHost]?.trim() ?? '';
    if (sec.isNotEmpty) packageSignMap[OppoNativeConsts.pkgHost] = sec;

    final body = <String, Object?>{
      'bizk': OppoNativeConsts.bizk,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'sign': '',
      'refreshToken': refreshToken,
      'ssoid': ssoid,
      'primaryToken': primaryToken,
      'packageSignMap': packageSignMap,
      'refreshTicket': refreshTicket,
      'envInfo': envInfo,
      'accessToken': accessToken,
    };
    body['sign'] = oppoSignRequest(body);

    final json = await _postPlainJson(
      'api/token/refresh',
      body,
      sessionTicket,
      deviceId,
    );
    final data = (json['data'] as Map?)?.cast<String, dynamic>() ?? const {};
    final secMap = <String, String>{};
    final rawSec = data['secondaryTokenMap'];
    if (rawSec is Map) {
      for (final entry in rawSec.entries) {
        final value = entry.value?.toString().trim() ?? '';
        if (value.isNotEmpty) secMap[entry.key.toString()] = value;
      }
    }
    return OppoRefreshResult(
      success: json['success'] == true,
      raw: json,
      secondaryTokenMap: secMap,
      v3TokenResp:
          (data['v3TokenResp'] as Map?)?.cast<String, dynamic>() ?? const {},
      deviceId: data['deviceId']?.toString() ?? '',
      sessionTicket: _sessionTicket,
    );
  }

  String _sessionTicket = '';

  Future<Map<String, dynamic>> _postPlainJson(
    String path,
    Map<String, Object?> body,
    String sessionTicket,
    String deviceId,
  ) async {
    final url = OppoNativeConsts.openAccountBaseUrl + path;
    final headers =
        <String, String>{
          ...OppoNativeConsts.vipHeaders(
            guid: guid,
            guidUuid: guidUuid,
            deviceId: deviceId,
          ),
          'is_open_account': 'true',
          'Accept': 'application/json',
          'X-Protocol-Ver': '3.0',
          'X-Protocol-Version': '3.0',
          'Content-Type': 'application/json; charset=UTF-8',
        }..removeWhere(
          (key, _) => const {
            'X-Key',
            'X-I-V',
            'X-Security',
            'X-Safety',
            'X-Protocol',
            'X-Session-Ticket',
          }.contains(key),
        );
    final res = await dio.post<String>(
      url,
      data: jsonEncode(body),
      options: Options(headers: headers),
    );
    final ticket = res.headers.value('x-session-ticket');
    if (ticket != null && ticket.isNotEmpty) _sessionTicket = ticket;
    final text = res.data ?? '';
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(
        'oppo_open_account',
        '响应非 JSON',
        code: res.statusCode,
      );
    }
  }
}
