import 'dart:math';

import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/huawei_login.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../../core/storage/account_vault.dart';
import '../channel_adapter.dart';

class HuaweiAdapter implements ChannelAdapter {
  HuaweiAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.login,
  });

  static const id = 'huawei';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final HuaweiLogin login;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? '华为账号';

  @override
  String? get loginUrl => null;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final serviceToken = session.extra['serviceToken']?.toString() ?? '';
    if (serviceToken.isEmpty) {
      throw ProtocolException('huawei', '本地凭据缺少 serviceToken，请重新登录');
    }
    final game = await login.ensureGameSession(
      serviceToken: serviceToken,
      entry: entry,
      preferredAccountId: session.extra['accountId']?.toString(),
    );
    final extraData = pyJsonEncode({
      'playerLevel': game.playerLevel,
      'sdk_info': {
        'transtition_version': 1,
        'openId': game.openId,
        'accessToken': game.accessToken,
      },
    });
    const realname = '{"realname_type": 0, "duration": 0}';
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: game.playerId,
      session: game.gameAuthSign,
      // 已在 g37 线上确认白名单接受 6.8.0.300；上游示例同样使用该值。
      sdkVersion: '6.8.0.300',
      resultUserId: game.playerId,
      resultToken: game.gameAuthSign,
      customData: {
        'anonymous': '',
        'get_access_token': '0',
        'extra_data': extraData,
        'timestamp': game.timestamp,
        'realname': realname,
      },
      extraData: extraData,
      getAccessToken: '0',
      realname: realname,
      encodeSauthValues: true,
      plusEncodeSauthValues: false,
      customEncodeBody: false,
      versions: versions,
      topLevelExtras: {
        'anonymous': '',
        'get_access_token': '0',
        'extra_data': extraData,
        'timestamp': game.timestamp,
        'realname': realname,
      },
    );
  }
}

String _randomHex(int length) {
  final rng = Random.secure();
  const chars = '0123456789abcdef';
  return List.generate(length, (_) => chars[rng.nextInt(chars.length)]).join();
}

String _uuidFromHex(String hex) =>
    '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
    '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';

Future<HuaweiLogin> createHuaweiLogin({
  required NeteaseSauth sauth,
  required DeviceProfile device,
  required AccountVault vault,
  String gameId = AccountVault.defaultGameId,
}) async {
  final uuid = _uuidFromHex(
    await vault.loadOrCreateChannelValue(
      gameId: gameId,
      channel: HuaweiAdapter.id,
      field: 'device_uuid',
      create: () => _randomHex(32),
    ),
  );
  final deviceId = await vault.loadOrCreateChannelValue(
    gameId: gameId,
    channel: HuaweiAdapter.id,
    field: 'device_id',
    create: () => _randomHex(64),
  );
  return HuaweiLogin(
    sauth.dio,
    device: HuaweiDevice(
      uuid: uuid,
      deviceId: deviceId,
      brand: 'HUAWEI',
      manufacturer: 'HUAWEI',
      phoneType: device.deviceModel,
      androidVersion: device.osVer,
      romVersion: 'V417IR release-keys',
    ),
  );
}
