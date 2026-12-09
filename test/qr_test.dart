import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/protocol/netease_qr.dart';

void main() {
  group('NeteaseQr.parse', () {
    test('标准形态：明文 URL + 纯数字 uuid', () {
      final r = NeteaseQr.parse(
        'https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=1234567890',
      );
      expect(r.strictMatch, isTrue);
      expect(r.uuid, '1234567890');
      expect(r.usable, isTrue);
      expect(r.host, 'service.mkey.163.com');
    });

    test('二维码不含 game_id 属预期（由 scan 响应提供）', () {
      final r = NeteaseQr.parse(
        'https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=1234567890',
      );
      expect(r.raw.contains('game_id'), isFalse);
    });

    test('首尾空白应被容忍', () {
      final r = NeteaseQr.parse(
        '  https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=1234567890\n',
      );
      expect(r.strictMatch, isTrue);
      expect(r.uuid, '1234567890');
    });

    test('异常 host 必须标记为非标准，但仍尝试提取', () {
      final r = NeteaseQr.parse(
        'https://evil.example.com/mpay/api/qrcode/scan?uuid=1234567890',
      );
      expect(r.strictMatch, isFalse);
      expect(r.uuid, '1234567890');
    });

    test('非 URL 形态回退到 uuid= 提取', () {
      final r = NeteaseQr.parse('uuid=9876543210');
      expect(r.strictMatch, isFalse);
      expect(r.uuid, '9876543210');
    });

    test('完全无关内容不应可用', () {
      final r = NeteaseQr.parse('https://example.com/hello');
      expect(r.usable, isFalse);
    });
  });
}
