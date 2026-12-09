import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/channels/impl/myapp_qq_adapter.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';
import 'package:yys_scanner_login/core/protocol/netease_sauth.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';

void main() {
  const entry = ChannelEntry(
    appChannel: 'myapp',
    packageName: 'com.tencent.tmgp.yys.zqb',
    logKey: '67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf',
    displayName: '应用宝（微信）',
    params: {'wx_appid': 'wx29b9e58996008b84', 'channel': '1105545164'},
  );
  const device = DeviceProfile(udid: 'ff6030012b3b7523');

  MyappQqAdapter makeAdapter() {
    final dio = Http.create();
    return MyappQqAdapter(
      entry: entry,
      device: device,
      sauth: NeteaseSauth(dio),
      ysdk: YsdkQq(dio),
    );
  }

  const session = MyappSession(
    atk: 'ATK_VALUE',
    openid: 'OPENID_VALUE',
    atkExpire: 5184000,
    issuedAt: 1700000000,
    pf: 'PF_VALUE',
    pfKey: 'PFKEY_VALUE',
  );

  group('渠道标识', () {
    test('adapterId 是 myapp_qq，但 loginChannel 必须是 myapp', () {
      final a = makeAdapter();
      expect(a.adapterId, 'myapp_qq');
      expect(a.loginChannel, 'myapp');
    });

    test('qqAppId 取自 g37 配置的 myapp.channel', () {
      expect(makeAdapter().qqAppId, '1105545164');
    });
  });

  group('extraData（QQ 专属）', () {
    test('login_type=2 / session_id=openid / session_type=kp_actoken', () {
      final s = makeAdapter().extraData(session);
      final j = jsonDecode(s) as Map<String, dynamic>;
      expect(j['login_type'], 2);
      expect(j['session_id'], 'openid');
      expect(j['session_type'], 'kp_actoken');
      expect(j['openid'], 'OPENID_VALUE');
      expect(j['openkey'], 'ATK_VALUE');
      expect(j['pf'], 'PF_VALUE');
      expect(j['pfkey'], 'PFKEY_VALUE');
      expect(j['zoneid'], '1');
    });

    test('不得误用微信的 login_type=8 / wc_actoken', () {
      final s = makeAdapter().extraData(session);
      expect(s.contains('wc_actoken'), isFalse);
      expect(s.contains('hy_gameid'), isFalse);
    });
  });

  group('buildExtraUnisdkData', () {
    final uniBody = <String, Object?>{
      'gameid': 'g37',
      'login_channel': 'myapp',
      'sdkuid': 'OPENID_VALUE',
      'sessionid': 'ATK_VALUE',
    };
    final extra = makeAdapter().extraData(session);
    final out = MyappQqAdapter.buildExtraUnisdkData(
      uniBody: uniBody,
      extraData: extra,
      username: 'USER_NAME',
      udid: device.udid,
    );
    final res = jsonDecode(out) as Map<String, dynamic>;

    test('四个字段齐全且顺序与上游一致', () {
      expect(res.keys.toList(), ['SAUTH_STR', 'SAUTH_JSON', 'extra_data', 'realname']);
    });

    test('SAUTH_STR = base64(k=v&...)，username 追加在最后', () {
      final decoded = utf8.decode(base64.decode(res['SAUTH_STR'] as String));
      expect(decoded.startsWith('extra_data='), isTrue);
      expect(decoded.endsWith('&username=USER_NAME'), isTrue);
      expect(decoded.contains('sdkuid=OPENID_VALUE'), isTrue);
      expect(decoded.contains('sessionid=ATK_VALUE'), isTrue);
    });

    test('SAUTH_JSON = base64(json)，含 sdk_udid 且不含 username', () {
      final decoded = utf8.decode(base64.decode(res['SAUTH_JSON'] as String));
      final j = jsonDecode(decoded) as Map<String, dynamic>;
      expect(j['sdk_udid'], device.udid);
      expect(j['get_access_token'], '1');
      expect(j.containsKey('username'), isFalse);
      expect(j['gameid'], 'g37');
      // 上游 json_data 的前四个字段顺序
      expect(j.keys.take(4).toList(),
          ['extra_data', 'get_access_token', 'sdk_udid', 'realname']);
    });

    test('realname 为 realname_type=0 / age=22', () {
      final j = jsonDecode(res['realname'] as String) as Map<String, dynamic>;
      expect(j['realname_type'], 0);
      expect(j['age'], 22);
    });
  });
}
