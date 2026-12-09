import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/crypto/sign.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';

void main() {
  group('YsdkQq.oauthUrl', () {
    test('包含拦截点 redirect_uri 与 response_type=code', () {
      final u = YsdkQq.oauthUrl('1105545164');
      expect(u, contains('client_id=1105545164'));
      expect(u, contains('redirect_uri=auth://tauth.qq.com/'));
      expect(u, contains('response_type=code'));
    });
  });

  group('YsdkQq.parseCallback', () {
    test('code flow: auth://tauth.qq.com/?code=', () {
      final c = YsdkQq.parseCallback('auth://tauth.qq.com/?code=ABC123&pf=p&pfkey=k');
      expect(c, isNotNull);
      expect(c!.isCodeFlow, isTrue);
      expect(c.code, 'ABC123');
      expect(c.pf, 'p');
      expect(c.pfkey, 'k');
    });

    test('implicit flow: 参数在 fragment 而非 query', () {
      final c = YsdkQq.parseCallback(
        'https://imgcache.qq.com/open/connect/widget/mobile/login/proxy.htm'
        '#access_token=ATK&openid=OID&pay_token=PTK&expires_in=7200',
      );
      expect(c, isNotNull);
      expect(c!.isCodeFlow, isFalse);
      expect(c.accessToken, 'ATK');
      expect(c.openid, 'OID');
      expect(c.payToken, 'PTK');
      expect(c.expiresIn, 7200);
    });

    test('implicit flow 缺 openid 时不认', () {
      final c = YsdkQq.parseCallback(
        'https://imgcache.qq.com/open/connect/widget/mobile/login/proxy.htm'
        '#access_token=ATK',
      );
      expect(c, isNull);
    });

    test('无关 URL 返回 null', () {
      expect(YsdkQq.parseCallback('https://openmobile.qq.com/oauth2.0/m_authorize'), isNull);
      expect(YsdkQq.parseCallback('auth://other.qq.com/?code=X'), isNull);
    });
  });

  group('YsdkQq.ysdkSig', () {
    test('md5(ts + magic)，32 位小写 hex', () {
      final s = YsdkQq.ysdkSig('1700000000000');
      expect(s.length, 32);
      expect(s, md5Hex('1700000000000${YsdkQq.sigMagic}'));
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(s), isTrue);
    });
  });

  group('QQCodeLogin 签名原文格式', () {
    test('六段式 POST\\npath\\njson\\nysdk\\nts\\nbody', () {
      const ts = '1700000000';
      final body = pyJsonEncode({'appID': '1105545164', 'loginCode': 'C'});
      final signStr = 'POST\n/cmd/QQCodeLogin\njson\nysdk\n$ts\n$body';
      expect(signStr.split('\n').length, 6);
      expect(signStr.split('\n')[0], 'POST');
      expect(signStr.split('\n')[1], '/cmd/QQCodeLogin');
      expect(signStr.split('\n')[2], 'json');
      expect(signStr.split('\n')[3], 'ysdk');
      expect(signStr.split('\n')[4], ts);
      expect(body, '{"appID": "1105545164", "loginCode": "C"}');
    });
  });

  group('MyappSession', () {
    test('TTL 过期判定', () {
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(
        MyappSession(atk: 'a', openid: 'o', atkExpire: 3600, issuedAt: now).isValid,
        isTrue,
      );
      expect(
        MyappSession(atk: 'a', openid: 'o', atkExpire: 10, issuedAt: now - 100).isValid,
        isFalse,
      );
    });

    test('toJson/fromJson 往返', () {
      final s = MyappSession(
        atk: 'a', openid: 'o', atkExpire: 5184000, issuedAt: 1700000000,
        payToken: 'p', rtk: 'r', pf: 'pf', pfKey: 'k',
      );
      final back = MyappSession.fromJson(s.toJson().cast<String, dynamic>());
      expect(back.atk, s.atk);
      expect(back.openid, s.openid);
      expect(back.atkExpire, s.atkExpire);
      expect(back.pfKey, s.pfKey);
      expect(back.rtk, s.rtk);
    });
  });
}
