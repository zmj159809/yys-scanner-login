import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart' show sha256;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:xml/xml.dart';

import '../config/channel_config.dart';
import '../util/json_value.dart';
import 'http.dart';
import 'qr_login.dart';
import 'ysdk_qq.dart';

/// 华为账号扫码登录 + 游戏服务会话。对齐上游 `huaLogin/huaChannel.py`。
class HuaweiLogin {
  HuaweiLogin(this.dio, {required this.device});

  final Dio dio;
  final HuaweiDevice device;

  /// 华为二维码状态绑定在 `getqrInfo` 创建的 HTTP 会话上（上游用
  /// `requests.Session` 自动保存 JSESSIONID）。Dio 默认不保存 Cookie，
  /// 必须手动带上，否则手机上确认后 `async` 仍只会返回 “Please to login”。
  final Map<String, Map<String, String>> _cookiesByHost = {};

  static const qrHost = 'https://id1.cloud.huawei.com';
  static const asHost = 'https://setting1.hicloud.com';
  static const hwidAppId = 'com.huawei.hwid';
  static const version = '53000';
  static const hwidUa =
      'com.huawei.hwid/5.3.0.312 (Linux; Android 12; SM-G9910) RestClient/5.3.0.312';
  static const gameApi =
      'https://jgw-drcn.jos.dbankcloud.cn/gameservice/api/gbClientApi';

  Future<HuaweiQr> createQr() async {
    // 每次刷新二维码都开启全新会话，避免沿用上一次的 JSESSIONID。
    _cookiesByHost.remove(Uri.parse(qrHost).host);
    final json = _decode(
      await _hwidPost(
        '$qrHost/DimensionalCode/getqrInfo',
        'version=$version&appID=$hwidAppId&loginChannel=7000700'
            '&reqClientType=701&confirmFlag=1&lang=zh_CN',
      ),
      'huawei_qr_info',
    );
    final content = json['content']?.toString() ?? '';
    final qrToken = json['qrToken']?.toString() ?? '';
    final qrCode = json['qrCode']?.toString() ?? '';
    if (content.isEmpty || qrToken.isEmpty || qrCode.isEmpty) {
      throw ProtocolException('huawei_qr_info', '响应缺少 content/qrCode/qrToken');
    }
    final expired = asInt(json['expiredTime']);
    return HuaweiQr(
      content: content,
      qrCode: qrCode,
      qrToken: qrToken,
      expiresAt: expired != null && expired > 0
          ? DateTime.fromMillisecondsSinceEpoch(expired)
          : null,
    );
  }

  Future<HuaweiPoll> poll(HuaweiQr qr) async {
    final text = await _hwidPost(
      '$qrHost/DimensionalCode/async',
      'qrToken=${Uri.encodeQueryComponent(qr.qrToken)}',
    );
    final json = _decode(text, 'huawei_qr_poll');
    final resultCode = json['resultCode']?.toString();
    final uid = json['userID']?.toString() ?? '';
    if (uid.isEmpty) {
      // 103000202：手机已扫码，但还没点确认。其余状态继续按等待处理。
      if (resultCode == '103000202') {
        return const HuaweiPoll(HuaweiPollStatus.scanned);
      }
      if (resultCode != null &&
          resultCode != '0' &&
          resultCode != '103000200') {
        debugPrint('[huawei] unexpected poll result=$resultCode');
      }
      return const HuaweiPoll(HuaweiPollStatus.waiting);
    }
    return HuaweiPoll(
      HuaweiPollStatus.confirmed,
      scan: HuaweiScan(
        userId: uid,
        userAccount: json['userAccount']?.toString() ?? '',
        code: json['code']?.toString() ?? '',
        siteId: json['siteID']?.toString() ?? '1',
        accountType: json['accountType']?.toString() ?? '0',
      ),
    );
  }

