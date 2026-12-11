import 'dart:convert';

/// OPPO / HeyTap 网页登录与 GameSDK 的固定协议参数。
///
/// 参数基线来自上游 `KKeygen/idv-login`（GPLv3）的
/// `channelHandler/oppoLogin/consts.py`。网页登录 mock 与
/// OpenAccount / GameSDK 必须使用同一套画像，以免指纹前后不一致。
class OppoNativeConsts {
  OppoNativeConsts._();

  static const pkgAccountSdk = 'com.oplus.account.open.sdk';
  static const pkgHost = 'com.heytap.htms';
  static const appVersion = 2012701;
  static const appVersionStr = '2012701';
  static const bizk = '3cd48b0c781835478b0a1783a9eff0c9';
  static const appId = '31288517';
  static const pkgNameSign = '00e7ec6745698936072925f64fc2a3e8';
  static const bizAppKey = 'cd73441423364d90a6ac6fe2bc727542';
  static const startUrl = 'https://muc.heytap.com/account-external-sdk/login';
  static const openAccountBaseUrl = 'https://uc-client-cn.heytapmobi.com/';
  static const verifyBaseUrl = 'https://client-uc.heytapmobi.com/';

  static const webviewUa =
      'Mozilla/5.0 (Linux; Android 12.0.0; MI=8 Build/V417IR; wv) '
      'AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/101.0.4951.61 '
      'Safari/537.36 DayNight/0 ColorOSVersion/ language/zh languageTag/zh-CN '
      'locale/zh_CN timeZone/Asia/Shanghai model/MI appPackageName/com.heytap.htms '
      'appVersion/2012701 foldMode/ largeScreen/false displayWidth/1600 displayHeight/864 '
      'realScreenWidth/1600 realScreenHeight/900 navHeight/72 isThird/1 X-BusinessSystem/other '
      'hardwareType/Mobile isMagicWindow/0 isTalkBackState/0 JSBridge/2 ClientType/UserCenter '
      'usercenter/2.1.27_efe796d_250819_outgoing_dom_f91d222_250808 WebFitMethod/1 switchHost/1 '
      'localstorageEncrypt/1 deepThemeColor/rgba(0,189,19,1.0) themeColor/rgba(0,189,19,1.0) '
      'isPanel/0 regionCode/CN Business/account';

  static const model = 'MI';
  static const brand = 'Xiaomi';
  static const osVersion = '12.0.0';
  static const androidVersion = '31';
  static const romBuildDisplay = 'V417IR release-keys';
  static const timeZone = 'Asia/Shanghai';
  static const locale = 'zh_CN';
  static const language = 'zh';
  static const languageTag = 'zh-CN';
  static const country = 'CN';
  static const screenWidth = 1600;
  static const screenHeight = 900;
  static const screenDpi = 240;
  static const cpuId =
      'fp asimd aes pmull sha1 sha2 crc32 atomics,'
      'ARMv8 processor rev 1 (aarch64),8,placeholder,null';
  static const cpuType = 'arm64-v8a,armeabi-v7a,armeabi';
  static const buildId = '1.0.0.0';
  static const hwName = 'Xiaomi';
  static const rpName = 'dipper';
  static const sysOsVersion = 'V10.0.11.0';
  static const secVersion = '2018-10-01';
  static const bootloaderVersion = 'unknown';

  static const device = <String, Object?>{
    'wd': screenWidth,
    'ht': screenHeight,
    'devicetype': 'Mobile',
    'screenDpi': screenDpi,
    'cpuId': cpuId,
    'cpuType': cpuType,
    'btName': 'NOP',
    'batteryStatus': 'charging',
    'batteryPresent': true,
    'batteryHealth': 2,
    'otherSdkVersion': '1.1.0',
  };

  static Map<String, Object?> buildClientContext({
    required String guid,
    required String deviceId,
  }) => <String, Object?>{
    'ColorOsVersion': '0',
    'GUID': guid,
    'appVersion': 0,
    'buzRegion': '',
    'deviceId': guid,
    'deviceRegion': country,
    'fromPackageName': pkgHost,
    'isHTExp': false,
    'language': language,
    'languageTag': languageTag,
    'locale': locale,
    'model': model,
    'openId': guid,
    'packagename': pkgHost,
    'payApkVersionCode': 0,
    'romBuildDisplay': romBuildDisplay,
    'timeZone': timeZone,
  };

