import 'dart:convert';

import 'package:flutter/services.dart';

import '../../core/config/channel_config.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/netease_mpay_official.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../../core/storage/account_vault.dart';
import '../channel_adapter.dart';

/// 官服（网易通行证）渠道适配器。
///
/// 采用「网易大神 URL Scheme 预授权 + 明文 MPay 扫码确认」链路
/// （详见 `docs/PROTOCOL_g37.md` §6）。
class OfficialNeteaseAdapter implements ChannelAdapter {
  OfficialNeteaseAdapter({
    required this.device,
    required this.mpay,
    required this.vault,
  });

  static const id = 'netease_official';

  /// 官服 token 长期有效，本地设置 365 天检查周期。
  static const sessionTtlSeconds = 365 * 86400;

  static const _channel = MethodChannel('yys/device');

  final DeviceProfile device;
  final NeteaseMpayOfficial mpay;
  final AccountVault vault;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => mpay.gameConfig.pkgChannel;

  String get gameId => mpay.gameConfig.jfGameId;

  @override
  String get displayName => '官方服';

  @override
  String? get loginUrl => null;

  /// 获取或首次注册并持久化本机固定 `mpayDeviceId`。
  Future<String> ensureDeviceId() async {
    final existing = await vault.loadMpayDeviceId(gameId: gameId);
    if (existing != null && existing.isNotEmpty) return existing;
    final info = await mpay.registerDevice(device);
    await vault.saveMpayDeviceId(info.deviceId, gameId: gameId);
    return info.deviceId;
  }

  /// 申请预授权码并构造拉起网易大神的 URI。
  ///
  /// 若本地复用的 `mpayDeviceId` 在预授权阶段被服务端拒绝，自动重新注册一次设备并重试。
  Future<({String deviceId, String accessToken, Uri authUri})>
  prepareDashenAuth() async {
    final cached = await vault.loadMpayDeviceId(gameId: gameId);
    var deviceId = cached ?? await ensureDeviceId();
    String accessToken;
    try {
      accessToken = await mpay.requestPreauthToken(
        device: device,
        deviceId: deviceId,
      );
    } on ProtocolException {
      if (cached == null || cached.isEmpty) rethrow;
      final refreshed = await mpay.registerDevice(device);
      await vault.saveMpayDeviceId(refreshed.deviceId, gameId: gameId);
      deviceId = refreshed.deviceId;
      accessToken = await mpay.requestPreauthToken(
        device: device,
        deviceId: deviceId,
      );
    }
    return (
      deviceId: deviceId,
      accessToken: accessToken,
      authUri: mpay.buildDashenAuthUri(accessToken),
    );
  }

  /// 通过 Android `ACTION_VIEW` 拉起正版网易大神 App。
  ///
  /// 返回 false 表示未安装网易大神（或无应用可处理该 Scheme）。
  Future<bool> launchDashen(Uri authUri) async {
    try {
      final ok = await _channel.invokeMethod<bool>('launchUri', {
        'uri': authUri.toString(),
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// 用户在网易大神点确认后，换取官服长期 `token` 并封装为通用 [MyappSession]。
  ///
  /// 字段映射：
  /// - `openid`: 官服 `user.id`
  /// - `atk`: 官服持久 `user.token`（`1-...`）
  /// - `payToken`: 官服 `ext_access_token`
  /// - `pf`: 与该 token 强绑定的 `deviceId`
  Future<({MyappSession session, String? nickname, OfficialUserSession user})>
  completeLogin({required String deviceId, required String accessToken}) async {
    final user = await mpay.exchangeUrsToken(
      device: device,
      deviceId: deviceId,
      accessToken: accessToken,
    );
    final session = MyappSession(
      atk: user.token,
      openid: user.userId,
      payToken: user.extAccessToken,
      pf: user.deviceId,
      pfKey: id,
      atkExpire: sessionTtlSeconds,
      issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
    );
    return (session: session, nickname: user.displayUsername, user: user);
  }

  /// 官服无需调用 `uni_sauth`，直接返回本地构造的 `confirm_login` 字段。
  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final extToken = (session.payToken ?? '').isNotEmpty
        ? session.payToken!
        : (NeteaseMpayOfficial.extractExtTokenFromMpayToken(session.atk) ?? '');
    return {
      ...mpay.buildCommonParams(device),
      'scene': '',
      'device_id': session.pf,
      'login_channel': loginChannel,
      'token': session.atk,
      'udid': device.udid,
      'pay_channel': loginChannel,
      'extra_unisdk_data': jsonEncode({'EXT_ACCESS_TOKEN': extToken}),
      'is_remember': '0',
    };
  }

  /// 仅执行 `qrcode/scan`，用于在确认弹窗中先展示游戏与生成端信息。
  Future<Map<String, dynamic>> scanQr(String uuid) =>
      mpay.scan(device: device, uuid: uuid);

  /// 在已核对过 `qrcode/scan` 结果后执行 `confirm_login`。
  Future<Map<String, dynamic>> confirmScanned({
    required String uuid,
    required MyappSession session,
    void Function(String stage)? onStage,
  }) async {
    final deviceId = session.pf.isNotEmpty
        ? session.pf
        : (await vault.loadMpayDeviceId(gameId: gameId) ?? '');
    if (deviceId.isEmpty) {
      throw ProtocolException('confirm_login', '缺少官服设备 ID，请重新授权登录');
    }
    final extToken = (session.payToken ?? '').isNotEmpty
        ? session.payToken!
        : (NeteaseMpayOfficial.extractExtTokenFromMpayToken(session.atk) ?? '');
    if (extToken.isEmpty) {
      throw ProtocolException('confirm_login', '官服凭据缺少 EXT_ACCESS_TOKEN，请重新登录');
    }

    onStage?.call('确认登录 (confirm_login)...');
    return mpay.confirmLogin(
      device: device,
      uuid: uuid,
      deviceId: deviceId,
      token: session.atk,
      extAccessToken: extToken,
    );
  }

  /// 官服专属 `qrcode/scan` + `confirm_login` 完整执行。
  Future<Map<String, dynamic>> scanAndConfirm({
    required String uuid,
    required MyappSession session,
    required void Function(String stage) onStage,
  }) async {
    onStage('扫码 (qrcode/scan)...');
    final scanned = await scanQr(uuid);
    final game = (scanned['qrcode_info'] as Map?)?['game'] as Map?;
    final alias = game?['game_alias']?.toString();
    if (alias == null) {
      throw ProtocolException('qrcode/scan', '服务端未返回游戏信息，无法确认二维码来源');
    }
    if (alias != gameId) {
      throw ProtocolException('qrcode/scan', '二维码属于其它游戏: $alias');
    }

    return confirmScanned(uuid: uuid, session: session, onStage: onStage);
  }
}