  Future<HuaweiAccount> exchange(HuaweiQr qr, HuaweiScan scan) async {
    final builder = XmlBuilder();
    builder.element(
      'LoginByQrCodeReq',
      nest: () {
        void item(String name, String value) =>
            builder.element(name, nest: value);
        item('version', version);
        item('accountType', scan.accountType);
        item('userAccount', scan.userAccount);
        item('userID', scan.userId);
        item('qrCode', qr.qrCode);
        item('qrSiteID', scan.siteId);
        item('code', scan.code);
        item('appID', hwidAppId);
        item('reqClientType', '7');
        item('loginChannel', '7000000');
        item('osVersion', '12');
        item('plmn', '');
        item('uuid', device.uuid);
        item('languageCode', 'zh_CN');
        item('deviceSecure', '0');
        item('mainAcctLogin', '1');
        item('clientID', '');
        item('riskToken', '');
        builder.element(
          'deviceInfo',
          nest: () {
            item('deviceID', device.uuid);
            item('deviceType', '6');
            item('terminalType', 'Android');
          },
        );
        item('loginType', '1');
      },
    );
    final text = await _hwidPost(
      '$asHost/AccountServer/IDM/loginByQrCode',
      builder.buildDocument().toXmlString(),
      contentType: 'text/html; charset=UTF-8',
    );
    final doc = XmlDocument.parse(text);
    String find(String name) {
      final values = doc.findAllElements(name);
      return values.isEmpty ? '' : values.first.innerText;
    }

    final token = find('serviceToken');
    if (token.isEmpty) {
      throw ProtocolException('huawei_login_by_qr', '响应缺少 serviceToken');
    }
    return HuaweiAccount(serviceToken: token, nickName: find('nickName'));
  }

  /// 用账号级 ST 为游戏包签发 accessToken。
  Future<String> silentToken({
    required String serviceToken,
    required ChannelEntry entry,
  }) async {
    final package =
        entry.params['package_name']?.toString() ?? entry.packageName;
    final clientId = entry.params['app_id']?.toString() ?? '';
    if (clientId.isEmpty) {
      throw ProtocolException('huawei_silent_token', '配置缺少 app_id');
    }
    if (serviceToken.length < 20) {
      throw ProtocolException('huawei_silent_token', 'serviceToken 长度异常，请重新登录');
    }
    final transformed =
        serviceToken.substring(0, 20) + _sha256('$serviceToken:$package');
    final body = Uri(
      queryParameters: {
        'grant_type': 'service_token',
        'service_token': transformed,
        'scope': 'openid',
        'device_type': '6',
        'package_name': package,
        'siteId': '1',
        'device_id': device.uuid,
        'need_code': 'true',
        'client_id': clientId,
      },
    ).query;
    final res = await dio.post<String>(
      'https://oauth-login.platform.hicloud.com/oauth2/v3/silent_token',
      queryParameters: {
        'client_id': clientId,
        'sdkVersion': '61400300',
        'ctrID': '${DateTime.now().millisecondsSinceEpoch}${_digits(19)}',
      },
      data: body,
      options: Options(
        contentType: 'application/x-www-form-urlencoded',
        headers: {
          'Connection': 'Keep-Alive',
          'Authorization': '${DateTime.now().millisecondsSinceEpoch}',
          'User-Agent': hwidUa,
        },
      ),
    );
    final json = _decode(res.data, 'huawei_silent_token');
    final token = json['access_token']?.toString() ?? '';
    if (token.isEmpty) {
      throw ProtocolException(
        'huawei_silent_token',
        '未返回 access_token',
        raw: res.data,
      );
    }
    return token;
  }

