import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// udid 来源。
enum DeviceIdSource {
  /// 设备固有的 ANDROID_ID —— **卸载重装不变**（签名密钥不变的前提下）。
  androidId,

  /// 回退：本机生成并持久化的随机值。重装若被清数据会变。
  generated,
}

/// 设备指纹。
///
/// 防风控基线（IMPLEMENTATION_PLAN §5）：udid 必须固定、`is_emulator`/`is_root` 恒为 0。
///
/// **优先使用设备固有的 `Settings.Secure.ANDROID_ID`**（免权限），它按
/// 「设备 + 用户 + 签名密钥」派生，不随卸载重装改变，因此每次安装都得到同一个 udid。
/// 仅在拿不到有效值时才回退到持久化随机值。
///
/// 已知边界：
/// * IMEI / `Build.SERIAL` 在 Android 10+ 需系统级 `READ_PRIVILEGED_PHONE_STATE`，
///   普通应用读不到，故不采用；
/// * ANDROID_ID 在**恢复出厂设置**或**更换签名密钥**（如 debug→release）后会变；
/// * 少数老 ROM 会给所有设备返回同一个坏值，需剔除。
class DeviceProfile {
  const DeviceProfile({
    required this.udid,
    this.source = DeviceIdSource.generated,
    this.deviceModel = 'M2102K1AC',
    this.osName = 'android',
    this.osVer = '12',
    this.buildId = 'V417IR',
    this.resolution = '1080*2400',
    this.appVer = '157',
    this.imei = '',
    this.countryCode = 'CN',
    this.oaid = '',
  });

  static const defaultDeviceModel = 'M2102K1AC';
  static const defaultOsVer = '12';
  static const defaultBuildId = 'V417IR';
  static const defaultResolution = '1080*2400';

  final String udid;
  final DeviceIdSource source;
  final String deviceModel;
  final String osName;
  final String osVer;
  final String buildId;
  final String resolution;
  final String appVer;
  final String imei;
  final String countryCode;
  final String oaid;

  String get dalvikUserAgent =>
      'Dalvik/2.1.0 (Linux; U; Android $osVer; $deviceModel Build/$buildId)';

  String get mobileWebUserAgent =>
      'Mozilla/5.0 (Linux; Android $osVer; $deviceModel) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  static const _channel = MethodChannel('yys/device');
  static const _kUdid = 'device_profile.udid';

  /// 部分老 ROM 对所有设备返回的重复/占位值，必须剔除。
  static const _badIds = {
    '9774d56d682e549c',
    '0000000000000000',
    'ffffffffffffffff',
    'unknown',
    'null',
  };

  /// 校验并归一化 ANDROID_ID 为 16 位小写 hex（与上游 udid 形状一致）。
  ///
  /// 长度不是 16 时用 md5 派生，保证**确定性**——同一设备永远得到同一结果。
  /// 返回 null 表示不可用，调用方应回退。
  static String? normalizeAndroidId(String? raw) {
    if (raw == null) return null;
    final s = raw.trim().toLowerCase();
    if (s.isEmpty || _badIds.contains(s)) return null;
    if (!RegExp(r'^[0-9a-f]{8,64}$').hasMatch(s)) return null;
    if (s.length == 16) return s;
    return md5.convert(utf8.encode(s)).toString().substring(0, 16);
  }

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

  static String _pickNonEmpty(Object? raw, String fallback) {
    final s = raw?.toString().trim();
    return (s != null && s.isNotEmpty) ? s : fallback;
  }

  static Future<DeviceProfile> loadOrCreate() async {
    String? rawAndroidId;
    var deviceModel = defaultDeviceModel;
    var osVer = defaultOsVer;
    var buildId = defaultBuildId;
    var resolution = defaultResolution;

    // 1) 优先一次读取完整真机信息（免权限）：ANDROID_ID + 机型/系统版本/Build/分辨率。
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('deviceInfo');
      if (info != null) {
        rawAndroidId = info['androidId']?.toString();
        deviceModel = _pickNonEmpty(info['deviceModel'], defaultDeviceModel);
        osVer = _pickNonEmpty(info['osVer'], defaultOsVer);
        buildId = _pickNonEmpty(info['buildId'], defaultBuildId);
        resolution = _pickNonEmpty(info['resolution'], defaultResolution);
      }
    } catch (_) {
      // 兼容旧原生实现 / 非 Android 平台：回退到仅读 androidId。
      try {
        rawAndroidId = await _channel.invokeMethod<String>('androidId');
      } catch (_) {
        // 非 Android 平台 / channel 不可用：走回退。
      }
    }

    final fixed = normalizeAndroidId(rawAndroidId);
    if (fixed != null) {
      assert(() {
        debugPrint(
          '[device] udid=$fixed source=android_id '
          'model=$deviceModel os=$osVer build=$buildId res=$resolution',
        );
        return true;
      }());
      return DeviceProfile(
        udid: fixed,
        source: DeviceIdSource.androidId,
        deviceModel: deviceModel,
        osVer: osVer,
        buildId: buildId,
        resolution: resolution,
      );
    }

    // 2) 回退：生成一次 udid 并持久化，同时保留已读到的真机硬件信息。
    final prefs = await SharedPreferences.getInstance();
    var udid = prefs.getString(_kUdid);
    if (udid == null || udid.length != 16) {
      udid = _randomHex(16);
      await prefs.setString(_kUdid, udid);
    }
    return DeviceProfile(
      udid: udid,
      source: DeviceIdSource.generated,
      deviceModel: deviceModel,
      osVer: osVer,
      buildId: buildId,
      resolution: resolution,
    );
  }

  static String _randomHex(int n) {
    const chars = '0123456789abcdef';
    final rng = Random.secure();
    return String.fromCharCodes(
      Iterable.generate(n, (_) => chars.codeUnitAt(rng.nextInt(chars.length))),
    );
  }
}
