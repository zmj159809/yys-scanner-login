import '../../core/config/channel_config.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/vivo_login.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../channel_adapter.dart';

class VivoAdapter implements ChannelAdapter {
  VivoAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    VivoLogin? login,
  }) : login = login ?? VivoLogin(sauth.dio);

  static const id = 'nearme_vivo';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final VivoLogin login;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? 'vivo账号';

  @override
  String? get loginUrl => null;

  String get gamePackage =>
      entry.params['nearme_vivo']?.toString() ?? entry.packageName;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    var openToken = session.atk;
    final cookieHeader = session.extra['cookieHeader']?.toString() ?? '';
    if (cookieHeader.isNotEmpty) {
      try {
        // openToken 短命；每次扫码前用已保存 Cookie 重新换一次。
        openToken = await login.openSubAccount(
          cookieHeader: cookieHeader,
          gamePackage: gamePackage,
          subOpenId: session.openid,
        );
      } catch (_) {
        // 刷新失败时保留登录时拿到的 token，由 confirm_login 返回真实错误。
      }
    }
    if (openToken.isEmpty) {
      throw ProtocolException('vivo', '本地凭据缺少 openToken，请重新登录');
    }
    const realname = '{"realname_type": 0, "age": 22}';
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: session.openid,
      session: openToken,
      sdkVersion: '4.7.2.0',
      resultUserId: session.openid,
      resultToken: openToken,
      customData: {'realname': realname},
      realname: realname,
      versions: versions,
      topLevelExtras: {'realname': realname},
    );
  }
}
