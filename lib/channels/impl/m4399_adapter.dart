import '../../core/config/channel_config.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/m4399_login.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../channel_adapter.dart';

class M4399Adapter implements ChannelAdapter {
  M4399Adapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.login,
    required this.udid,
  });

  static const id = '4399com';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final M4399Login login;
  final String udid;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? '4399账号';

  @override
  String? get loginUrl => null;

  String get gameKey =>
      entry.params['app_key']?.toString() ??
      (throw StateError('缺少 4399 app_key'));
  String get sdkVersion =>
      entry.params['sdk_ver']?.toString() ??
      (throw StateError('缺少 4399 sdk_ver'));

  M4399Device get oauthDevice => M4399Device(
    gameKey: gameKey,
    bid: entry.packageName,
    canal: id,
    sdkVersion: sdkVersion,
    udid: udid,
  );

  Future<M4399Credential> ensureCredential(MyappSession session) async {
    final accessToken = session.extra['accessToken']?.toString() ?? '';
    if (accessToken.isNotEmpty && session.atk.isNotEmpty) {
      return M4399Credential(
        uid: session.openid,
        state: session.atk,
        accessToken: accessToken,
        nick: '',
        raw: const {},
      );
    }
    final rt = session.extra['refreshToken']?.toString() ?? '';
    final byToken = await login.refreshByToken(
      device: oauthDevice,
      uid: session.openid,
      refreshToken: rt,
    );
    if (byToken != null) return byToken;
    final byState = await login.refreshByState(
      device: oauthDevice,
      state: session.atk,
    );
    if (byState != null) return byState;
    throw ProtocolException('m4399_refresh', '4399 凭据已失效，请重新登录');
  }

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final credential = await ensureCredential(session);
    const realname = '{"realname_type": 0, "age": 22}';
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: credential.uid,
      session: credential.state,
      sdkVersion: sdkVersion,
      resultUserId: credential.uid,
      resultToken: credential.accessToken,
      customData: const {},
      realname: realname,
      versions: versions,
      topLevelExtras: {'realname': realname},
    );
  }
}
