import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

/// 渠道在当前游戏下的支持状态。
///
/// 区分「已实测 (verified)」「已配置但未真机实测 (configured)」与「暂不支持 (unsupported)」，
/// 避免将未实测参数误标为已验证。
enum ChannelSupportStatus {
  verified('已实测'),
  configured('已配置 · 未实测'),
  unsupported('暂不支持');

  const ChannelSupportStatus(this.label);

  final String label;

  static ChannelSupportStatus fromJson(Object? raw) {
    switch (raw?.toString().trim().toLowerCase()) {
      case 'verified':
        return ChannelSupportStatus.verified;
      case 'configured':
      case 'experimental':
        return ChannelSupportStatus.configured;
      case 'unsupported':
        return ChannelSupportStatus.unsupported;
      default:
        return ChannelSupportStatus.verified;
    }
  }
}

/// 官服 MPay 协议参数。
class OfficialGameConfig {
  const OfficialGameConfig({
    required this.gameId,
    required this.jfGameId,
    required this.gv,
    required this.gvn,
    required this.cv,
    required this.sv,
    required this.appChannel,
    required this.packageName,
    required this.mcountAppKey,
    this.pkgChannel = 'netease',
    this.appType = 'games',
    this.appMode = '2',
    this.scp = 'a',
    this.cloudExtraBase64 = 'e30=',
    this.sc = '1',
    this.supportStatus = ChannelSupportStatus.verified,
  });

  final String gameId;
  final String jfGameId;
  final String gv;
  final String gvn;
  final String cv;
  final String sv;
  final String appChannel;
  final String packageName;
  final String mcountAppKey;
  final String pkgChannel;
  final String appType;
  final String appMode;
  final String scp;
  final String cloudExtraBase64;
  final String sc;
  final ChannelSupportStatus supportStatus;

  static const g37 = OfficialGameConfig(
    gameId: 'aecflsysdmaaaag3-g-g37',
    jfGameId: 'g37',
    gv: '260814',
    gvn: '2.8.80',
    cv: 'a5.18.0',
    sv: '35',
    appChannel: 'netease.wyzymnqsd_cps_dev',
    packageName: 'com.netease.onmyoji.wyzymnqsd_cps',
    mcountAppKey: 'EEkEEXLymcNjM42yLY3Bn6AO15aGy4yq',
    supportStatus: ChannelSupportStatus.verified,
  );

  static OfficialGameConfig? fromJson(Object? raw, {String? fallbackJfGameId}) {
    if (raw is! Map) return null;
    final json = raw.cast<String, dynamic>();
    final gameId = json['game_id']?.toString().trim() ?? '';
    final appChannel = json['app_channel']?.toString().trim() ?? '';
    final packageName = json['package_name']?.toString().trim() ?? '';
    final mcountAppKey = json['mcount_app_key']?.toString().trim() ?? '';
    if (gameId.isEmpty ||
        appChannel.isEmpty ||
        packageName.isEmpty ||
        mcountAppKey.isEmpty) {
      return null;
    }
    return OfficialGameConfig(
      gameId: gameId,
      jfGameId:
          json['jf_game_id']?.toString().trim() ?? fallbackJfGameId ?? 'g37',
      gv: json['gv']?.toString() ?? '260814',
      gvn: json['gvn']?.toString() ?? '2.8.80',
      cv: json['cv']?.toString() ?? 'a5.18.0',
      sv: json['sv']?.toString() ?? '35',
      appChannel: appChannel,
      packageName: packageName,
      mcountAppKey: mcountAppKey,
      pkgChannel: json['pkg_channel']?.toString() ?? 'netease',
      appType: json['app_type']?.toString() ?? 'games',
      appMode: json['app_mode']?.toString() ?? '2',
      scp: json['scp']?.toString() ?? 'a',
      cloudExtraBase64: json['cloud_extra_base64']?.toString() ?? 'e30=',
      sc: json['sc']?.toString() ?? '1',
      supportStatus: ChannelSupportStatus.fromJson(json['support_status']),
    );
  }
}

/// 多游戏配置目录。
class GameCatalog {
  const GameCatalog({
    required this.games,
    required this.orderedGames,
    required this.defaultGameId,
  });

  final Map<String, ChannelConfig> games;
  final List<ChannelConfig> orderedGames;
  final String defaultGameId;

  ChannelConfig? findByGameId(String id) {
    final normalized = id.trim().toLowerCase();
    for (final entry in games.entries) {
      if (entry.key.toLowerCase() == normalized) return entry.value;
    }
    return null;
  }

