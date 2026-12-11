import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

import '../crypto/sign.dart';
import '../device/device_profile.dart';
import '../util/json_value.dart';
import 'http.dart';

/// 网易 UniSDK SAUTH：对齐上游 `channelUtils.buildSAUTH` / `postSignedData`。
class NeteaseSauth {
  NeteaseSauth(this.dio);

  final Dio dio;

  static String uniSauthUrl(String gameId) =>
      'https://mgbsdk.matrix.netease.com/$gameId/sdk/uni_sauth';

  /// 构造 SAUTH 报文。字段顺序与上游一致（签名覆盖原文，顺序需稳定）。
  ///
  /// [extraData] 为渠道私有 JSON 字符串，例如应用宝 QQ 的
  /// `{login_type:2, session_id:"openid", session_type:"kp_actoken", ...}`。
  static Map<String, Object?> buildSauth({
    required String loginChannel,
    required String appChannel,
    required String uid,
    required String session,
    required String gameId,
    required String sdkVersion,
    required String ip,
    required DeviceProfile device,
    Map<String, Object?> customData = const {},
  }) {
    final data = <String, Object?>{
      'gameid': gameId,
      'login_channel': loginChannel,
      'app_channel': appChannel,
      'platform': 'ad',
      'sdkuid': uid,
      'udid': device.udid,
      'sessionid': session,
      'sdk_version': sdkVersion,
      'is_unisdk_guest': 0,
      'ip': ip,
      // 上游是字符串拼接得到的紧凑 JSON，这里保持紧凑，勿改成 pyJsonEncode。
      'aim_info':
          '{"tz":"+0800","tzid":"Asia/Shanghai","aim":"$ip","country":"CN"}',
      'source_app_channel': appChannel,
      'source_platform': 'ad',
      'client_login_sn': _random(16, _hexDigits),
      'step': _random(10, _digits),
      'step2': _random(9, _digits),
      'hostid': 0,
      'sdklog': pyJsonEncode(device.toSdkLog()),
    };
    data.addAll(customData);
    return data;
  }

  /// POST uni_sauth，返回解码后的 `unisdk_login_json`（含 username 等）。
  Future<Map<String, dynamic>> uniSauth({
    required Map<String, Object?> payload,
    required String gameId,
    required String logKey,
    bool customEncodeBody = true,
  }) async {
    final url = uniSauthUrl(gameId);
    // 关键：签名必须基于实际发送的字节。大多数渠道用 CustomEncoder（`\/`），
    // 华为/荣耀的上游报文则用标准 JSON，不能无条件转义。
    final body = customEncodeBody
        ? customEncode(payload)
        : pyJsonEncode(payload);
    final res = await dio.post<String>(
      url,
      data: body,
      options: Options(
        contentType: 'application/json',
        headers: {
          'X-Client-Sign': calcSign(
            url: url,
            method: 'POST',
            body: body,
            key: logKey,
          ),
        },
      ),
    );
    final text = res.data ?? '';
    Map<String, dynamic> json;
    try {
      json = jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException('uni_sauth', '响应非 JSON', raw: text);
    }
    final encoded = json['unisdk_login_json'];
    if (encoded is! String || encoded.isEmpty) {
      throw ProtocolException(
        'uni_sauth',
        (json['status'] ?? json['error'] ?? '缺少 unisdk_login_json').toString(),
        code: asInt(json['code']),
        subcode: asInt(json['subcode']),
        raw: text,
      );
    }
    return jsonDecode(utf8.decode(base64.decode(encoded)))
        as Map<String, dynamic>;
  }

  /// 查询出口 IP（上游 `_get_my_ip`）。失败时回退，不阻断登录。
  Future<String> myIp() async {
    try {
      final res = await dio.get<String>('https://who.nie.netease.com/');
      final json = jsonDecode(res.data ?? '{}') as Map<String, dynamic>;
      final ip = json['ip'];
      if (ip is String && ip.isNotEmpty) return ip;
    } catch (_) {
      // 忽略：IP 仅用于 aim_info，取不到时用占位值。
    }
    return '127.0.0.1';
  }

  static const _hexDigits = '0123456789abcdefABCDEF';
  static const _digits = '0123456789';

  static String _random(int n, String alphabet) {
    final rng = Random.secure();
    return String.fromCharCodes(
      Iterable.generate(
        n,
        (_) => alphabet.codeUnitAt(rng.nextInt(alphabet.length)),
      ),
    );
  }
}
