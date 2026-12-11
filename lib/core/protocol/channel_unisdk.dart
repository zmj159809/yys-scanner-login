import 'dart:convert';

import '../config/channel_config.dart';
import '../crypto/sign.dart';
import '../device/device_profile.dart';
import 'netease_sauth.dart';

/// 渠道服通用的 `uni_sauth` → `confirm_login` 数据构造。
///
/// 每个渠道的 `extra_data` / `extra_unisdk_data` 形状略有差异，但底层的
/// SAUTH_STR / SAUTH_JSON / realname 结构一致。这里把差异收敛成显式开关，
/// 避免七个适配器各抄一遍。
Future<Map<String, Object?>> buildChannelUnisdkData({
  required NeteaseSauth sauth,
  required DeviceProfile device,
  required String gameId,
  required String logKey,
  required String loginChannel,
  required String appChannel,
  required String uid,
  required String session,
  required String sdkVersion,
  required String resultUserId,
  required String resultToken,
  required Map<String, Object?> customData,
  required ClientVersions versions,
  bool base64ResultToken = true,
  String? resultSdkVersion,
  String? extraData,
  String getAccessToken = '1',
  String realname = '{"realname_type": 0, "age": 22}',
  bool includeJsonExtraData = true,
  bool includeJsonGetAccessToken = true,
  bool includeJsonRealname = true,
  bool encodeSauthValues = false,
  Set<String> encodeSauthFields = const {},
  bool plusEncodeSauthValues = true,
  bool customEncodeBody = true,
  Map<String, Object?> topLevelExtras = const {},
}) async {
  final uniBody = NeteaseSauth.buildSauth(
    loginChannel: loginChannel,
    appChannel: appChannel,
    uid: uid,
    session: session,
    gameId: gameId,
    sdkVersion: sdkVersion,
    ip: await sauth.myIp(),
    device: device,
    customData: customData,
  );
  final uniSdkJson = await sauth.uniSauth(
    payload: uniBody,
    gameId: gameId,
    logKey: logKey,
    customEncodeBody: customEncodeBody,
  );

  final jsonData = <String, Object?>{
    if (includeJsonExtraData) 'extra_data': extraData,
    if (includeJsonGetAccessToken) 'get_access_token': getAccessToken,
    'sdk_udid': device.udid,
    if (includeJsonRealname) 'realname': realname,
    ...uniBody,
  };
  final strData = <String, Object?>{
    ...jsonData,
    'username': uniSdkJson['username']?.toString() ?? '',
  };
  final joined = strData.entries
      .map((e) {
        final value = '${e.value ?? ''}';
        final shouldEncode = encodeSauthFields.isEmpty
            ? encodeSauthValues
            : encodeSauthFields.contains(e.key);
        final encoded = !shouldEncode
            ? value
            : plusEncodeSauthValues
            ? Uri.encodeQueryComponent(value)
            : Uri.encodeComponent(value);
        return '${e.key}=$encoded';
      })
      .join('&');

  final res = <String, Object?>{
    'SAUTH_STR': base64.encode(utf8.encode(joined)),
    'SAUTH_JSON': base64.encode(utf8.encode(pyJsonEncode(jsonData))),
  }..addAll(topLevelExtras);

  return {
    'user_id': resultUserId,
    'token': base64ResultToken
        ? base64.encode(utf8.encode(resultToken))
        : resultToken,
    'login_channel': loginChannel,
    'udid': device.udid,
    'app_channel': appChannel,
    'sdk_version': resultSdkVersion ?? sdkVersion,
    'jf_game_id': gameId,
    'pay_channel': loginChannel,
    'extra_data': '',
    'extra_unisdk_data': pyJsonEncode(res),
    'gv': versions.gv,
    'gvn': versions.gvn,
    'cv': versions.cv,
  };
}
