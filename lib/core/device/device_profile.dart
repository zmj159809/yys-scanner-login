import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// 持久化设备指纹。
///
/// 防风控基线（见 IMPLEMENTATION_PLAN §5）：
/// * udid **首次生成后永久固定**，不得每次随机；
/// * `is_emulator` / `is_root` 恒为 0。
class DeviceProfile {
  const DeviceProfile({
    required this.udid,
    this.deviceModel = 'M2102K1AC',
    this.osName = 'android',
    this.osVer = '12',
    this.appVer = '157',
    this.imei = '',
    this.countryCode = 'CN',
    this.oaid = '',
  });

  final String udid;
  final String deviceModel;
  final String osName;
  final String osVer;
  final String appVer;
  final String imei;
  final String countryCode;
  final String oaid;

  static const _kUdid = 'device_profile.udid';

  /// 对应上游 `sdklog` 字段的内容（会被序列化成字符串塞进 SAUTH）。
  Map<String, Object?> toSdkLog() => {
        'device_model': deviceModel,
        'os_name': osName,
        'os_ver': osVer,
        'udid': udid,
        'app_ver': appVer,
        'imei': imei,
        'country_code': countryCode,
        'is_emulator': 0,
        'is_root': 0,
        'oaid': oaid,
      };

  static Future<DeviceProfile> loadOrCreate() async {
    final prefs = await SharedPreferences.getInstance();
    var udid = prefs.getString(_kUdid);
    if (udid == null || udid.length != 16) {
      udid = _randomHex(16);
      await prefs.setString(_kUdid, udid);
    }
    return DeviceProfile(udid: udid);
  }

  static String _randomHex(int n) {
    const chars = '0123456789abcdef';
    final rng = Random.secure();
    return String.fromCharCodes(
      Iterable.generate(n, (_) => chars.codeUnitAt(rng.nextInt(chars.length))),
    );
  }
}
