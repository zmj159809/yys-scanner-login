import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../protocol/ysdk_qq.dart';

typedef SavedSession = ({
  MyappSession session,
  String? nickname,
  String? customName,
});

/// 账号凭据保管库（按 `gameId` 隔离存储）。
///
/// 底层走 Android Keystore / iOS Keychain（`flutter_secure_storage`），
/// 100% 本地、零中转。**严禁明文落盘或写入日志。**
class AccountVault {
  AccountVault({FlutterSecureStorage? storage})
    : _s =
          storage ??
          // flutter_secure_storage 11.x 的 AndroidOptions 默认已是
          // Keystore 包裹的 RSA-OAEP + AES-GCM，无需再指定旧的
          // encryptedSharedPreferences（该参数已移除）。
          //
          // **resetOnError 必须关掉**：它默认为 true，一旦读取/解密出错
          // （系统升级、Keystore 密钥失效等）就会**静默删除全部凭据**。
          // 对账号保管库来说，宁可报错让用户重登，也不能悄悄清空数据。
          const FlutterSecureStorage(
            aOptions: AndroidOptions(resetOnError: false),
          );

  final FlutterSecureStorage _s;

  static const defaultGameId = 'g37';
  static const _indexKey = 'vault.index';
  static const _legacyMpayDeviceIdKey = 'vault.mpay.device_id';

  static String _mpayDeviceIdKey(String gameId) =>
      'vault.game.$gameId.mpay.device_id';

  static String _channelValueKey(String gameId, String channel, String field) =>
      'vault.game.$gameId.channel.$channel.$field';

  static String _legacyChannelValueKey(String channel, String field) =>
      'vault.channel.$channel.$field';

  static String _sessionKey(String gameId, String adapterId, String openid) =>
      'vault.game.$gameId.$adapterId.$openid';

  static String _legacySessionKey(String adapterId, String openid) =>
      'vault.$adapterId.$openid';

  static String _indexEntry(String gameId, String adapterId, String openid) =>
      'game:$gameId:$adapterId:$openid';

  static ({String gameId, String adapterId, String openid, bool isLegacy})?
  _parseIndexEntry(String raw) {
    if (raw.startsWith('game:')) {
      final rest = raw.substring(5);
      final firstSep = rest.indexOf(':');
      if (firstSep <= 0 || firstSep == rest.length - 1) return null;
      final secondSep = rest.indexOf(':', firstSep + 1);
      if (secondSep <= firstSep + 1 || secondSep == rest.length - 1) {
        return null;
      }
      return (
        gameId: rest.substring(0, firstSep),
        adapterId: rest.substring(firstSep + 1, secondSep),
        openid: rest.substring(secondSep + 1),
        isLegacy: false,
      );
    }
    final separator = raw.indexOf(':');
    if (separator <= 0 || separator == raw.length - 1) return null;
    return (
      gameId: defaultGameId,
      adapterId: raw.substring(0, separator),
      openid: raw.substring(separator + 1),
      isLegacy: true,
    );
  }

  /// 将旧版无 `gameId` 前缀的数据幂等、可重入地迁移到 `g37`。
  ///
  /// - 仅归属 [legacyGameId]（默认 `g37`），绝不污染其它游戏；
  /// - 保留原备注（`customName`）与活跃排序；
  /// - 若目标键已存在，**禁止覆盖合并**，只清理已完成的旧索引引用或跳过。
  Future<void> migrateLegacyDataIfNeeded({
    String legacyGameId = defaultGameId,
  }) async {
    final ids = await _readRawIndex();
    var indexChanged = false;
    final migratedIds = <String>[];
    final seenEntries = <String>{};

    for (final raw in ids) {
      final parsed = _parseIndexEntry(raw);
      if (parsed == null) continue;
      if (!parsed.isLegacy) {
        if (seenEntries.add(raw)) {
          migratedIds.add(raw);
        }
        continue;
      }

      indexChanged = true;
      final newEntry = _indexEntry(
        legacyGameId,
        parsed.adapterId,
        parsed.openid,
      );
      final oldKey = _legacySessionKey(parsed.adapterId, parsed.openid);
      final newKey = _sessionKey(
        legacyGameId,
        parsed.adapterId,
        parsed.openid,
      );

      final existingNew = await _safeRead(newKey);
      if (existingNew == null || existingNew.isEmpty) {
        final legacyRaw = await _safeRead(oldKey);
        if (legacyRaw != null && legacyRaw.isNotEmpty) {
          await _s.write(key: newKey, value: legacyRaw);
          await _s.delete(key: oldKey);
        }
      }

      if (seenEntries.add(newEntry)) {
        migratedIds.add(newEntry);
      }
    }

    if (indexChanged) {
      await _s.write(key: _indexKey, value: jsonEncode(migratedIds));
    }

    await _migrateSingleKeyIfTargetMissing(
      oldKey: _legacyMpayDeviceIdKey,
      newKey: _mpayDeviceIdKey(legacyGameId),
    );
  }

