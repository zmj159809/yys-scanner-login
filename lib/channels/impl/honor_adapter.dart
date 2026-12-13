import 'dart:math';

import '../../core/config/channel_config.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/honor_login.dart';

import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../../core/storage/account_vault.dart';
import '../channel_adapter.dart';

class HonorAdapter implements ChannelAdapter {
  HonorAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.login,
  });

  static const id = 'honor_sdk';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final HonorLogin login;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? '荣耀账号';

  @override
  String? get loginUrl => null;

  String get sdkVersion => entry.params['sdk_ver']?.toString() ?? '2.0.14.301';

  Future<HonorUnionToken> ensureUnionToken(MyappSession session) async {
    final openId =
        session.extra['unionTokenOpenId']?.toString() ?? session.openid;
    final token = session.extra['unionToken']?.toString() ?? session.atk;
    try {
      return await login.configLogin(
        entry: entry,
        token: HonorUnionToken(openId: openId, token: token, displayName: ''),
      );
    } catch (_) {
      final serviceToken = session.extra['serviceToken']?.toString() ?? '';
      if (serviceToken.isEmpty) rethrow;
      final account = HonorAccount(
        serviceToken: serviceToken,
        siteId: session.extra['siteId']?.toString() ?? '1',
        deviceId: session.extra['deviceId']?.toString() ?? login.deviceId,
        userId: session.extra['accountUserId']?.toString() ?? '',
        nickName: session.extra['displayName']?.toString() ?? '',
      );
      final code = await login.authorizationCode(account, entry);
      return login.gameCenterLogin(oauthCode: code, entry: entry);
    }
  }

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final token = await ensureUnionToken(session);
    const realname = '{"realname_type": 0, "duration": 0}';
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: token.openId,
      session: token.token,
      sdkVersion: sdkVersion,
      resultUserId: token.openId,
      resultToken: token.token,
      customData: {'realname': realname},
      realname: realname,
      includeJsonExtraData: false,
      includeJsonGetAccessToken: false,
      encodeSauthValues: true,
      customEncodeBody: false,
      versions: versions,
      topLevelExtras: {'realname': realname},
    );
  }
}

String newHonorDeviceId() {
  final rng = Random.secure();
  const hex = '0123456789abcdef';
  final raw = List.generate(32, (_) => hex[rng.nextInt(hex.length)]).join();
  return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-'
      '${raw.substring(12, 16)}-${raw.substring(16, 20)}-${raw.substring(20)}';
}

Future<HonorLogin> createHonorLogin({
  required NeteaseSauth sauth,
  required AccountVault vault,
  String gameId = AccountVault.defaultGameId,
}) async {
  final deviceId = await vault.loadOrCreateChannelValue(
    gameId: gameId,
    channel: HonorAdapter.id,
    field: 'device_id',
    create: newHonorDeviceId,
  );
  return HonorLogin(sauth.dio, deviceId: deviceId);
}