  Future<HuaweiGameSession> ensureGameSession({
    required String serviceToken,
    required ChannelEntry entry,
    String? preferredAccountId,
    Future<String?> Function(List<HuaweiGameAccount> accounts)? selectAccount,
  }) async {
    var accessToken = await silentToken(
      serviceToken: serviceToken,
      entry: entry,
    );
    List<HuaweiGameAccount> accounts;
    try {
      accounts = await getGameAccounts(accessToken, entry);
    } catch (_) {
      // 部分账号/包名不支持查询游戏号，按默认账号继续；不要因此阻断登录。
      accounts = const [];
    }
    String selected = preferredAccountId ?? '';
    if (selected.isNotEmpty &&
        accounts.isNotEmpty &&
        !accounts.any((a) => a.gaOutId == selected)) {
      selected = '';
    }
    if (selected.isEmpty) {
      for (final a in accounts) {
        if (a.isDefault) {
          selected = a.gaOutId;
          break;
        }
      }
      if (selected.isEmpty && accounts.length == 1) {
        selected = accounts.first.gaOutId;
      }
      if (selected.isEmpty && accounts.length > 1) {
        if (selectAccount == null) {
          throw ProtocolException('huawei', '检测到多个华为游戏号，请先在华为账号中设置默认游戏号后重试');
        }
        selected = await selectAccount(accounts) ?? '';
        if (selected.isEmpty) {
          throw ProtocolException('huawei', '未选择华为游戏号，已取消登录');
        }
      }
      if (accounts.isNotEmpty &&
          selected.isNotEmpty &&
          !accounts.any((a) => a.gaOutId == selected && a.isDefault)) {
        await switchGameAccount(accessToken, entry, selected);
        // 切换默认游戏号后旧 accessToken 可能失效，重新签发再取签名。
        accessToken = await silentToken(
          serviceToken: serviceToken,
          entry: entry,
        );
      }
    }
    final data = await getGameAuthSign(accessToken, entry);
    return HuaweiGameSession(
      serviceToken: serviceToken,
      accessToken: accessToken,
      gameAuthSign: data.gameAuthSign,
      playerId: data.playerId,
      playerLevel: data.playerLevel,
      openId: data.openId,
      timestamp: data.ts,
      accountId: selected,
    );
  }

  Future<List<HuaweiGameAccount>> getGameAccounts(
    String accessToken,
    ChannelEntry entry,
  ) async {
    final json = await _gameRequest(
      accessToken,
      entry,
      'client.hms.gs.user.getLoginAccounts',
      {'needDetail': '1'},
    );
    final list = json['accountList'];
    if (list is! List) return const [];
    return [
      for (final item in list)
        if (item is Map)
          HuaweiGameAccount(
            gaOutId: item['gaOutId']?.toString() ?? '',
            name: item['name']?.toString() ?? '',
            isDefault: asInt(item['isDefault']) == 1,
          ),
    ];
  }

  Future<void> switchGameAccount(
    String accessToken,
    ChannelEntry entry,
    String accountId,
  ) async {
    await _gameRequest(
      accessToken,
      entry,
      'client.hms.gs.user.switchLoginAccount',
      {'gaOutId': accountId},
    );
  }

  Future<HuaweiAuthSign> getGameAuthSign(
    String accessToken,
    ChannelEntry entry,
  ) async {
    final appId = entry.params['app_id']?.toString() ?? '';
    final json = await _gameRequest(
      accessToken,
      entry,
      'client.hms.gs.getGameAuthSign',
      {
        'idType': '2',
        'gamePopTime': '0',
        'extraBody': 'json=${jsonEncode({'appId': appId})}',
      },
    );
    final sign = json['gameAuthSign']?.toString() ?? '';
    final playerId = json['playerId']?.toString() ?? '';
    if (sign.isEmpty || playerId.isEmpty) {
      throw ProtocolException('huawei_game_auth', '响应缺少 playerId/gameAuthSign');
    }
    return HuaweiAuthSign(
      playerId: playerId,
      gameAuthSign: sign,
      ts: json['ts']?.toString() ?? '',
      playerLevel: json['playerLevel']?.toString() ?? '',
      openId: json['openId']?.toString() ?? '',
    );
  }

