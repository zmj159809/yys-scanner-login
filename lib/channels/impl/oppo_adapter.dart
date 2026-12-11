import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/channel_unisdk.dart';
import '../../core/protocol/http.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/oppo_login.dart';
import '../../core/protocol/oppo_open_account.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../../core/storage/account_vault.dart';
import '../../core/util/json_value.dart';
import '../channel_adapter.dart';

/// OPPO / HeyTap 渠道。
///
/// 网页登录只负责拿回 `loginResp`；游戏 ticket 由 OpenAccount + GameSDK
/// 在每次扫码前重新签发，因此本地保存的是可刷新的父账号凭据。
class OppoAdapter implements ChannelAdapter {
  OppoAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.login,
    required this.vault,
  });

  static const id = 'oppo';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final OppoLogin login;
  final AccountVault vault;

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? 'OPPO账号';

  @override
  String? get loginUrl => null;

  String get gamePackage =>
      entry.params['oppo']?.toString().trim().isNotEmpty == true
      ? entry.params['oppo']!.toString()
      : entry.packageName;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final stored = OppoSessionData.fromSession(session);
    final issued = await login.issueTicket(
      loginResp: stored.loginResp,
      state: stored.openAccount,
      accountId: session.openid,
      deviceId: stored.deviceId.isNotEmpty
          ? stored.deviceId
          : stored.openAccount.deviceId,
    );

    // 刷新可能轮换 secondaryTokenMap / deviceId，尽力写回 Keystore。
    // 即使旧记录是只读 Map 或 Keystore 暂时不可写，也不能阻断本次扫码。
    try {
      session.extra['loginResp'] = stored.loginResp;
      session.extra['oppoOpenAccount'] = issued.state.toJson();
      session.extra['deviceId'] = issued.state.deviceId;
      session.extra['sdkVersion'] = '6070105';
      session.extra['age'] = issued.age;
      session.extra['chosenAccount'] = issued.account.toJson();
      await vault.updateSession(adapterId: id, session: session);
    } catch (_) {
      // 本次仍使用已签发 ticket；下次扫码再尝试刷新并持久化。
    }

    final extraData = pyJsonEncode({'adv_channel': '0', 'adid': '0'});
    final realname = pyJsonEncode({'realname_type': 0, 'age': issued.age});
    return buildChannelUnisdkData(
      sauth: sauth,
      device: device,
      gameId: gameId,
      logKey: entry.logKey,
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: issued.account.accountId,
      session: issued.ticket,
      sdkVersion: stored.sdkVersion,
      resultUserId: issued.account.accountId,
      resultToken: issued.ticket,
      customData: {
        'get_access_token': '1',
        'extra_data': extraData,
        'realname': realname,
      },
      extraData: extraData,
      getAccessToken: '1',
      realname: realname,
      encodeSauthValues: true,
      encodeSauthFields: const {'sessionid'},
      plusEncodeSauthValues: false,
      customEncodeBody: true,
      versions: versions,
    );
  }
}

class OppoSessionData {
  const OppoSessionData({
    required this.loginResp,
    required this.openAccount,
    required this.deviceId,
    required this.sdkVersion,
    required this.age,
  });

  final Map<String, dynamic> loginResp;
  final OppoOpenAccountState openAccount;
  final String deviceId;
  final String sdkVersion;
  final int age;

  factory OppoSessionData.fromSession(MyappSession session) {
    final extra = session.extra;
    final loginResp = (extra['loginResp'] as Map?)?.cast<String, dynamic>();
    if (loginResp == null) {
      throw ProtocolException('oppo', '本地 OPPO 凭据缺少 loginResp，请重新登录');
    }
    final open = (extra['oppoOpenAccount'] as Map?)?.cast<String, dynamic>();
    return OppoSessionData(
      loginResp: loginResp,
      openAccount: open == null
          ? const OppoOpenAccountState()
          : OppoOpenAccountState.fromJson(open),
      deviceId: extra['deviceId']?.toString() ?? '',
      sdkVersion: extra['sdkVersion']?.toString() ?? '6070105',
      age: asInt(extra['age']) ?? 0,
    );
  }
}