  static Map<String, Object?> buildSdkConfig({
    required String deviceId,
    int nowMs = 0,
    int uptimeMs = 0,
  }) {
    final effectiveNow = nowMs > 0
        ? nowMs
        : DateTime.now().millisecondsSinceEpoch;
    return {
      'bizk': bizk,
      'brand': 'other',
      'business': pkgHost,
      'country': country,
      'envInfo': buildEnvInfo(
        appId: appId,
        deviceId: deviceId,
        envParam: buildEnvParam(nowMs: effectiveNow, uptimeMs: uptimeMs),
        pkgName: pkgAccountSdk,
        pkgNameSign: pkgNameSign,
      ),
    };
  }

  static Map<String, Object?> rawXApp({required String deviceId}) => {
    'ucVersion': 0,
    'ucPackage': '',
    'acVersion': 200202,
    'acPackage': pkgAccountSdk,
    'payVersion': 0,
    'appPackage': pkgHost,
    'deviceId': deviceId,
    'appVersion': appVersion,
    'instantVersion': '',
    'hostPackage': pkgHost,
    'hostVersion': appVersion,
    'fromHT': 'true',
    'overseaClient': 'false',
    'foldMode': '',
  };

  static Map<String, Object?> rawXContext() => {
    'country': country,
    'maskRegion': country,
    'timeZone': timeZone,
    'locale': locale,
  };

  static Map<String, Object?> rawXSdk() => {
    'sdkName': 'UCBasic',
    'sdkBuildTime': '2024-01-16 14:58:22',
    'sdkVersionName': '2.0.8',
    'headerRevisedVersion': 1,
  };

  static Map<String, Object?> rawXSys({required String guidUuid}) => {
    'romVersion': '0',
    'osVersion': osVersion,
    'androidVersion': androidVersion,
    'osVersionCode': androidVersion,
    'osBuildTime': 1752315442000,
    'uid': '0',
    'utype': 'P',
    'betaEnv': false,
    'rpname': rpName,
    'rotaver': '0',
    'guid': '$pkgHost$guidUuid',
  };

  static Map<String, Object?> rawXSystem() => {
    'uid': '0',
    'usn': '',
    'utype': 'P',
    'rpname': rpName,
    'rotaver': '0',
  };

  static Map<String, Object?> rawXDeviceInfo() => {
    'model': model,
    'ht': screenHeight,
    'wd': screenWidth,
    'brand': brand,
    'hardwareType': 'Mobile',
    'nfc': false,
    'lsd': false,
  };

  static String extSystem({int acVersion = 200202}) =>
      '$model/$osVersion/2/$brand//CHINA+MOBILE/$acVersion/';

  static Map<String, String> vipHeaders({
    required String guid,
    required String guidUuid,
    required String deviceId,
  }) {
    final emptySecurity = jsonEncode({
      'imei': '',
      'imei1': '',
      'mac': '',
      'serialNum': '',
      'serial': '',
      'wifissid': '',
      'hasPermission': false,
      'deviceName': '',
      'marketName': '',
    });
    return {
      'Ext-App': '/$appVersionStr/$pkgHost',
      'Ext-Instant-Version': '',
      'Ext-Mobile': '//$deviceId/1/$country',
      'Ext-System': extSystem(),
      'X-APP': Uri.encodeComponent(jsonEncode(rawXApp(deviceId: deviceId))),
      'X-BIZ-PACKAGE': pkgHost,
      'X-BIZ-VERSION': '2.1.27_efe796d_250819_outgoing_dom',
      'X-BusinessSystem': 'other',
      'X-Client-Country': country,
      'X-Client-Device': deviceId,
      'X-Client-GUID': guid,
      'X-Client-HTOSVersion': '0',
      'X-Client-Locale': locale,
      'X-Client-Timezone': timeZone,
      'X-Client-package': pkgAccountSdk,
      'X-Context': Uri.encodeComponent(jsonEncode(rawXContext())),
      'X-Device': base64.encode(
        utf8.encode(
          jsonEncode({
            'wd': screenWidth,
            'ht': screenHeight,
            'devicetype': 'Mobile',
          }),
        ),
      ),
      'X-Device-Info': Uri.encodeComponent(jsonEncode(rawXDeviceInfo())),
      'X-From-HT': 'true',
      'X-Op-Upgrade': 'true',
      'X-SDK': Uri.encodeComponent(jsonEncode(rawXSdk())),
      'X-SDK-TYPE': 'open',
      'X-SDK-VERSION': '2.2.2',
      'X-Safety': emptySecurity,
      'X-Security': emptySecurity,
      'X-Sys': Uri.encodeComponent(jsonEncode(rawXSys(guidUuid: guidUuid))),
      'X-Sys-TalkBackState': 'false',
      'X-System': base64.encode(utf8.encode(jsonEncode(rawXSystem()))),
      'accept-language': languageTag,
    };
  }

