import 'dart:math';

import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/xiaomi_login.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../../core/storage/account_vault.dart';
import '../channel_adapter.dart';

/// 小米渠道适配器。
///
/// ⚠️ 小米渠道已于 2026-12 停服：首页入口、云端配置与接线均已移除，
/// 本文件仅作协议存档，不再被 `home_page.dart` 引用。
class XiaomiAdapter implements ChannelAdapter {
  XiaomiAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.login,
    required this.xiaomiDevice,
  });

  static const id = 'xiaomi_app';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final XiaomiLogin login;
  final XiaomiDevice xiaomiDevice;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? '小米账号';

  @override
  String? get loginUrl => null;

  String get appId =>
      entry.params['xiaomi_app']?.toString() ??
      (throw StateError('缺少小米 appId'));

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    var appAccountId = session.extra['appAccountId']?.toString() ?? '';
    var gameSession = session.extra['gameSession']?.toString() ?? '';
    final storedDevice = (session.extra['device'] as Map?)
        ?.cast<String, dynamic>();
    final oauth = XiaomiOAuth(
      uuid: session.openid,
      st: session.atk,
      nick: '',
      device: storedDevice == null
          ? xiaomiDevice
          : XiaomiDevice(
              imei: storedDevice['imei']?.toString() ?? xiaomiDevice.imei,
              imeiMd5:
                  storedDevice['imeiMd5']?.toString() ?? xiaomiDevice.imeiMd5,
              ua: storedDevice['ua']?.toString() ?? xiaomiDevice.ua,
            ),
    );
    ProtocolException? refreshError;
    try {
      // 上游每次取 unisdk 数据都会重新换游戏 session；它也短命。
      final game = await login.gameSession(oauth: oauth, appId: appId);
      appAccountId = game.appAccountId;
      gameSession = game.session;
    } on ProtocolException catch (e) {
      // 网络/服务端临时失败时保留登录时缓存的 session 兜底。
      if (appAccountId.isEmpty || gameSession.isEmpty) rethrow;
      refreshError = e;
    } catch (_) {
      if (appAccountId.isEmpty || gameSession.isEmpty) rethrow;
    }
    if (appAccountId.isEmpty || gameSession.isEmpty) {
      throw ProtocolException('xiaomi', '本地凭据缺少游戏 session，请重新登录');
    }
    final extra = pyJsonEncode({'adv_channel': '0', 'adid': '0'});
    const realname = '{"realname_type": 0, "age": 18}';
    try {
      return await buildChannelUnisdkData(
        sauth: sauth,
        device: device,
        gameId: gameId,
        logKey: entry.logKey,
        loginChannel: loginChannel,
        appChannel: loginChannel,
        uid: appAccountId,
        session: gameSession,
        sdkVersion: '3.3.0.7',
        resultUserId: session.openid,
        resultToken: gameSession,
        resultSdkVersion: '3.0.5.002',
        customData: const {},
        extraData: extra,
        realname: realname,
        customEncodeBody: false,
        versions: versions,
        topLevelExtras: {
          'extra_data': extra,
          'realname': realname,
          'get_access_token': '1',
        },
      );
    } on ProtocolException catch (e) {
      // 缓存 session 被网易拒绝时（如 uni_sauth 返回 "user unactivated"），
      // 只看到这条状态无法判断是"小米账号未激活"还是"session 已失效"，
      // 这里把失败前是否发生过 session 刷新失败一并带出，避免无从排查。
      if (refreshError == null || e.stage != 'uni_sauth') rethrow;
      throw ProtocolException(
        'xiaomi_unisdk',
        '小米 session 刷新失败，回退缓存 session 换票也被网易拒绝'
            '（${e.message} / 刷新失败: ${refreshError.message}）。'
            '请先确认该小米账号能在小米渠道官方客户端正常登录阴阳师，'
            '若可以，请重新登录本 App 的小米账号后再扫码。',
        code: e.code,
        subcode: e.subcode,
        raw: e.raw,
      );
    }
  }
}

String _randomHex(int length) {
  final rng = Random.secure();
  const chars = '0123456789abcdef';
  return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
}

Future<XiaomiDevice> createXiaomiDevice({
  required AccountVault vault,
  required DeviceProfile device,
}) async {
  final imei = await vault.loadOrCreateChannelValue(
    channel: XiaomiAdapter.id,
    field: 'imei',
    create: () => _randomHex(16),
  );
  final shortImei = imei.substring(0, 8);
  final md5 = md5Hex(shortImei);
  final ua =
      'Xiaomi|${device.deviceModel}|${device.osVer}_stable_31|V417IR release-keys|64|${device.deviceModel}';
  return XiaomiDevice(imei: shortImei, imeiMd5: md5, ua: ua);
}
