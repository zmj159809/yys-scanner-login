import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/http.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('yys/device');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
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

  group('loadOrCreate 真机信息读取与回退', () {
    test('优先从 deviceInfo 通道读取真实机型/系统/Build/分辨率与 UA', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'deviceInfo') {
              return {
                'androidId': 'A1B2C3D4E5F60708',
                'deviceModel': '23116PN5BC',
                'osVer': '14',
                'buildId': 'UKQ1.230804.001',
                'resolution': '1200*2670',
              };
            }
            return null;
          });

      final profile = await DeviceProfile.loadOrCreate();
      expect(profile.udid, 'a1b2c3d4e5f60708');
      expect(profile.source, DeviceIdSource.androidId);
      expect(profile.deviceModel, '23116PN5BC');
      expect(profile.osVer, '14');
      expect(profile.buildId, 'UKQ1.230804.001');
      expect(profile.resolution, '1200*2670');
      expect(
        profile.dalvikUserAgent,
        'Dalvik/2.1.0 (Linux; U; Android 14; 23116PN5BC Build/UKQ1.230804.001)',
      );
      expect(
        profile.mobileWebUserAgent,
        'Mozilla/5.0 (Linux; Android 14; 23116PN5BC) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      );

      final dio = Http.create(device: profile);
      expect(dio.options.headers['User-Agent'], profile.dalvikUserAgent);
    });

    test('deviceInfo 缺失字段或不可用时回退到 androidId 与默认值', () async {
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'deviceInfo') {
              throw MissingPluginException('deviceInfo not implemented');
            }
            if (call.method == 'androidId') {
              return 'c40dc9ed2ad29953';
            }
            return null;
          });

      final profile = await DeviceProfile.loadOrCreate();
      expect(profile.udid, 'c40dc9ed2ad29953');
      expect(profile.source, DeviceIdSource.androidId);
      expect(profile.deviceModel, DeviceProfile.defaultDeviceModel);
      expect(profile.osVer, DeviceProfile.defaultOsVer);
      expect(profile.buildId, DeviceProfile.defaultBuildId);
      expect(profile.resolution, DeviceProfile.defaultResolution);
    });
  });
}
