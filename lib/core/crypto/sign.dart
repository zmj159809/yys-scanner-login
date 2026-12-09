/// g37 协议签名与 JSON 序列化。
///
/// 逐行对齐上游 `channelUtils.py` 的 `get_sign_src` / `calcSign` / `CustomEncoder`，
/// 并已用 `tools/g37_probe.py` 对网易线上服务实测验证通过。
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 签名原文 = METHOD(大写) + URL 去掉 scheme 后从第一个 '/' 起的路径(含 query) + 请求体原文。
///
/// [body] 必须是**实际发出的字节**（即已过 [customEncode] 处理），否则签名必然不匹配。
String signSource(String method, String url, String body) {
  final stripped = url.replaceAll('://', '');
  final idx = stripped.indexOf('/');
  final path = idx == -1 ? '' : stripped.substring(idx);
  return '${method.toUpperCase()}$path$body';
}

/// X-Client-Sign = hex(HMAC-SHA256(key: logKey, msg: signSource))。
String calcSign({
  required String url,
  required String method,
  required String body,
  required String key,
}) {
  final src = signSource(method, url, body);
  return Hmac(sha256, utf8.encode(key)).convert(utf8.encode(src)).toString();
}

/// 等价于 Python `json.dumps` 的默认输出（分隔符 `", "` 与 `": "`）。
///
/// 之所以不用 Dart 的 `jsonEncode`（紧凑无空格）：签名覆盖请求体原文，
/// 与上游保持逐字节一致可排除服务端做归一化时的不确定性。
/// 仅支持 SAUTH 用到的类型；字符串均为 ASCII（设备型号 / 包名 / base64 token）。
String pyJsonEncode(Object? value) {
  if (value == null) return 'null';
  if (value is bool) return value ? 'true' : 'false';
  if (value is int) return value.toString();
  if (value is double) return value.toString();
  if (value is String) return jsonEncode(value);
  if (value is List) {
    return '[${value.map(pyJsonEncode).join(', ')}]';
  }
  if (value is Map) {
    final parts = value.entries.map(
      (e) => '${jsonEncode(e.key.toString())}: ${pyJsonEncode(e.value)}',
    );
    return '{${parts.join(', ')}}';
  }
  throw ArgumentError('pyJsonEncode 不支持的类型: ${value.runtimeType}');
}

/// 上游 `CustomEncoder`：序列化后把所有 `/` 转义成 `\/`。
///
/// 这是 g37 渠道服的常规取值（`postSignedData(..., need_custom_encode=True)`）。
/// **签名必须基于本函数的输出**，不是转义前的字符串。
String customEncode(Object? value) => pyJsonEncode(value).replaceAll('/', r'\/');

/// MD5 hex，用于 YSDK 的 sig 参数。
String md5Hex(String input) => md5.convert(utf8.encode(input)).toString();

/// base64(HMAC-SHA256) —— YSDK `/cmd/QQCodeLogin` 的 Auth-Secret-Digest。
String hmacSha256Base64({required String key, required String message}) {
  final digest = Hmac(sha256, utf8.encode(key)).convert(utf8.encode(message)).bytes;
  return base64.encode(digest);
}