  Future<Map<String, dynamic>> _gameRequest(
    String accessToken,
    ChannelEntry entry,
    String method,
    Map<String, String> extra,
  ) async {
    final appId = entry.params['app_id']?.toString() ?? '';
    final package =
        entry.params['package_name']?.toString() ?? entry.packageName;
    final cpId = entry.params['cp_id']?.toString() ?? '';
    final body = <String, String>{
      'gamePopTime': '0',
      'idType': '2',
      'hmsSdkVersionCode': '60100302',
      'hmsSdkVersionName': '6.1.0.302',
      'hmsApkVersionName': '6.14.0.302',
      'hmsApkVersionCode': '61400302',
      'kitver': '61400300',
      'thirdAppVersion': '1.5.99',
      'clientPackage': 'com.huawei.gamebox',
      'locale': 'zh_CN',
      'timeZone': 'Asia/Shanghai',
      'serviceType': '47',
      'odm': '0',
      'countryCode': 'CN',
      'deviceId': device.deviceId,
      'deviceIdType': '4',
      'manufacturer': device.manufacturer,
      'brand': device.brand,
      'phoneType': device.phoneType,
      'androidVersion': device.androidVersion,
      'romVersion': device.romVersion,
      'method': method,
      'appId': appId,
      'gamePackage': package,
      'accessToken': accessToken,
      if (cpId.isNotEmpty) 'cpId': cpId,
      ...extra,
    };
    final res = await dio.post<String>(
      gameApi,
      data: Uri(queryParameters: body).query,
      options: Options(
        contentType: 'application/x-www-form-urlencoded',
        headers: {
          'User-Agent':
              'com.huawei.hms.game/6.14.0.300 (Linux; Android 12; ${device.phoneType}) RestClient/7.0.6.300',
        },
      ),
    );
    final json = _decode(res.data, 'huawei_game_api');
    final rtn = asInt(json['rtnCode']);
    if (rtn != null && rtn != 0) {
      throw ProtocolException(
        'huawei_game_api',
        'rtnCode=$rtn',
        code: rtn,
        raw: res.data,
      );
    }
    return json;
  }

  Future<String> _hwidPost(
    String url,
    String body, {
    String contentType = 'application/x-www-form-urlencoded; charset=UTF-8',
  }) async {
    final uri = Uri.parse(url);
    final cookie = _cookieHeader(uri.host);
    final res = await dio.post<String>(
      url,
      queryParameters: {
        'Version': version,
        'cVersion': 'HwID_5.3.0.312',
        'blackScreen': '0',
        'appBrand': 'HUAWEI',
        'ctrID': '${DateTime.now().millisecondsSinceEpoch}${_digits(19)}',
      },
      data: body,
      options: Options(
        contentType: contentType,
        headers: {
          'Connection': 'Keep-Alive',
          'Authorization': '${DateTime.now().millisecondsSinceEpoch}',
          'User-Agent': hwidUa,
          'Cookie': ?cookie,
        },
      ),
    );
    _captureCookies(uri.host, res);
    if ((res.statusCode ?? 500) >= 400) {
      throw ProtocolException(
        'huawei_hwid',
        'HTTP ${res.statusCode}',
        raw: res.data,
      );
    }
    return res.data ?? '';
  }

