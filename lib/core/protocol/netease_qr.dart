import 'dart:convert';

import 'package:dio/dio.dart';

import '../config/channel_config.dart';
import '../util/json_value.dart';
import 'http.dart';

/// 二维码解析结果。
class QrParseResult {
  const QrParseResult({
    required this.raw,
    required this.strictMatch,
    this.uuid,
    this.host,
    this.path,
  });

  final String raw;
  final bool strictMatch;
  final String? uuid;
  final String? host;
  final String? path;

  bool get usable => uuid != null && uuid!.isNotEmpty;
}

/// `qrcode/scan` 响应中的二维码来源信息。
///
/// 这些字段由网易服务端返回，而不是二维码原文，适合在确认登录前展示给用户核对。
/// 其中 [qrcodeChannelName] 实测为「桌面模拟器」，[deviceName] / [sourceIp] 仅在
/// 服务端返回时才展示。
class QrScanInfo {
  const QrScanInfo({
    this.gameName,
    this.gameAlias,
    this.gameId,
    this.qrcodeChannelName,
    this.deviceName,
    this.sourceIp,
  });

  final String? gameName;
  final String? gameAlias;
  final String? gameId;

  /// PC 端生成二维码的客户端类型，实测值为「桌面模拟器」。
  final String? qrcodeChannelName;

  /// 若服务端返回了具体设备名/型号则记录。
  final String? deviceName;

  /// 若服务端返回了二维码生成端 IP 则记录。
  final String? sourceIp;

  bool matchesGameAlias(String expected) =>
      expected.isNotEmpty && gameAlias?.trim() == expected;

  static QrScanInfo fromJson(Map<String, dynamic> json) {
    final info = _asMap(json['qrcode_info']);
    final game = _asMap(info['game']);
    String? pick(List<String> keys) {
      for (final key in keys) {
        final text = (info[key] ?? game[key])?.toString().trim();
        if (text != null && text.isNotEmpty) return text;
      }
      return null;
    }

    return QrScanInfo(
      gameName: pick(const ['name', 'game_name']),
      gameAlias: pick(const ['game_alias', 'game_alias_name']),
      gameId: pick(const ['id', 'game_id']),
      qrcodeChannelName: pick(const ['qrcode_channel_name', 'channel_name']),
      deviceName: pick(const ['device_name', 'device_model', 'client_name']),
      sourceIp: pick(const ['ip', 'client_ip', 'qrcode_ip']),
    );
  }

  static Map<String, dynamic> _asMap(Object? value) =>
      value is Map ? value.cast<String, dynamic>() : const <String, dynamic>{};
}

/// 扫码 → 确认登录。对齐上游 `channelmgr.simulate_scan` / `simulate_confirm`。
class NeteaseQr {
  NeteaseQr(this.dio);

  final Dio dio;

  static const scanUrl = 'https://service.mkey.163.com/mpay/api/qrcode/scan';
  static const confirmUrl =
      'https://service.mkey.163.com/mpay/api/qrcode/confirm_login';

  /// 实测确认（2026-12-09）：二维码内容为明文 URL
  /// `https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=<10位数字>`。
  /// **不含 game_id** —— game_id 由 scan 响应的 qrcode_info.game 提供。
  static final RegExp strictPattern = RegExp(
    r'^https://service\.mkey\.163\.com/mpay/api/qrcode/scan\?uuid=(\d+)$',
  );

  static QrParseResult parse(String raw) {
    final text = raw.trim();
    final m = strictPattern.firstMatch(text);
    if (m != null) {
      return QrParseResult(
        raw: text,
        strictMatch: true,
        uuid: m.group(1),
        host: 'service.mkey.163.com',
        path: '/mpay/api/qrcode/scan',
      );
    }
    final uri = Uri.tryParse(text);
    final host = uri?.host ?? '';
    // 容错只允许网易官方域名。任何第三方域名或任意文本里出现 `uuid=...`
    // 都不能被当成登录码，否则攻击者可以诱导用户进入确认登录流程。
    String? uuid;
    if (_isOfficialHost(host)) {
      uuid = uri?.queryParameters['uuid'];
      if (uuid == null || uuid.isEmpty) {
        final query = uri?.query ?? '';
        uuid = RegExp(r'uuid[=:]\s*([A-Za-z0-9_-]+)')
            .firstMatch(query)
            ?.group(1);
      }
    }
    return QrParseResult(
      raw: text,
      strictMatch: false,
      uuid: uuid,
      host: uri?.host,
      path: uri?.path,
    );
  }

  static bool _isOfficialHost(String host) =>
      host == 'mkey.163.com' || host.endsWith('.mkey.163.com');

  /// GET qrcode/scan，含上游的 1424 长 ID 重试。
  ///
  /// 返回 (最终使用的 gameId, 响应 JSON)。
  Future<({String gameId, Map<String, dynamic> json})> scan({
    required String uuid,
    required String channelName,
    required String gameId,
    required ClientVersions versions,
  }) async {
    var params = <String, String>{
      'uuid': uuid,
      'login_channel': channelName,
      'app_channel': channelName,
      'pay_channel': channelName,
      'game_id': gameId,
      'gv': versions.gv,
      'gvn': versions.gvn,
      'cv': versions.cv,
    };
    var json = await _getScan(params);
    if (asInt(json['code']) == 1424) {
      final longId = (json['game'] as Map?)?['id']?.toString();
      if (longId != null && longId.isNotEmpty) {
        params = {...params, 'game_id': longId};
        json = await _getScan(params);
      }
    }
    return (gameId: params['game_id']!, json: json);
  }

  Future<Map<String, dynamic>> _getScan(Map<String, String> params) async {
    final res = await dio.get<String>(scanUrl, queryParameters: params);
    final text = res.data ?? '';
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException('qrcode/scan', '响应非 JSON', raw: text);
    }
  }

  /// POST confirm_login。**这一步会真正把账号登录进游戏**，调用前必须经用户二次确认。
  ///
  /// 报文格式严格照上游：`"&".join(f"{k}={v}")`，**不做 URL 编码**。
  /// 上游 8 个渠道均以此方式实测可用；OPPO 的 `+` 变空格问题需单独处理，
  /// 故保留 [urlEncodeValues] 开关，默认关闭以保持与上游一致。
  Future<Map<String, dynamic>> confirmLogin({
    required Map<String, Object?> channelData,
    required String uuid,
    required String gameId,
    bool urlEncodeValues = false,
  }) async {
    final merged = <String, Object?>{
      ...channelData,
      'uuid': uuid,
      'game_id': gameId,
    };
    final body = merged.entries
        .map((e) {
          final v = e.value?.toString() ?? '';
          return '${e.key}=${urlEncodeValues ? Uri.encodeQueryComponent(v) : v}';
        })
        .join('&');

    final res = await dio.post<String>(
      confirmUrl,
      data: body,
      options: Options(contentType: 'application/x-www-form-urlencoded'),
    );
    final text = res.data ?? '';
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      // 上游注释：返回 200 但内容为空字典也算成功。
      if (res.statusCode == 200 && text.trim().isEmpty) {
        return <String, dynamic>{};
      }
      throw ProtocolException('confirm_login', '响应非 JSON', raw: text);
    }
  }
}
