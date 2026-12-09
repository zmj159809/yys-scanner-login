import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';

void main() {
  group('normalizeAndroidId', () {
    test('16 位 hex 原样采用（大小写归一）', () {
      expect(DeviceProfile.normalizeAndroidId('1865296D0CBB43D7'), '1865296d0cbb43d7');
      expect(DeviceProfile.normalizeAndroidId('c40dc9ed2ad29953'), 'c40dc9ed2ad29953');
    });

    test('非 16 位时 md5 派生，且必须确定性（同输入永远同输出）', () {
      final a = DeviceProfile.normalizeAndroidId('abcdef0123456789abcdef');
      final b = DeviceProfile.normalizeAndroidId('abcdef0123456789abcdef');
      expect(a, isNotNull);
      expect(a!.length, 16);
      expect(a, b);
      expect(RegExp(r'^[0-9a-f]{16}$').hasMatch(a), isTrue);
    });

    test('剔除已知坏值 / 占位值', () {
      for (final bad in [
        '9774d56d682e549c', // 老 ROM 对所有设备返回同一个值
        '0000000000000000',
        'ffffffffffffffff',
        'unknown',
        'null',
        '',
        '   ',
      ]) {
        expect(DeviceProfile.normalizeAndroidId(bad), isNull, reason: '应剔除: $bad');
      }
    });

    test('null / 非 hex / 过短一律回退', () {
      expect(DeviceProfile.normalizeAndroidId(null), isNull);
      expect(DeviceProfile.normalizeAndroidId('zzzzzzzzzzzzzzzz'), isNull);
      expect(DeviceProfile.normalizeAndroidId('abc'), isNull);
    });

    test('首尾空白容忍', () {
      expect(DeviceProfile.normalizeAndroidId('  1865296d0cbb43d7\n'), '1865296d0cbb43d7');
    });
  });

  group('toSdkLog 防风控基线', () {
    test('is_emulator / is_root 恒为 0，udid 透传', () {
      const p = DeviceProfile(udid: '1865296d0cbb43d7', source: DeviceIdSource.androidId);
      final log = p.toSdkLog();
      expect(log['is_emulator'], 0);
      expect(log['is_root'], 0);
      expect(log['udid'], '1865296d0cbb43d7');
    });
  });
}
