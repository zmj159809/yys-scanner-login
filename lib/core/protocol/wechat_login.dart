import 'dart:convert';

import 'package:dio/dio.dart';

import '../crypto/sign.dart';
import '../util/json_value.dart';
import 'http.dart';
import 'qr_login.dart';
import 'ysdk_qq.dart';

/// 应用宝微信扫码登录。对齐上游 `wechatLogin/wechatChannel.py`。
///
/// 纯 HTTP：先向 YSDK 申请登录二维码，再走微信长轮询，最后用 wx_code
/// 换 atk/openid。全程不需要把微信密码输入 WebView。
class WechatLogin {
  WechatLogin(this.dio);

  final Dio dio;

  static const sigMagic = YsdkQq.sigMagic;

  Future<WechatQr> createQr({
    required String wxAppId,
    required String offerId,
  }) async {
    final ts = DateTime.now().millisecondsSinceEpoch.toString();
    final sig = md5Hex('$ts$sigMagic');
    final create = await _getJson(
      'https://ysdk.qq.com/auth/wx_scan_code_login',
      {
        'noncestr': '!!freeSoftwareDoNOTSell-idv-login!!$ts',
        'scope': 'snsapi_userinfo,snsapi_friend,snsapi_message',
        'wx_appid': wxAppId,
        'loginplatform': '2',
        'sig': sig,
        'appid': wxAppId,
        'timestamp': ts,
      },
      'wx_scan_code_login',
    );
    if (asInt(create['ret']) != 0) {
      throw ProtocolException(
        'wx_scan_code_login',
        (create['msg'] ?? 'ret != 0').toString(),
        code: asInt(create['ret']),
      );
    }
    final params = <String, String>{
      for (final e in create.entries)
        if (e.key != 'msg' && e.key != 'ret' && e.value != null)
          e.key: e.value.toString(),
    };
    final qr = await _getJson(
      'https://open.weixin.qq.com/connect/sdk/qrconnect',
      params,
      'wx_qrconnect',
    );
    final qrBlock = (qr['qrcode'] as Map?)?.cast<String, dynamic>();
    final uuid = qr['uuid']?.toString() ?? '';
    final image = qrBlock?['qrcodebase64']?.toString() ?? '';
    if (uuid.isEmpty || image.isEmpty) {
      throw ProtocolException('wx_qrconnect', '响应缺少 uuid/qrcodebase64');
    }
    return WechatQr(
      uuid: uuid,
      imageBase64: image,
      timestamp: ts,
      sig: sig,
      offerId: offerId,
      wxAppId: wxAppId,
    );
  }

  Future<WechatPoll> poll(WechatQr qr) async {
    final json = await _getJson(
      'https://long.open.weixin.qq.com/connect/l/qrconnect',
      {'f': 'json', 'uuid': qr.uuid},
      'wx_qr_poll',
      receiveTimeout: const Duration(seconds: 40),
    );
    final code = json['wx_code']?.toString() ?? '';
    if (code.isNotEmpty) {
      return WechatPoll(WechatPollStatus.success, code: code);
    }
    final status = json['wx_errcode']?.toString() ?? '';
    if (status == '403') return const WechatPoll(WechatPollStatus.cancelled);
    if (status == '402') return const WechatPoll(WechatPollStatus.expired);
    if (status == '404') return const WechatPoll(WechatPollStatus.scanned);
    if (status == '405') return const WechatPoll(WechatPollStatus.scanned);
    return const WechatPoll(WechatPollStatus.waiting);
  }