  Future<void> _migrateSingleKeyIfTargetMissing({
    required String oldKey,
    required String newKey,
  }) async {
    final newVal = await _safeRead(newKey);
    if (newVal != null && newVal.isNotEmpty) return;
    final oldVal = await _safeRead(oldKey);
    if (oldVal == null || oldVal.isEmpty) return;
    await _s.write(key: newKey, value: oldVal);
    await _s.delete(key: oldKey);
  }

  Future<String?> _safeRead(String key) async {
    try {
      return await _s.read(key: key);
    } catch (_) {
      return null;
    }
  }

  Future<List<String>> _readRawIndex() async {
    final raw = await _s.read(key: _indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return [];
    }
  }

  /// 读取本机固定的官服 MPay `device_id`（若尚未注册则为 null）。
  Future<String?> loadMpayDeviceId({String gameId = defaultGameId}) async {
    if (gameId == defaultGameId) {
      await _migrateSingleKeyIfTargetMissing(
        oldKey: _legacyMpayDeviceIdKey,
        newKey: _mpayDeviceIdKey(defaultGameId),
      );
    }
    final raw = await _safeRead(_mpayDeviceIdKey(gameId));
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  /// 持久化固定官服 MPay `device_id`。
  Future<void> saveMpayDeviceId(
    String deviceId, {
    String gameId = defaultGameId,
  }) async {
    await _s.write(key: _mpayDeviceIdKey(gameId), value: deviceId);
  }

  /// 读取或生成渠道专用设备标识（按 `gameId` 隔离）。
  ///
  /// 华为/荣耀/4399/OPPO 等渠道要求同一账号在多次登录间复用同一个设备号；
  /// 这些值不是可再生的公开参数，必须和凭据一样写入安全存储。
  Future<String> loadOrCreateChannelValue({
    String gameId = defaultGameId,
    required String channel,
    required String field,
    required String Function() create,
  }) async {
    final key = _channelValueKey(gameId, channel, field);
    if (gameId == defaultGameId) {
      await _migrateSingleKeyIfTargetMissing(
        oldKey: _legacyChannelValueKey(channel, field),
        newKey: key,
      );
    }
    final saved = await _safeRead(key);
    if (saved != null && saved.isNotEmpty) return saved;
    final value = create();
    await _s.write(key: key, value: value);
    return value;
  }

  /// 覆盖写入渠道级固定值（例如 OPPO `guid_uuid` / `vaid`）。
  Future<void> saveChannelValue({
    String gameId = defaultGameId,
    required String channel,
    required String field,
    required String value,
  }) async {
    await _s.write(
      key: _channelValueKey(gameId, channel, field),
      value: value,
    );
  }

  Future<List<String>> listAccountIds() async {
    await migrateLegacyDataIfNeeded();
    return _readRawIndex();
  }

  Future<SavedSession> saveSession({
    String gameId = defaultGameId,
    required String adapterId,
    required MyappSession session,
    String? nickname,
  }) async {
    final ids = await listAccountIds();
    final id = _indexEntry(gameId, adapterId, session.openid);
    // 旧记录若因 Keystore 密钥失效而不可读，只是拿不到 customName，
    // 不能让整次重新登录写入失败。索引读失败仍会抛出，避免静默覆盖索引。
    String? customName;
    try {
      customName = (await loadSession(
        gameId: gameId,
        adapterId: adapterId,
        openid: session.openid,
      ))?.customName;
    } catch (_) {
      customName = null;
    }
    await _s.write(
      key: _sessionKey(gameId, adapterId, session.openid),
      value: jsonEncode({
        ...session.toJson(),
        'nickname': nickname,
        'customName': customName,
      }),
    );
    ids
      ..remove(id)
      ..add(id);
    await _s.write(key: _indexKey, value: jsonEncode(ids));
    return (session: session, nickname: nickname, customName: customName);
  }

  /// 仅更新凭据内容，保留原昵称与自定义名称。
  Future<void> updateSession({
    String gameId = defaultGameId,
    required String adapterId,
    required MyappSession session,
  }) async {
    final existing = await loadSession(
      gameId: gameId,
      adapterId: adapterId,
      openid: session.openid,
    );
    if (existing == null) return;
    await saveSession(
      gameId: gameId,
      adapterId: adapterId,
      session: session,
      nickname: existing.nickname,
    );
  }

  /// 修改本地显示名称。传入空白名称可恢复默认显示。
  Future<SavedSession> setCustomName({
    String gameId = defaultGameId,
    required String adapterId,
    required String openid,
    required String name,
  }) async {
    await migrateLegacyDataIfNeeded();
    final key = _sessionKey(gameId, adapterId, openid);
    final raw = await _s.read(key: key);
    if (raw == null) throw StateError('本地账号记录不存在');
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      json.remove('customName');
    } else {
      json['customName'] = trimmedName;
    }
    final saved = _decodeSession(json);
    await _s.write(key: key, value: jsonEncode(json));
    return saved;
  }

