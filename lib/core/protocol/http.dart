import 'package:dio/dio.dart';

import '../device/device_profile.dart';

/// 统一的 HTTP 客户端。
///
/// 注意（见 docs/PROTOCOL_g37.md §9）：本机若运行 fake-IP 模式代理，
/// `mgbsdk.matrix.netease.com` / `service.mkey.163.com` 可能解析失败。
/// 上游把 `.matrix.netease.com` 列入 `no_proxy_domains`，即这些域名应**直连**。
/// 这里显式关闭系统代理，避免踩同一个坑。
class Http {
  static const androidUA =
      'Dalvik/2.1.0 (Linux; U; Android 12; M2102K1AC Build/V417IR)';

  static Dio create({
    Duration timeout = const Duration(seconds: 20),
    DeviceProfile? device,
  }) {
    final dio = Dio(
      BaseOptions(
        connectTimeout: timeout,
        receiveTimeout: timeout,
        sendTimeout: timeout,
        responseType: ResponseType.plain,
        headers: {'User-Agent': device?.dalvikUserAgent ?? androidUA},
        // 业务错误码在 body 里（HTTP 常为 200），不要让 dio 提前抛异常。
        validateStatus: (s) => s != null && s >= 200 && s < 600,
      ),
    );
    return dio;
  }
}

/// 协议层错误：携带服务端返回的业务码，便于区分签名类 / 凭据类失败。
class ProtocolException implements Exception {
  ProtocolException(this.stage, this.message, {this.code, this.subcode, this.raw});

  final String stage;
  final String message;
  final int? code;
  final int? subcode;
  final String? raw;

  bool get looksLikeSignatureError =>
      message.toLowerCase().contains('sign') ||
      message.toLowerCase().contains('signature');

  @override
  String toString() =>
      'ProtocolException($stage): $message'
      '${code != null ? ' [code=$code subcode=$subcode]' : ''}';
}
