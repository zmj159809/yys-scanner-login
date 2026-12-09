import 'dart:convert';

import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../channel_adapter.dart';

/// 应用宝 QQ 渠道适配器。对齐上游 `qqChannelHandler.py`。
class MyappQqAdapter implements ChannelAdapter {
  static const id = 'myapp_qq';

  MyappQqAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
    required this.ysdk,
  });

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;
  final YsdkQq ysdk;

  @override
  String get adapterId => id;

  /// 关键：与微信共用 `myapp`，不是 `myapp_qq`。
  @override
  String get loginChannel => 'myapp';

  @override
  String get displayName => '应用宝 QQ';

  String get qqAppId => entry.qqAppId ?? (throw StateError('g37 配置缺少 myapp.channel'));

  /// 唯一登录入口：**扫码授权**。用户截屏后用手机 QQ「扫一扫 → 相册」识别，
  /// 全程不必把 QQ 密码输入本 App 的 WebView。账密形态已主动移除。
  ///
  /// 为什么不做「拉起 QQ 客户端一键授权」：那条是原生 openSDK 流程，
  /// QQ 会校验调用方**包名 + 签名**是否与 appid 在 QQ 互联登记的一致。
  /// 本渠道 appid 1105545164 登记的是应用宝/网易的包
  /// （`com.tencent.tmgp.yys.zqb`），不是本 App，冒充既违反条款也不稳定；
  /// 且 openSDK 是闭源 .aar，与本项目 GPLv3 冲突。H5 流程不校验调用方包名，
  /// 这正是上游与本实现都走 WebView 的原因。
  @override
  String? get loginUrl => YsdkQq.oauthUrl(qqAppId);

  /// QQ 的 extra_data：`login_type=2` / `session_type=kp_actoken`。
  /// （微信是 `login_type=8` / `hy_gameid` / `wc_actoken`，勿混用。）
  String extraData(MyappSession s) => pyJsonEncode({
        'login_type': 2,
        'session_id': 'openid',
        'session_type': 'kp_actoken',
        'openid': s.openid,
        'openkey': s.atk,
        'pf': s.pf,
        'pfkey': s.pfKey,
        'zoneid': '1',
      });

  /// 走 uni_sauth 换取 unisdk 数据，产出 confirm_login 所需的 channelData。
  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final ip = await sauth.myIp();
    final extra = extraData(session);
    final uniBody = NeteaseSauth.buildSauth(
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: session.openid,
      session: session.atk,
      gameId: gameId,
      sdkVersion: '2.2.2',
      ip: ip,
      device: device,
      customData: {'get_access_token': '1', 'extra_data': extra},
    );
    final uniSdkJson = await sauth.uniSauth(
      payload: uniBody,
      gameId: gameId,
      logKey: entry.logKey,
    );
    final username = uniSdkJson['username']?.toString() ?? '';
    return {
      'user_id': session.openid,
      'token': session.atk,
      'login_channel': loginChannel,
      'udid': device.udid,
      'app_channel': loginChannel,
      'sdk_version': '2.2.2',
      'jf_game_id': gameId,
      'pay_channel': loginChannel,
      'extra_data': '',
      'extra_unisdk_data': buildExtraUnisdkData(
        uniBody: uniBody,
        extraData: extra,
        username: username,
        udid: device.udid,
      ),
      'gv': versions.gv,
      'gvn': versions.gvn,
      'cv': versions.cv,
    };
  }

  /// 对齐上游 `_build_extra_unisdk_data`。字段顺序需与上游一致。
  static String buildExtraUnisdkData({
    required Map<String, Object?> uniBody,
    required String extraData,
    required String username,
    required String udid,
  }) {
    final realname = pyJsonEncode({'realname_type': 0, 'age': 22});
    final jsonData = <String, Object?>{
      'extra_data': extraData,
      'get_access_token': '1',
      'sdk_udid': udid,
      'realname': realname,
      ...uniBody,
    };
    final strData = <String, Object?>{...jsonData, 'username': username};
    final joined = strData.entries.map((e) => '${e.key}=${e.value ?? ''}').join('&');
    final res = <String, Object?>{
      'SAUTH_STR': base64.encode(utf8.encode(joined)),
      'SAUTH_JSON': base64.encode(utf8.encode(pyJsonEncode(jsonData))),
      'extra_data': extraData,
      'realname': realname,
    };
    return pyJsonEncode(res);
  }

  /// 从 WebView 回调换取会话凭据。
  Future<MyappSession> sessionFromCallback(QqCallback cb) {
    if (cb.isCodeFlow) {
      return ysdk.exchangeCode(
        qqAppId: qqAppId,
        code: cb.code!,
        pf: cb.pf,
        pfkey: cb.pfkey,
      );
    }
    return ysdk.verifyLogin(
      qqAppId: qqAppId,
      accessToken: cb.accessToken!,
      openid: cb.openid!,
      payToken: cb.payToken,
      expiresIn: cb.expiresIn,
    );
  }
}
