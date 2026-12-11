import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';

import '../util/json_value.dart';
import 'http.dart';

const _rsaBlobStorenNew =
    'STORENEW'
    'MIICeAIBADANBgkqhkiG9w0BAQEFAASCAmIwggJeAgEAAoGBANYFY/UJGSzhIhpx6YM5KJ9yRHc7YeURxzb9tDvJvMfENHlnP3DtVkOIjERbpsSd76fjtZnMWY60TpGLGyrNkvuV40L15JQhHAo9yURpPQoI0eg3SLFmTEI/MUiPRCwfwYf2deqKKlsmMSysYYHX9JiGzQuWiYZaawxprSuiqDGvAgMBAAECgYEAtQ0QV00gGABISljNMy5aeDBBTSBWG2OjxJhxLRbndZM81OsMFysgC7dq+bUS6ke1YrDWgsoFhRxxTtx/2gDYciGp/c/h0Td5pGw7T9W6zo2xWI5oh1WyTnn0Xj17O9CmOk4fFDpJ6bapL+fyDy7gkEUChJ9+p66WSAlsfUhJ2TECQQD5sFWMGE2IiEuz4fIPaDrNSTHeFQQr/ZpZ7VzB2tcG7GyZRx5YORbZmX1jR7l3H4F98MgqCGs88w6FKnCpxDK3AkEA225CphAcfyiH0ShlZxEXBgIYt3V8nQuc/g2KJtiV6eeFkxmOMHbVTPGkARvt5VoPYEjwPTg43oqTDJVtlWagyQJBAOvEeJLno9aHNExvznyD4/pR4hec6qqLNgMyIYMfHCl6d3UodVvC1HO1/nMPl+4GvuRnxuoBtxj/PTe7AlUbYPMCQQDOkf4sVv58tqslO+I6JNyHy3F5RCELtuMUR6rG5x46FLqqwGQbO8ORq+m5IZHTV/Uhr4h6GXNwDQRh1EpVW0gBAkAp/v3tPI1riz6UuG0I6uf5er26yl5evPyPrjrD299L4Qy/1EIunayC7JYcSGlR01+EDYYgwUkec+QgrRC/NstV';

class OppoGameAccount {
  const OppoGameAccount({
    required this.accountId,
    required this.userId,
    required this.roleId,
    required this.roleName,
    required this.realmId,
    required this.realmName,
    required this.loginTime,
    required this.roleLevel,
    required this.accountName,
  });

  final String accountId;
  final String userId;
  final String roleId;
  final String roleName;
  final String realmId;
  final String realmName;
  final int loginTime;
  final int roleLevel;
  final String accountName;

  String get displayName {
    final role = roleName.trim();
    if (role.isNotEmpty) return role;
    final name = accountName.trim();
    if (name.isEmpty) return accountId;
    if (name.startsWith('GU')) return '默认账号';
    return name;
  }

  Map<String, Object?> toJson() => {
    'account_id': accountId,
    'user_id': userId,
    'role_id': roleId,
    'role_name': roleName,
    'realm_id': realmId,
    'realm_name': realmName,
    'login_time': loginTime,
    'role_level': roleLevel,
    'account_name': accountName,
  };

  factory OppoGameAccount.fromJson(Map<String, dynamic> json) =>
      OppoGameAccount(
        accountId: json['account_id']?.toString() ?? '',
        userId: json['user_id']?.toString() ?? '',
        roleId: json['role_id']?.toString() ?? '',
        roleName: json['role_name']?.toString() ?? '',
        realmId: json['realm_id']?.toString() ?? '',
        realmName: json['realm_name']?.toString() ?? '',
        loginTime: asInt(json['login_time']) ?? 0,
        roleLevel: asInt(json['role_level']) ?? 0,
        accountName: json['account_name']?.toString() ?? '',
      );
}

class OppoUserLoginResult {
  const OppoUserLoginResult({
    required this.code,
    required this.message,
    required this.ticket,
    required this.traceId,
    required this.age,
    required this.userId,
    required this.userName,
  });

  final String code;
  final String message;
  final String ticket;
  final String traceId;
  final int age;
  final String userId;
  final String userName;

  bool get ok => code.isEmpty || code == '200';
}

class OppoRolesResult {
  const OppoRolesResult({
    required this.code,
    required this.message,
    required this.accounts,
  });
  final String code;
  final String message;
  final List<OppoGameAccount> accounts;
  bool get ok => code.isEmpty || code == '200';
}