  /// 通过短 ID（`g37`/`h55`）、长 ID 或官服 MPay ID 查找游戏配置。
  ChannelConfig? findByAnyId(String id) {
    final normalized = id.trim().toLowerCase();
    if (normalized.isEmpty) return null;
    for (final game in orderedGames) {
      if (game.gameId.toLowerCase() == normalized) return game;
      if (game.longGameId?.toLowerCase() == normalized) return game;
      if (game.official?.gameId.toLowerCase() == normalized) return game;
      if (game.official?.jfGameId.toLowerCase() == normalized) return game;
    }
    return null;
  }

  ChannelConfig get defaultGame =>
      findByGameId(defaultGameId) ?? orderedGames.first;

  static Future<GameCatalog> load({
    String assetPath = 'assets/games_channels.json',
  }) async {
    final raw = await rootBundle.loadString(assetPath);
    final json = jsonDecode(raw) as Map<String, dynamic>;
    return fromJson(json);
  }

  static GameCatalog fromJson(Map<String, dynamic> json) {
    final rawGames = (json['games'] as List?)?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[];
    final ordered = <ChannelConfig>[
      for (final g in rawGames) ChannelConfig.fromJson(g),
    ];
    final map = <String, ChannelConfig>{
      for (final g in ordered) g.gameId: g,
    };
    final defaultId = json['default_game_id'] as String? ??
        (ordered.isNotEmpty ? ordered.first.gameId : 'g37');
    return GameCatalog(
      games: map,
      orderedGames: ordered,
      defaultGameId: defaultId,
    );
  }
}

/// 单个游戏的渠道配置。
class ChannelConfig {
  const ChannelConfig({
    required this.gameId,
    required this.logKey,
    required this.channels,
    required this.clientVersions,
    this.name = '阴阳师',
    this.longGameId,
    this.official,
  });

  final String gameId;
  final String name;
  final String? longGameId;
  final String logKey;
  final Map<String, ChannelEntry> channels;
  final ClientVersions clientVersions;
  final OfficialGameConfig? official;

  ChannelEntry? channel(String appChannel) => channels[appChannel];

  /// 查询指定客户端适配器在当前游戏下的支持状态。
  ChannelSupportStatus supportStatusForAdapter(String adapterId) {
    if (adapterId == 'netease_official') {
      return official?.supportStatus ?? ChannelSupportStatus.unsupported;
    }
    final key =
        adapterId == 'myapp_qq' || adapterId == 'myapp_wechat'
            ? 'myapp'
            : adapterId;
    final entry = channel(key);
    if (entry == null) return ChannelSupportStatus.unsupported;
    return entry.supportStatus;
  }

  static ChannelConfig fromJson(Map<String, dynamic> json) {
    final gameId = json['game_id'] as String? ?? 'g37';
    final list = (json['channels'] as List?)?.cast<Map<String, dynamic>>() ??
        const <Map<String, dynamic>>[];
    final map = <String, ChannelEntry>{
      for (final e in list)
        (e['app_channel'] as String): ChannelEntry.fromJson(e),
    };
    final cv = (json['client_versions'] as Map?)?.cast<String, dynamic>() ?? {};
    return ChannelConfig(
      gameId: gameId,
      name: json['name'] as String? ?? (gameId == 'h55' ? '第五人格' : '阴阳师'),
      longGameId: json['long_game_id'] as String?,
      logKey: json['log_key'] as String? ?? '',
      channels: map,
      clientVersions: ClientVersions(
        gv: cv['gv'] as String? ?? '157',
        gvn: cv['gvn'] as String? ?? '1.5.80',
        cv: cv['cv'] as String? ?? 'a1.5.0',
      ),
      official: OfficialGameConfig.fromJson(
        json['official'],
        fallbackJfGameId: gameId,
      ),
    );
  }

  static Future<ChannelConfig> load() async {
    try {
      final catalog = await GameCatalog.load();
      return catalog.defaultGame;
    } catch (_) {
      final raw = await rootBundle.loadString('assets/game_channels_g37.json');
      final json = jsonDecode(raw) as Map<String, dynamic>;
      return ChannelConfig.fromJson({
        ...json,
        'game_id': json['game_id'] ?? 'g37',
        'name': '阴阳师',
      });
    }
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
    this.supportStatus = ChannelSupportStatus.verified,
  });

  final String appChannel;
  final String packageName;
  final String logKey;
  final String? displayName;
  final ChannelSupportStatus supportStatus;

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
      supportStatus: ChannelSupportStatus.fromJson(json['support_status']),
      params: block is Map<String, dynamic>
          ? block
          : (block == null ? const {} : {appChannel: block}),
    );
  }
}