  Future<WechatCredential> verify({
    required WechatQr qr,
    required String code,
  }) async {
    final json = await _getJson('https://ysdk.qq.com/auth/wx_verify_code', {
      'channel': '00000000',
      'code': code,
      'offerid': qr.offerId,
      'platform': 'desktop_m_wechat',
      'client_hope_switch': '1',
      'wx_appid': qr.wxAppId,
      'version': '2.2.2',
      'sig': qr.sig,
      'anti_hope_switch': '1',
      'appid': qr.wxAppId,
      'timestamp': qr.timestamp,
    }, 'wx_verify_code');
    if (asInt(json['ret']) != 0) {
      throw ProtocolException(
        'wx_verify_code',
        (json['msg'] ?? 'ret != 0').toString(),
        code: asInt(json['ret']),
      );
    }
    final atk = json['atk']?.toString() ?? '';
    final openid = json['openid']?.toString() ?? '';
    if (atk.isEmpty || openid.isEmpty) {
      throw ProtocolException('wx_verify_code', '响应缺少 atk/openid');
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final ttl = asInt(json['atk_expire']) ?? 7200;
    return WechatCredential(
      session: MyappSession(
        atk: atk,
        openid: openid,
        payToken: json['pay_token']?.toString(),
        rtk: json['rtk']?.toString(),
        pf: json['pf']?.toString() ?? '',
        pfKey: json['pfKey']?.toString() ?? '',
        atkExpire: ttl > 0 ? ttl : 7200,
        issuedAt: now,
      ),
      nickname: json['nickname']?.toString(),
    );
  }

  Future<String?> nickname(MyappSession session) async {
    try {
      final json = await _getJson('https://api.weixin.qq.com/sns/userinfo', {
        'access_token': session.atk,
        'openid': session.openid,
      }, 'wx_userinfo');
      final n = json['nickname']?.toString();
      return n == null || n.isEmpty ? null : n;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, dynamic>> _getJson(
    String url,
    Map<String, String> query,
    String stage, {
    Duration? receiveTimeout,
  }) async {
    final res = await dio.get<String>(
      url,
      queryParameters: query,
      options: Options(receiveTimeout: receiveTimeout),
    );
    try {
      return jsonDecode(res.data ?? '') as Map<String, dynamic>;
    } catch (_) {
      throw ProtocolException(stage, '响应非 JSON', raw: res.data);
    }
  }
}

class WechatQr {
  const WechatQr({
    required this.uuid,
    required this.imageBase64,
    required this.timestamp,
    required this.sig,
    required this.offerId,
    required this.wxAppId,
  });

  final String uuid;
  final String imageBase64;
  final String timestamp;
  final String sig;
  final String offerId;
  final String wxAppId;
}

enum WechatPollStatus { waiting, scanned, success, cancelled, expired }

class WechatPoll {
  const WechatPoll(this.status, {this.code = ''});
  final WechatPollStatus status;
  final String code;
}

class WechatCredential {
  const WechatCredential({required this.session, this.nickname});
  final MyappSession session;
  final String? nickname;
}

class WechatQrFlow implements QrLoginFlow {
  WechatQrFlow({
    required this.login,
    required this.wxAppId,
    required this.offerId,
  });

  final WechatLogin login;
  final String wxAppId;
  final String offerId;
  WechatQr? _qr;

  @override
  String get title => '应用宝微信扫码登录';

  @override
  String get instruction => '请用微信扫一扫，并在手机上确认登录。二维码仅用于本次授权。';

  @override
  Future<QrLoginChallenge> start() async {
    final qr = await login.createQr(wxAppId: wxAppId, offerId: offerId);
    _qr = qr;
    return QrLoginChallenge(
      imageBase64: qr.imageBase64,
      state: {'uuid': qr.uuid},
    );
  }

  @override
  Duration get pollInterval => const Duration(milliseconds: 1500);

  @override
  Future<QrPollResult> poll(
    QrLoginChallenge challenge, {
    void Function(String message)? onStage,
  }) async {
    final qr = _qr;
    if (qr == null) {
      return const QrPollResult(QrPollStatus.failed, message: '二维码状态丢失，请刷新');
    }
    final p = await login.poll(qr);
    switch (p.status) {
      case WechatPollStatus.waiting:
        return const QrPollResult(QrPollStatus.waiting, message: '等待扫码…');
      case WechatPollStatus.scanned:
        return const QrPollResult(
          QrPollStatus.scanned,
          message: '已扫码，请在手机上确认…',
        );
      case WechatPollStatus.cancelled:
        return const QrPollResult(QrPollStatus.failed, message: '已在手机上取消登录');
      case WechatPollStatus.expired:
        return const QrPollResult(QrPollStatus.expired, message: '二维码已过期');
      case WechatPollStatus.success:
        final c = await login.verify(qr: qr, code: p.code);
        final nick = c.nickname ?? await login.nickname(c.session);
        return QrPollResult(
          QrPollStatus.success,
          session: c.session,
          nickname: nick,
        );
    }
  }
}