class OppoGameSdk {
  OppoGameSdk(this.dio, {required this.udid, required this.vaid}) {
    _rsq = (DateTime.now().millisecondsSinceEpoch ~/ 1000) % 100000;
  }

  final Dio dio;
  final String udid;
  final String vaid;
  late int _rsq;

  static const sdkVersion = 6070105;

  static String get userAgent =>
      _percent('Xiaomi/MI/32/12/unknown/$sdkVersion/2401/$sdkVersion');

  static String get ocs =>
      _percent('Xiaomi/MI/32/12/unknown/$sdkVersion/unknown/$sdkVersion');

  String get _deviceId => '///$vaid';

  int _nextRsq() => ++_rsq;

  Future<OppoUserLoginResult> userLogin({
    required String pkgName,
    required String secondaryToken,
  }) async {
    final params = <String, String>{
      'adId': '',
      'pkgName': pkgName,
      'token': secondaryToken,
    };
    final body = await _get('/gamesdk/v2/user/login', params);
    return parseGameAccounts(body);
  }

  Future<OppoRolesResult> latestRoles({
    required String pkgName,
    required String secondaryToken,
  }) async {
    final params = <String, String>{
      'pkgName': pkgName,
      'token': secondaryToken,
    };
    final body = await _get('/gamesdk/v2/user/account-latest-role', params);
    return parseLatestRoles(body);
  }

  Future<Uint8List> _get(String path, Map<String, String> params) async {
    final query = params.entries
        .map(
          (e) =>
              '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}',
        )
        .join('&');
    final fullUrl =
        'https://isdk.heytapmobi.com$path'
        '${query.isEmpty ? '' : '?$query'}';
    final tMs = DateTime.now().millisecondsSinceEpoch;
    final headers = _buildHeaders(fullUrl: fullUrl, tMs: tMs);
    final res = await dio.get<List<int>>(
      fullUrl,
      options: Options(
        responseType: ResponseType.bytes,
        headers: headers,
        validateStatus: (_) => true,
      ),
    );
    final bytes = res.data ?? const <int>[];
    if (res.statusCode != 200) {
      // 不把响应体带入异常：GameSDK 错误体可能回显 token。
      throw ProtocolException(
        'oppo_gamesdk',
        'HTTP ${res.statusCode}',
        code: res.statusCode,
      );
    }
    return Uint8List.fromList(bytes);
  }

  Map<String, String> _buildHeaders({
    required String fullUrl,
    required int tMs,
  }) {
    final pathQuery = _splitPathQuery(fullUrl);
    final prefix =
        'a78b923440df20ce'
        'a31cfccd172003e00f5ac59c95387a3b'
        '$ocs'
        '$tMs'
        '$_deviceId'
        '${pathQuery.$1}'
        '${pathQuery.$2}';
    final sign = md5
        .convert(utf8.encode('$prefix${prefix.length}$_rsaBlobStorenNew'))
        .toString();
    return {
      'Accept': 'application/x-protostuff; charset=UTF-8',
      'User-Agent': userAgent,
      't': '$tMs',
      'id': _deviceId,
      'udid': udid,
      'oaid': '',
      'vaid': vaid,
      'MkMixId': '',
      'ocs': ocs,
      'ch': '2401',
      'oak': 'a78b923440df20ce',
      'locale': '-;cn',
      'rom': 'unknown',
      'pid': '1001',
      'country': 'CN',
      'sdkversion': '$sdkVersion',
      'sdkType': '0',
      'net': 'wifi',
      'sign': sign,
      'appversion': '2.0.15',
      'appid': 'OPPO#1001#CN',
      'ouidStatus': 'false',
      'clientTime': '$tMs',
      'ct': '$tMs',
      'h': '900',
      'w': '1600',
      'rsq': '${_nextRsq()}',
      'extOriginalUrl': fullUrl,
    };
  }

  static (String, String) _splitPathQuery(String url) {
    final uri = Uri.parse(url);
    return (uri.path, uri.query);
  }

  static String _percent(String raw) => Uri.encodeComponent(raw);

