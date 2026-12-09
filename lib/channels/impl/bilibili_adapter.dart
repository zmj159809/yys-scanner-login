import 'dart:convert';

import '../../core/config/channel_config.dart';
import '../../core/crypto/sign.dart';
import '../../core/device/device_profile.dart';
import '../../core/protocol/netease_sauth.dart';
import '../../core/protocol/ysdk_qq.dart';
import '../channel_adapter.dart';

class BilibiliAdapter implements ChannelAdapter {
  BilibiliAdapter({
    required this.entry,
    required this.device,
    required this.sauth,
  });

  static const id = 'bilibili_sdk';

  final ChannelEntry entry;
  final DeviceProfile device;
  final NeteaseSauth sauth;

  String get biliGameId =>
      entry.bilibiliGameId ?? (throw StateError('g37 配置缺少 bili_game_id'));

  String get biliAppKey =>
      entry.bilibiliAppKey ?? (throw StateError('g37 配置缺少 app_key'));

  String get sdkVersion =>
      entry.bilibiliSdkVersion ?? (throw StateError('g37 配置缺少 sdk_ver'));

  @override
  String get adapterId => id;

  @override
  String get loginChannel => id;

  @override
  String get displayName => entry.displayName ?? '哔哩哔哩';

  @override
  String? get loginUrl => null;

  @override
  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  }) async {
    final ip = await sauth.myIp();
    final uniBody = NeteaseSauth.buildSauth(
      loginChannel: loginChannel,
      appChannel: loginChannel,
      uid: session.openid,
      session: session.atk,
      gameId: gameId,
      sdkVersion: sdkVersion,
      ip: ip,
      device: device,
    );
    final uniSdkJson = await sauth.uniSauth(
      payload: uniBody,
      gameId: gameId,
      logKey: entry.logKey,
    );
    final realname = pyJsonEncode({'realname_type': 0, 'age': 22});
    final jsonData = <String, Object?>{
      'extra_data': null,
      'get_access_token': '1',
      'sdk_udid': device.udid,
      'realname': realname,
      ...uniBody,
    };
    final strData = <String, Object?>{
      ...jsonData,
      'username': uniSdkJson['username']?.toString() ?? '',
    };
    final joined = strData.entries.map((e) => '${e.key}=${e.value ?? ''}').join('&');
    final extraUnisdk = pyJsonEncode({
      'SAUTH_STR': base64.encode(utf8.encode(joined)),
      'SAUTH_JSON': base64.encode(utf8.encode(pyJsonEncode(jsonData))),
      'realname': realname,
    });
    return {
      'user_id': session.openid,
      'token': base64.encode(utf8.encode(session.atk)),
      'login_channel': loginChannel,
      'udid': device.udid,
      'app_channel': loginChannel,
      'sdk_version': sdkVersion,
      'jf_game_id': gameId,
      'pay_channel': loginChannel,
      'extra_data': '',
      'extra_unisdk_data': extraUnisdk,
      'gv': versions.gv,
      'gvn': versions.gvn,
      'cv': versions.cv,
    };
  }
}
