import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:pointycastle/export.dart';

import '../util/json_value.dart';
import 'http.dart';

/// 小米渠道登录。对齐上游 `miLogin/*`。
///
/// ⚠️ 小米渠道已于 2026-12 停服：首页入口、云端配置与适配器接线均已下线，
/// 本文件仅作协议存档（`XiaomiLogin` 仍被单测覆盖，便于渠道复活时复用）。
///
/// 网页登录只负责拿到 OAuth code；换 ST 和游戏 session 都是
/// `account.migc.g.mi.com` 的 AES-ECB 加密表单。
class XiaomiLogin {
  XiaomiLogin(this.dio);

  final Dio dio;

  static const aesKey = 'migc_game_sdkkey';
  static const sdkVersion = 'SDK_MI_SP_3.3.0.7';
  static const channel = 'meng_1449_177_android';
  static const ua =
      'Dalvik/2.1.0 (Linux; U; Android 12; M2102K1AC Build/V417IR)';

  Future<XiaomiOAuth> exchangeCode({
    required String code,
    required String appId,
    required XiaomiDevice device,
  }) async {
    final res = await dio.get<String>(
      'https://account.migc.g.mi.com/misdk/v2/oauth',
      queryParameters: encryptParams({
        'accountType': '4',
        'code': code,
        'isSaveSt': 'true',
        'appid': '2000202',
      }),
      options: Options(
        headers: {
          'Connection': 'close',
          'User-Agent': ua,
          'Host': 'account.migc.g.mi.com',
          'Accept-Encoding': 'gzip',
        },
      ),
    );
    final json = decryptResponse(res.data ?? '');
    final uuid = json['uuid']?.toString() ?? '';
    final st = json['st']?.toString() ?? '';
    if (asInt(json['code']) != 0 || uuid.isEmpty || st.isEmpty) {
      throw ProtocolException(
        'xiaomi_oauth',
        'code=${json['code']}',
        code: asInt(json['code']),
        raw: res.data,
      );
    }
    return XiaomiOAuth(
      uuid: uuid,
      st: st,
      nick: json['nickname']?.toString() ?? json['nick']?.toString() ?? '',
      device: device,
    );
  }

  Future<XiaomiGameSession> gameSession({
    required XiaomiOAuth oauth,
    required String appId,
  }) async {
    final params = <String, String>{
      'fuid': oauth.uuid,
      'devAppId': appId.replaceFirst('mi_', ''),
      'toke': oauth.st,
      ...oauth.device.toJson(),
    };
    final res = await dio.post<String>(
      'https://account.migc.g.mi.com/migc-sdk-account/getLoginAppAccount_v2',
      data: encryptParams(params),
      options: Options(
        contentType: 'application/x-www-form-urlencoded',
        headers: {
          'Connection': 'close',
          'User-Agent': ua,
          'Host': 'account.migc.g.mi.com',
          'Accept-Encoding': 'gzip',
        },
      ),
    );
    final json = decryptResponse(res.data ?? '');
    final accountId = json['appAccountId']?.toString() ?? '';
    final session = json['session']?.toString() ?? '';
    if (asInt(json['retCode']) != 200 || accountId.isEmpty || session.isEmpty) {
      throw ProtocolException(
        'xiaomi_account',
        'retCode=${json['retCode']}',
        code: asInt(json['retCode']),
        raw: res.data,
      );
    }
    return XiaomiGameSession(appAccountId: accountId, session: session);
  }

  static Map<String, String> encryptParams(Map<String, String> params) {
    final source = params.entries.map((e) => '${e.key}=${e.value}').join('&');
    return {'p': encryptAesEcb(source)};
  }

  static String encryptAesEcb(String plain) {
    final input = utf8.encode(plain);
    final pad = 16 - input.length % 16;
    final padded = Uint8List(input.length + pad)
      ..setRange(0, input.length, input)
      ..fillRange(input.length, input.length + pad, pad);
    final cipher = ECBBlockCipher(AESEngine())
      ..init(true, KeyParameter(utf8.encode(aesKey)));
    final out = Uint8List(padded.length);
    for (var i = 0; i < padded.length; i += 16) {
      cipher.processBlock(padded, i, out, i);
    }
    return base64.encode(out);
  }

  static Map<String, dynamic> decryptResponse(String encrypted) {
    try {
      return jsonDecode(decryptAesEcb(encrypted)) as Map<String, dynamic>;
    } catch (e) {
      throw ProtocolException('xiaomi_decrypt', '响应解密失败: $e', raw: encrypted);
    }
  }

  static String decryptAesEcb(String encrypted) {
    final bytes = decodeLooseBase64(encrypted);
    if (bytes.isEmpty || bytes.length % 16 != 0) {
      throw FormatException('AES 密文长度非法: ${bytes.length} 字节');
    }
    final cipher = ECBBlockCipher(AESEngine())
      ..init(false, KeyParameter(utf8.encode(aesKey)));
    final out = Uint8List(bytes.length);
    for (var i = 0; i < bytes.length; i += 16) {
      cipher.processBlock(bytes, i, out, i);
    }
    final pad = out.last;
    if (pad < 1 || pad > 16) throw const FormatException('bad padding');
    return utf8.decode(out.sublist(0, out.length - pad));
  }

  /// 宽松 base64 解码。
  ///
  /// **真机实测坑**：`account.migc.g.mi.com` 的后端（Java）按 MIME Base64
  /// 输出，每 76 个字符插入一个 `\r\n`。上游 Python 的 `b64decode` 默认
  /// 丢弃字母表外的字符，所以一直正常；Dart 的 `base64.decode` 严格校验，
  /// 会在第 77 个字符（换行）处抛 `Invalid character (at character 77)`。
  /// 这里先剔除所有空白，再用 `base64.normalize` 兼容 url-safe 与缺省 padding。
  static Uint8List decodeLooseBase64(String source) {
    final compact = source.replaceAll(_whitespace, '');
    return base64.decode(base64.normalize(compact));
  }

  static final RegExp _whitespace = RegExp(r'\s+');
}

class XiaomiDevice {
  const XiaomiDevice({
    required this.imei,
    required this.imeiMd5,
    required this.ua,
  });

  final String imei;
  final String imeiMd5;
  final String ua;

  Map<String, String> toJson() => {
    'imei': imei,
    'sdkVersion': XiaomiLogin.sdkVersion,
    'channel': XiaomiLogin.channel,
    'ua': ua,
    'currentChannel': XiaomiLogin.channel,
    'imeiMd5': imeiMd5,
    'firstChannel': XiaomiLogin.channel,
    'oaid': '',
    'needRealNameInfo': 'false',
    'needServiceToken': 'true',
    'needRiskControl': 'true',
  };
}

class XiaomiOAuth {
  const XiaomiOAuth({
    required this.uuid,
    required this.st,
    required this.nick,
    required this.device,
  });

  final String uuid;
  final String st;
  final String nick;
  final XiaomiDevice device;
}

class XiaomiGameSession {
  const XiaomiGameSession({required this.appAccountId, required this.session});

  final String appAccountId;
  final String session;
}