  OppoUserLoginResult parseGameAccounts(Uint8List bytes) {
    var code = '';
    var message = '';
    var ticket = '';
    var traceId = '';
    var age = 0;
    var userId = '';
    var userName = '';
    for (final field in _parseFields(bytes)) {
      switch (field.number) {
        case 1:
          code = _utf8(field.bytes);
        case 2:
          message = _utf8(field.bytes);
        case 11:
          final user = _parseFields(field.bytes);
          for (final item in user) {
            switch (item.number) {
              case 11:
                userId = _utf8(item.bytes);
              case 12:
                userName = _utf8(item.bytes);
              case 18:
                age = item.varint;
            }
          }
        case 15:
          ticket = _utf8(field.bytes);
        case 19:
          traceId = _utf8(field.bytes);
      }
    }
    return OppoUserLoginResult(
      code: code.trim(),
      message: message,
      ticket: ticket.trim(),
      traceId: traceId,
      age: age,
      userId: userId,
      userName: userName,
    );
  }

  OppoRolesResult parseLatestRoles(Uint8List bytes) {
    var code = '';
    var message = '';
    final accounts = <OppoGameAccount>[];
    for (final field in _parseFields(bytes)) {
      if (field.number == 1) code = _utf8(field.bytes);
      if (field.number == 2) message = _utf8(field.bytes);
      if (field.number == 11) {
        var accountId = '';
        var userId = '';
        var roleId = '';
        var roleName = '';
        var realmId = '';
        var realmName = '';
        var loginTime = 0;
        var roleLevel = 0;
        var accountName = '';
        for (final item in _parseFields(field.bytes)) {
          switch (item.number) {
            case 11:
              userId = _utf8(item.bytes);
            case 12:
              accountId = _utf8(item.bytes);
            case 13:
              realmId = _utf8(item.bytes);
            case 14:
              realmName = _utf8(item.bytes);
            case 15:
              roleId = _utf8(item.bytes);
            case 16:
              roleName = _utf8(item.bytes);
            case 17:
              loginTime = item.varint;
            case 18:
              roleLevel = item.varint;
            case 19:
              accountName = _utf8(item.bytes);
          }
        }
        if (accountId.isNotEmpty) {
          accounts.add(
            OppoGameAccount(
              accountId: accountId,
              userId: userId,
              roleId: roleId,
              roleName: roleName,
              realmId: realmId,
              realmName: realmName,
              loginTime: loginTime,
              roleLevel: roleLevel,
              accountName: accountName,
            ),
          );
        }
      }
    }
    return OppoRolesResult(
      code: code.trim(),
      message: message,
      accounts: accounts,
    );
  }

  static String _utf8(Uint8List bytes) =>
      utf8.decode(bytes, allowMalformed: true);
}

class _ProtoField {
  const _ProtoField(this.number, this.wireType, this.varint, this.bytes);
  final int number;
  final int wireType;
  final int varint;
  final Uint8List bytes;
}

List<_ProtoField> _parseFields(Uint8List data) {
  final out = <_ProtoField>[];
  var pos = 0;
  int readVarint() {
    var result = 0;
    var shift = 0;
    while (pos < data.length) {
      final b = data[pos++];
      result |= (b & 0x7f) << shift;
      if ((b & 0x80) == 0) return result;
      shift += 7;
      if (shift > 63) throw const FormatException('protobuf varint too long');
    }
    throw const FormatException('truncated protobuf varint');
  }

  while (pos < data.length) {
    final tag = readVarint();
    final number = tag >> 3;
    final wire = tag & 7;
    if (number <= 0) throw const FormatException('bad protobuf field');
    switch (wire) {
      case 0:
        out.add(_ProtoField(number, wire, readVarint(), Uint8List(0)));
      case 1:
        if (pos + 8 > data.length) {
          throw const FormatException('truncated fixed64');
        }
        pos += 8;
        out.add(_ProtoField(number, wire, 0, Uint8List(0)));
      case 2:
        final len = readVarint();
        if (pos + len > data.length) {
          throw const FormatException('truncated bytes');
        }
        out.add(
          _ProtoField(
            number,
            wire,
            0,
            Uint8List.sublistView(data, pos, pos + len),
          ),
        );
        pos += len;
      case 5:
        if (pos + 4 > data.length) {
          throw const FormatException('truncated fixed32');
        }
        pos += 4;
        out.add(_ProtoField(number, wire, 0, Uint8List(0)));
      default:
        throw FormatException('unsupported protobuf wire type $wire');
    }
  }
  return out;
}
