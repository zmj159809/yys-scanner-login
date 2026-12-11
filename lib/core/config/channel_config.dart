import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// 从 `assets/game_channels_g37.json` 加载 g37 渠道配置。
///
/// 该文件由上游 `cloudRes.json` v6.3.4-stable 提取，8 个渠道共用同一 logKey。
class ChannelConfig {
  const ChannelConfig({
    required this.gameId,
    required this.logKey,
    required this.channels,
    required this.clientVersions,
  });

  final String gameId;
  final String logKey;
  final Map<String, ChannelEntry> channels;
  final ClientVersions clientVersions;

  ChannelEntry? channel(String appChannel) => channels[appChannel];

  static Future<ChannelConfig> load() async {
    final raw = await rootBundle.loadString('assets/game_channels_g37.json');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final list = (json['channels'] as List).cast<Map<String, dynamic>>();
    final map = <String, ChannelEntry>{
      for (final e in list) (e['app_channel'] as String): ChannelEntry.fromJson(e),
    };
    final cv = (json['client_versions'] as Map?)?.cast<String, dynamic>() ?? {};
    return ChannelConfig(
      gameId: json['game_id'] as String? ?? 'g37',
      logKey: json['log_key'] as String,
      channels: map,
      clientVersions: ClientVersions(
        gv: cv['gv'] as String? ?? '157',
        gvn: cv['gvn'] as String? ?? '1.5.80',
        cv: cv['cv'] as String? ?? 'a1.5.0',
      ),
    );
  }
}

class ClientVersions {
  const ClientVersions({required this.gv, required this.gvn, required this.cv});
  final String gv;
  final String gvn;
  final String cv;
}

class ChannelEntry {
  const ChannelEntry({
    required this.appChannel,
    required this.packageName,
    required this.logKey,
    this.displayName,
    this.params = const {},
  });

  final String appChannel;
  final String packageName;
  final String logKey;
  final String? displayName;

  /// 渠道私有参数块，例如 myapp 的 {wx_appid, channel}。
  final Map<String, dynamic> params;

  /// 应用宝 QQ 的 offerid / appid（g37 实测为 1105545164）。
  String? get qqAppId => params['channel']?.toString();

  /// 应用宝微信的 wx_appid。
  String? get wxAppId => params['wx_appid']?.toString();

  String? get bilibiliGameId => params['bili_game_id']?.toString();

  String? get bilibiliAppKey => params['app_key']?.toString();

  String? get bilibiliSdkVersion => params['sdk_ver']?.toString();

  static ChannelEntry fromJson(Map<String, dynamic> json) {
    final appChannel = json['app_channel'] as String;
    final block = json[appChannel];
    return ChannelEntry(
      appChannel: appChannel,
      packageName: json['package_name'] as String? ?? '',
      logKey: json['log_key'] as String,
      displayName: json['name'] as String?,
      params: block is Map<String, dynamic>
          ? block
          : (block == null ? const {} : {appChannel: block}),
    );
  }
}
