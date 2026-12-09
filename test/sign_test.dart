import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/crypto/sign.dart';

/// 黄金向量取自 `tools/g37_probe.py selftest`（已对网易线上服务实测通过），
/// 用于证明 Dart 移植与 Python 参考实现逐字节等价。
void main() {
  const logKey = '67NZ2Sw4p_QHNoSi1XTm7fJSb0-fpQVf';
  const url = 'https://mgbsdk.matrix.netease.com/g37/sdk/uni_sauth';

  group('signSource', () {
    test('剥离 scheme 与 host，只保留 path', () {
      expect(signSource('POST', url, '{"a":1}'), 'POST/g37/sdk/uni_sauth{"a":1}');
    });

    test('method 大写化且保留 query', () {
      expect(
        signSource('get', 'https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=x', ''),
        'GET/mpay/api/qrcode/scan?uuid=x',
      );
    });
  });

  group('calcSign 黄金向量', () {
    test('与 Python 参考实现一致', () {
      const body = '{"gameid":"g37","login_channel":"huawei"}';
      expect(
        calcSign(url: url, method: 'POST', body: body, key: logKey),
        'ecdbf79a84c28906cdd43e8e22700d1f8327f8ea894f6157cc4826897d8c01af',
      );
    });

    test('对 body 敏感（多一个空格签名必须完全不同）', () {
      const body = '{"gameid":"g37","login_channel":"huawei"}';
      expect(
        calcSign(url: url, method: 'POST', body: body, key: logKey),
        isNot(calcSign(url: url, method: 'POST', body: '$body ', key: logKey)),
      );
    });
  });

  group('pyJsonEncode / customEncode', () {
    test('使用 Python 默认分隔符（", " 与 ": "）', () {
      expect(pyJsonEncode({'a': 1, 'b': 'x'}), '{"a": 1, "b": "x"}');
    });

    test('CustomEncoder 把 / 转义为 \\/', () {
      final payload = {'aim_info': '{"tzid":"Asia/Shanghai"}', 'n': 1};
      expect(
        customEncode(payload),
        r'{"aim_info": "{\"tzid\":\"Asia\/Shanghai\"}", "n": 1}',
      );
    });

    test('转义后的 body 签名与 Python 黄金向量一致', () {
      final payload = {'aim_info': '{"tzid":"Asia/Shanghai"}', 'n': 1};
      final body = customEncode(payload);
      expect(
        calcSign(url: url, method: 'POST', body: body, key: logKey),
        '8390c1f34187476412b2dea2b129985d2556b3f09f8a19742a7cedc5c93db03b',
      );
    });

    test('bool / null / 嵌套 List', () {
      expect(pyJsonEncode({'a': true, 'b': null, 'c': [1, 2]}),
          '{"a": true, "b": null, "c": [1, 2]}');
    });
  });

  group('hmacSha256Base64', () {
    test('输出标准 base64（长度 44，以 = 结尾）', () {
      final d = hmacSha256Base64(key: 'yyb@cloud_game:CQ8FA#', message: 'hello');
      expect(d.length, 44);
      expect(d.endsWith('='), isTrue);
    });
  });
}