  String? _cookieHeader(String host) {
    final jar = _cookiesByHost[host];
    if (jar == null || jar.isEmpty) return null;
    return jar.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  void _captureCookies(String host, Response<dynamic> res) {
    final raw = res.headers['set-cookie'];
    if (raw == null || raw.isEmpty) return;
    final jar = _cookiesByHost.putIfAbsent(host, () => <String, String>{});
    for (final item in raw) {
      final pair = item.split(';').first;
      final index = pair.indexOf('=');
      if (index <= 0) continue;
      final name = pair.substring(0, index).trim();
      if (name.isEmpty) continue;
      jar[name] = pair.substring(index + 1).trim();
    }
  }

  static Map<String, dynamic> _decode(String? text, String stage) {
    try {
      return jsonDecode(text ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: text);
    }
  }

  static String _sha256(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  static String _digits(int n) {
    final rng = Random.secure();
    return List.generate(n, (_) => rng.nextInt(10)).join();
  }
}

class HuaweiDevice {
  const HuaweiDevice({
    required this.uuid,
    required this.deviceId,
    required this.brand,
    required this.manufacturer,
    required this.phoneType,
    required this.androidVersion,
    required this.romVersion,
  });

  final String uuid;
  final String deviceId;
  final String brand;
  final String manufacturer;
  final String phoneType;
  final String androidVersion;
  final String romVersion;
}

class HuaweiQr {
  const HuaweiQr({
    required this.content,
    required this.qrCode,
    required this.qrToken,
    this.expiresAt,
  });

  final String content;
  final String qrCode;
  final String qrToken;
  final DateTime? expiresAt;
}

enum HuaweiPollStatus { waiting, scanned, confirmed }

class HuaweiPoll {
  const HuaweiPoll(this.status, {this.scan});
  final HuaweiPollStatus status;
  final HuaweiScan? scan;
}

class HuaweiScan {
  const HuaweiScan({
    required this.userId,
    required this.userAccount,
    required this.code,
    required this.siteId,
    required this.accountType,
  });

  final String userId;
  final String userAccount;
  final String code;
  final String siteId;
  final String accountType;
}

class HuaweiAccount {
  const HuaweiAccount({required this.serviceToken, required this.nickName});
  final String serviceToken;
  final String nickName;
}

class HuaweiGameAccount {
  const HuaweiGameAccount({
    required this.gaOutId,
    required this.name,
    required this.isDefault,
  });

  final String gaOutId;
  final String name;
  final bool isDefault;
}

class HuaweiAuthSign {
  const HuaweiAuthSign({
    required this.playerId,
    required this.gameAuthSign,
    required this.ts,
    required this.playerLevel,
    required this.openId,
  });

  final String playerId;
  final String gameAuthSign;
  final String ts;
  final String playerLevel;
  final String openId;
}

class HuaweiGameSession {
  const HuaweiGameSession({
    required this.serviceToken,
    required this.accessToken,
    required this.gameAuthSign,
    required this.playerId,
    required this.playerLevel,
    required this.openId,
    required this.timestamp,
    required this.accountId,
  });

  final String serviceToken;
  final String accessToken;
  final String gameAuthSign;
  final String playerId;
  final String playerLevel;
  final String openId;
  final String timestamp;
  final String accountId;
}

class HuaweiQrFlow implements QrLoginFlow {
  HuaweiQrFlow({required this.login, required this.entry, this.selectAccount});

  final HuaweiLogin login;
  final ChannelEntry entry;
  final Future<String?> Function(List<HuaweiGameAccount> accounts)?
  selectAccount;
  HuaweiQr? _qr;

  @override
  String get title => '华为账号扫码登录';

  @override
  String get instruction => '请用华为账号 App 扫码并在手机上确认。登录后会自动签发阴阳师的游戏会话。';

  @override
  Future<QrLoginChallenge> start() async {
    final qr = await login.createQr();
    _qr = qr;
    return QrLoginChallenge(content: qr.content);
  }

  @override
  Duration get pollInterval => const Duration(milliseconds: 400);

  @override
  Future<QrPollResult> poll(
    QrLoginChallenge challenge, {
    void Function(String message)? onStage,
  }) async {
    final qr = _qr;
    if (qr == null) {
      return const QrPollResult(QrPollStatus.failed, message: '二维码状态丢失，请刷新');
    }
    final poll = await login.poll(qr);
    if (poll.status == HuaweiPollStatus.waiting) {
      return const QrPollResult(QrPollStatus.waiting, message: '等待扫码…');
    }
    if (poll.status == HuaweiPollStatus.scanned) {
      return const QrPollResult(
        QrPollStatus.scanned,
        message: '已扫码，请在手机上点「确认登录」…',
      );
    }
    final scan = poll.scan!;
    onStage?.call('手机已确认，正在换取华为账号凭据…');
    final account = await login.exchange(qr, scan);
    onStage?.call('正在签发阴阳师游戏会话…');
    final game = await login.ensureGameSession(
      serviceToken: account.serviceToken,
      entry: entry,
      selectAccount: selectAccount,
    );
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return QrPollResult(
      QrPollStatus.success,
      nickname: account.nickName.isNotEmpty ? account.nickName : null,
      session: MyappSession(
        atk: game.gameAuthSign,
        openid: game.playerId,
        atkExpire: 30 * 86400,
        issuedAt: now,
        extra: {
          'serviceToken': game.serviceToken,
          'accessToken': game.accessToken,
          'openId': game.openId,
          'playerLevel': game.playerLevel,
          'timestamp': game.timestamp,
          'accountId': game.accountId,
        },
      ),
    );
  }
}