  Future<SavedSession?> loadSession({
    String gameId = defaultGameId,
    required String adapterId,
    required String openid,
  }) async {
    if (gameId == defaultGameId) {
      await _migrateSingleKeyIfTargetMissing(
        oldKey: _legacySessionKey(adapterId, openid),
        newKey: _sessionKey(defaultGameId, adapterId, openid),
      );
    }
    final raw = await _s.read(key: _sessionKey(gameId, adapterId, openid));
    if (raw == null) return null;
    try {
      return _decodeSession(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static SavedSession _decodeSession(Map<String, dynamic> json) => (
    session: MyappSession.fromJson(json),
    nickname: json['nickname'] as String?,
    customName: json['customName'] as String?,
  );

  Future<SavedSession?> loadLatestSession({
    String gameId = defaultGameId,
    required String adapterId,
  }) async => (await loadLatestSessions(
    gameId: gameId,
    adapterIds: [adapterId],
  ))[adapterId];

  /// 按最近保存或激活的顺序返回指定渠道的全部本地账号（当前活跃账号在前）。
  Future<List<SavedSession>> listSessions({
    String gameId = defaultGameId,
    required String adapterId,
  }) async =>
      (await loadAllSessions(
        gameId: gameId,
        adapterIds: [adapterId],
      ))[adapterId] ??
      const [];

  /// 按最近保存或激活的顺序返回指定游戏下各渠道的全部本地账号。
  Future<Map<String, List<SavedSession>>> loadAllSessions({
    String gameId = defaultGameId,
    required Iterable<String> adapterIds,
  }) async {
    final sessions = <String, List<SavedSession>>{
      for (final id in adapterIds) id: <SavedSession>[],
    };
    final seen = <String>{};
    final ids = await listAccountIds();
    for (final id in ids.reversed) {
      if (!seen.add(id)) continue;
      final parsed = _parseIndexEntry(id);
      if (parsed == null || parsed.gameId != gameId) continue;
      final list = sessions[parsed.adapterId];
      if (list == null) continue;
      final saved = await loadSession(
        gameId: gameId,
        adapterId: parsed.adapterId,
        openid: parsed.openid,
      );
      if (saved != null) {
        list.add(saved);
      }
    }
    return sessions;
  }

  /// 返回指定游戏下最近一次使用的渠道 ID。
  Future<String?> latestAdapterForGame({
    required String gameId,
    required Iterable<String> adapterIds,
  }) async {
    final allowed = adapterIds.toSet();
    final ids = await listAccountIds();
    for (final id in ids.reversed) {
      final parsed = _parseIndexEntry(id);
      if (parsed == null || parsed.gameId != gameId) continue;
      if (!allowed.contains(parsed.adapterId)) continue;
      final saved = await loadSession(
        gameId: gameId,
        adapterId: parsed.adapterId,
        openid: parsed.openid,
      );
      if (saved != null) return parsed.adapterId;
    }
    return null;
  }

  /// 将指定账号置为该游戏与渠道当前活跃账号（幂等，跨重启持久化）。
  Future<void> setActiveAccount({
    String gameId = defaultGameId,
    required String adapterId,
    required String openid,
  }) async {
    final ids = await listAccountIds();
    final id = _indexEntry(gameId, adapterId, openid);
    if (!ids.contains(id)) {
      final saved = await loadSession(
        gameId: gameId,
        adapterId: adapterId,
        openid: openid,
      );
      if (saved == null) return;
    }
    if (ids.isNotEmpty &&
        ids.last == id &&
        ids.where((entry) => entry == id).length == 1) {
      return;
    }
    ids
      ..removeWhere((entry) => entry == id)
      ..add(id);
    await _s.write(key: _indexKey, value: jsonEncode(ids));
  }

  /// 按最近保存的顺序返回各渠道的最新本地账号。
  Future<Map<String, SavedSession>> loadLatestSessions({
    String gameId = defaultGameId,
    required Iterable<String> adapterIds,
  }) async {
    final remaining = adapterIds.toSet();
    final sessions = <String, SavedSession>{};
    final ids = await listAccountIds();
    for (final id in ids.reversed) {
      if (remaining.isEmpty) break;
      final parsed = _parseIndexEntry(id);
      if (parsed == null ||
          parsed.gameId != gameId ||
          !remaining.contains(parsed.adapterId)) {
        continue;
      }
      final saved = await loadSession(
        gameId: gameId,
        adapterId: parsed.adapterId,
        openid: parsed.openid,
      );
      if (saved != null) {
        sessions[parsed.adapterId] = saved;
        remaining.remove(parsed.adapterId);
      }
    }
    return sessions;
  }

  /// 仅删除本地记录。
  ///
  /// **警告**：删本地记录**不会**让服务端凭据失效。要真正止损必须去渠道侧
  /// 取消授权 / 踢设备（见 settings 安全指引与 IMPLEMENTATION_PLAN §5）。
  Future<void> delete({
    String gameId = defaultGameId,
    required String adapterId,
    required String openid,
  }) async {
    final ids = await listAccountIds();
    await _s.delete(key: _sessionKey(gameId, adapterId, openid));
    final id = _indexEntry(gameId, adapterId, openid);
    ids.remove(id);
    await _s.write(key: _indexKey, value: jsonEncode(ids));
  }
}
