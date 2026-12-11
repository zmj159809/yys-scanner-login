import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../channel_adapter.dart';

/// 应用宝微信。与 QQ 共用 `loginChannel = myapp`，extra_data 不同。
class WechatAdapter implements ChannelAdapter {
  WechatAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
  });

  static const id = 'myapp_wechat';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;

  String get wxAppId =>
      entry.wxAppId ?? (throw StateError('g37 配置缺少 myapp.wx_appid'));

  String get offerId =>
      entry.qqAppId ?? (throw StateError('g37 配置缺少 myapp.channel'));

  @override
  String get adapterId => id;

  @override
  String get loginChannel => 'myapp';

  @override
  String get displayName => '应用宝微信';

  @override
  String? get loginUrl => null;

  String extraData(MyappSession s) => pyJsonEncode({
    'login_type': 8,
    'session_id': 'hy_gameid',
    'session_type': 'wc_actoken',
    'openid': s.openid,
    'openkey': s.atk,
    'pf': s.pf,
    'pfkey': s.pfKey,
    'zoneid': '1',
  });

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final extra = extraData(session);
    const realname = '{"realname_type": 0, "age": 22}';
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: session.openid,
      session: session.atk,
      sdkVersion: '2.2.2',
      resultUserId: session.openid,
      resultToken: session.atk,
      base64ResultToken: false,
      customData: {'get_access_token': '1', 'extra_data': extra},
      extraData: extra,
      realname: realname,
      versions: versions,
      topLevelExtras: {'extra_data': extra, 'realname': realname},
    );
  }
}
