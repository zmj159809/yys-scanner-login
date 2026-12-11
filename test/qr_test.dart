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

    test('第三方域名即使带 uuid 也不能被当成登录码', () {
      final r = NeteaseQr.parse(
        'https://evil.example.com/mpay/api/qrcode/scan?uuid=1234567890',
      );
      expect(r.strictMatch, isFalse);
      expect(r.uuid, isNull);
      expect(r.usable, isFalse);
    });

    test('纯文本 uuid= 不能单独作为登录码', () {
      final r = NeteaseQr.parse('uuid=9876543210');
      expect(r.strictMatch, isFalse);
      expect(r.uuid, isNull);
      expect(r.usable, isFalse);
    });

    test('网易官方域名但格式变化时仍可提取，但必须标记为非标准', () {
      final r = NeteaseQr.parse(
        'https://service.mkey.163.com/mpay/api/qrcode/scan'
        '?uuid=1234567890&from=pc',
      );
      expect(r.strictMatch, isFalse);
      expect(r.uuid, '1234567890');
      expect(r.usable, isTrue);
    });

    test('完全无关内容不应可用', () {
      final r = NeteaseQr.parse('https://example.com/hello');
      expect(r.usable, isFalse);
    });

    test('QrScanInfo 从 scan 响应提取游戏与生成端信息', () {
      final info = QrScanInfo.fromJson({
        'qrcode_info': {
          'game': {
            'game_alias': 'g37',
            'name': '阴阳师',
            'qrcode_channel_name': '桌面模拟器',
            'id': 'aecflsysdmaaaag3-g-g37',
          },
        },
      });
      expect(info.gameName, '阴阳师');
      expect(info.gameAlias, 'g37');
      expect(info.qrcodeChannelName, '桌面模拟器');
      expect(info.gameId, 'aecflsysdmaaaag3-g-g37');
    });
  });
}