  static Map<String, Object?> envParamPayload({
    int nowMs = 0,
    int uptimeMs = 0,
  }) => {
    'SysInfo': {
      'osVersion': osVersion,
      'romVersion': romBuildDisplay,
      'apiVersion': 31,
      'secVersion': secVersion,
      'bootloaderVersion': bootloaderVersion,
      'usbStatus': false,
      'curTime': nowMs,
      'upTime': uptimeMs,
      'activeTime': uptimeMs,
    },
    'DevInfo': {
      'buildID': buildId,
      'model': model,
      'product': rpName,
      'brand': brand,
      'hwName': hwName,
      'platform': 'phone',
    },
    'NetInfo': {'networkType': '', 'cellIP': '', 'isVpn': false, 'vpnIP': ''},
    'EnvInfo': {
      'isRoot': false,
      'isVirtual': false,
      'vmApp': '',
      'hookFrame': false,
      'hookMethods': false,
      'isFileExist': false,
      'OSisDebuggable': false,
      'roSecure': 1,
    },
    'HardInfo': {
      'screenSize': '$screenWidth,$screenHeight',
      'screenDpi': screenDpi,
      'cpuID': cpuId,
      'cpuType': cpuType,
      'btName': 'NOP',
      'btMac': null,
    },
    'OtherInfo': {
      'batteryStatus': 'charging',
      'batteryPresent': true,
      'batteryHealth': 2,
      'sdkVersion': '1.1.0',
    },
  };

  static String buildEnvParam({int nowMs = 0, int uptimeMs = 0}) =>
      Uri.encodeComponent(
        jsonEncode(envParamPayload(nowMs: nowMs, uptimeMs: uptimeMs)),
      );

  static String buildEnvInfo({
    required String appId,
    required String deviceId,
    required String envParam,
    required String pkgName,
    required String pkgNameSign,
  }) => jsonEncode({
    'appId': appId,
    'deviceId': deviceId,
    'envParam': envParam,
    'pkgName': pkgName,
    'pkgNameSign': pkgNameSign,
  });

  static Map<String, Object?> nativeConfig({
    required String guid,
    required String guidUuid,
    required String deviceId,
    int nowMs = 0,
    int uptimeMs = 0,
  }) {
    final effectiveDeviceId = deviceId.isEmpty ? guid : deviceId;
    final effectiveNow = nowMs > 0
        ? nowMs
        : DateTime.now().millisecondsSinceEpoch;
    return {
      'startUrl': startUrl,
      'ua': webviewUa,
      'guid': guid,
      'guidUuid': guidUuid,
      'deviceId': effectiveDeviceId,
      'appVersion': appVersion,
      'appVersionStr': appVersionStr,
      'ssoid': '',
      'token': '',
      'bizk': bizk,
      'appId': appId,
      'pkgNameSign': pkgNameSign,
      'pkgAccountSdk': pkgAccountSdk,
      'pkgHost': pkgHost,
      'vipHeaders': vipHeaders(
        guid: guid,
        guidUuid: guidUuid,
        deviceId: effectiveDeviceId,
      ),
      'clientContext': buildClientContext(
        guid: guid,
        deviceId: effectiveDeviceId,
      ),
      'sdkConfig': buildSdkConfig(
        deviceId: effectiveDeviceId,
        nowMs: effectiveNow,
        uptimeMs: uptimeMs,
      ),
      'envParam': envParamPayload(nowMs: effectiveNow, uptimeMs: uptimeMs),
    };
  }

  static String normalizeUuid32(String value) {
    final hex = value.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
    return hex.length >= 32 ? hex.substring(0, 32) : '';
  }

  static String generateVaid(String uuidSource) {
    final now = DateTime.now();
    final prefix =
        '${now.year.toString().substring(2)}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}'
        '${now.hour.toString().padLeft(2, '0')}';
    final uuid = normalizeUuid32(uuidSource);
    return prefix + (uuid.isEmpty ? _randomHex(32) : uuid);
  }

  static String _randomHex(int length) {
    const chars = '0123456789abcdef';
    var x = DateTime.now().microsecondsSinceEpoch;
    final buffer = StringBuffer();
    for (var i = 0; i < length; i++) {
      x = (x * 1103515245 + 12345) & 0x7fffffff;
      buffer.write(chars[x % chars.length]);
    }
    return buffer.toString();
  }
}
