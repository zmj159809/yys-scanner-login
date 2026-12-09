import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/util/json_value.dart';

void main() {
  group('asInt 宽松数值读取', () {
    test('int 原样返回', () {
      expect(asInt(0), 0);
      expect(asInt(1424), 1424);
    });

    // 真机回归：YSDK 把 ret/expiresIn 返回成字符串，硬转会抛类型转换异常。
    test('字符串数字必须能读出来', () {
      expect(asInt('0'), 0);
      expect(asInt('5184000'), 5184000);
      expect(asInt(' 7200 '), 7200);
    });

    test('double 与字符串小数截断为 int', () {
      expect(asInt(7200.9), 7200);
      expect(asInt('7200.9'), 7200);
    });

    test('null / 空串 / 非数值返回 null，不抛异常', () {
      expect(asInt(null), isNull);
      expect(asInt(''), isNull);
      expect(asInt('  '), isNull);
      expect(asInt('abc'), isNull);
      expect(asInt(<String, dynamic>{}), isNull);
      expect(asInt(<dynamic>[]), isNull);
    });

    test('bool 映射为 0/1', () {
      expect(asInt(true), 1);
      expect(asInt(false), 0);
    });
  });
}
