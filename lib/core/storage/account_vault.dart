import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../protocol/ysdk_qq.dart';

typedef SavedSession = ({
  MyappSession session,
  String? nickname,
  String? customName,
});

/// 账号凭据保管库。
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

  static const _indexKey = 'vault.index';
  static const _mpayDeviceIdKey = 'vault.mpay.device_id';
  static String _sessionKey(String adapterId, String openid) =>
      'vault.$adapterId.$openid';

  static ({String adapterId, String openid})? _parseIndexEntry(String raw) {
    final separator = raw.indexOf(':');
    if (separator <= 0 || separator == raw.length - 1) return null;
    return (
      adapterId: raw.substring(0, separator),
      openid: raw.substring(separator + 1),
    );
  }

  /// 读取本机固定的官服 MPay `device_id`（若尚未注册则为 null）。
  Future<String?> loadMpayDeviceId() async {
    final String? raw;
    try {
      raw = await _s.read(key: _mpayDeviceIdKey);
    } catch (_) {
      // Keystore/Keychain 读取失败时按未注册处理，让登录流程重新注册设备。
      return null;
    }
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  /// 持久化固定官服 MPay `device_id`。
  Future<void> saveMpayDeviceId(String deviceId) async {
    await _s.write(key: _mpayDeviceIdKey, value: deviceId);
  }

  /// 读取或生成渠道专用设备标识。
  ///
  /// 华为/荣耀/4399/OPPO 等渠道要求同一账号在多次登录间复用同一个设备号；
  /// 这些值不是可再生的公开参数，必须和凭据一样写入安全存储。
  Future<String> loadOrCreateChannelValue({
    required String channel,
    required String field,
    required String Function() create,
  }) async {
    final key = 'vault.channel.$channel.$field';
    try {
      final saved = await _s.read(key: key);
      if (saved != null && saved.isNotEmpty) return saved;
    } catch (_) {
      // Keystore 暂时不可读时仍允许生成新值，登录成功后会覆盖写入。
    }
    final value = create();
    await _s.write(key: key, value: value);
    return value;
  }

  /// 覆盖写入渠道级固定值（例如 OPPO `guid_uuid` / `vaid`）。
  Future<void> saveChannelValue({
    required String channel,
    required String field,
    required String value,
  }) async {
    await _s.write(key: 'vault.channel.$channel.$field', value: value);
  }

  Future<List<String>> listAccountIds() async {
    final raw = await _s.read(key: _indexKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return [];
    }
  }

  Future<SavedSession> saveSession({
    required String adapterId,
    required MyappSession session,
    String? nickname,
  }) async {
    final id = '$adapterId:${session.openid}';
    // 旧记录若因 Keystore 密钥失效而不可读，只是拿不到 customName，
    // 不能让整次重新登录写入失败。索引读失败仍会抛出，避免静默覆盖索引。
    String? customName;
    try {
      customName = (await loadSession(
        adapterId: adapterId,
        openid: session.openid,
      ))?.customName;
    } catch (_) {
      customName = null;
    }
    await _s.write(
      key: _sessionKey(adapterId, session.openid),
      value: jsonEncode({
        ...session.toJson(),
        'nickname': nickname,
        'customName': customName,
      }),
    );
    final ids = (await listAccountIds())
      ..remove(id)
      ..add(id);
    await _s.write(key: _indexKey, value: jsonEncode(ids));
    return (session: session, nickname: nickname, customName: customName);
  }

  /// 仅更新凭据内容，保留原昵称与自定义名称。
  Future<void> updateSession({
    required String adapterId,
    required MyappSession session,
  }) async {
    final existing = await loadSession(
      adapterId: adapterId,
      openid: session.openid,
    );
    if (existing == null) return;
    await saveSession(
      adapterId: adapterId,
      session: session,
      nickname: existing.nickname,
    );
  }

  /// 修改本地显示名称。传入空白名称可恢复默认显示。
  Future<SavedSession> setCustomName({
    required String adapterId,
    required String openid,
    required String name,
  }) async {
    final key = _sessionKey(adapterId, openid);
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
    required String adapterId,
    required String openid,
  }) async {
    final raw = await _s.read(key: _sessionKey(adapterId, openid));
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

  Future<SavedSession?> loadLatestSession({required String adapterId}) async =>
      (await loadLatestSessions(adapterIds: [adapterId]))[adapterId];

  /// 按最近保存或激活的顺序返回指定渠道的全部本地账号（当前活跃账号在前）。
  Future<List<SavedSession>> listSessions({required String adapterId}) async =>
      (await loadAllSessions(adapterIds: [adapterId]))[adapterId] ?? const [];

  /// 按最近保存或激活的顺序返回各渠道的全部本地账号。
  Future<Map<String, List<SavedSession>>> loadAllSessions({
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
      if (parsed == null) continue;
      final list = sessions[parsed.adapterId];
      if (list == null) continue;
      final saved = await loadSession(
        adapterId: parsed.adapterId,
        openid: parsed.openid,
      );
      if (saved != null) {
        list.add(saved);
      }
    }
    return sessions;
  }

  /// 将指定账号置为该渠道当前活跃账号（幂等，跨重启持久化）。
  Future<void> setActiveAccount({
    required String adapterId,
    required String openid,
  }) async {
    final id = '$adapterId:$openid';
    final ids = await listAccountIds();
    if (!ids.contains(id)) {
      final saved = await loadSession(adapterId: adapterId, openid: openid);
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
    required Iterable<String> adapterIds,
  }) async {
    final remaining = adapterIds.toSet();
    final sessions = <String, SavedSession>{};
    final ids = await listAccountIds();
    for (final id in ids.reversed) {
      if (remaining.isEmpty) break;
      final parsed = _parseIndexEntry(id);
      if (parsed == null || !remaining.contains(parsed.adapterId)) continue;
      final saved = await loadSession(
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
    required String adapterId,
    required String openid,
  }) async {
    await _s.delete(key: _sessionKey(adapterId, openid));
    final id = '$adapterId:$openid';
    final ids = (await listAccountIds())..remove(id);
    await _s.write(key: _indexKey, value: jsonEncode(ids));
  }
}
