// ignore_for_file: avoid_print
// 临时诊断：观察荣耀二维码 create/poll 的真实返回。
// 运行：dart run tools/honor_qr_probe.dart
import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';

const _accountVersion = '9.0.2.351';
const _interfaceVersion = '60101';
const _appId = 'com.hihonor.id';
const _host = 'https://hnid-drcn.cloud.hihonor.com';
const _hostAlt = 'https://hnid-drcn.platform.hihonorcloud.com';

String _ctr() =>
    '${DateTime.now().millisecondsSinceEpoch}${List.generate(19, (_) => Random.secure().nextInt(10)).join()}';

String _uuid() {
  final rng = Random.secure();
  const hex = '0123456789abcdef';
  final raw = List.generate(32, (_) => hex[rng.nextInt(hex.length)]).join();
  return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-'
      '${raw.substring(12, 16)}-${raw.substring(16, 20)}-${raw.substring(20)}';
}

Map<String, String> _query() => {
  'Version': _interfaceVersion,
  'cVersion': 'HiHonorID_$_accountVersion',
  'blackScreen': '0',
  'appBrand': 'HONOR',
  'ctrID': _ctr(),
};

Options _options(String deviceId, {Map<String, String> extra = const {}}) =>
    Options(
      contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
      headers: {
        'x-apk-version': _accountVersion,
        'PKG': _appId,
        'UUID': deviceId,
        'Authorization': '${DateTime.now().millisecondsSinceEpoch}',
        ...extra,
      },
    );

Map<String, String> _cookiesOf(Response<dynamic> res) {
  final cookies = <String, String>{};
  for (final raw in res.headers['set-cookie'] ?? const <String>[]) {
    final pair = raw.split(';').first;
    final i = pair.indexOf('=');
    if (i > 0) cookies[pair.substring(0, i).trim()] = pair.substring(i + 1).trim();
  }
  return cookies;
}

Future<Map<String, dynamic>> _parse(String? text) async =>
    jsonDecode(text ?? '{}') as Map<String, dynamic>;

Future<void> main() async {
  final dio = Dio(
    BaseOptions(
      responseType: ResponseType.plain,
      validateStatus: (s) => s != null && s >= 200 && s < 600,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );
  final deviceId = _uuid();
  final body =
      'version=$_interfaceVersion&appID=$_appId&loginChannel=7000700'
      '&reqClientType=701&confirmFlag=1&lang=zh_CN';

  final info = await dio.post<String>(
    '$_host/DimensionalCode/getqrInfo',
    queryParameters: _query(),
    data: body,
    options: _options(deviceId),
  );
  print('getqrInfo status=${info.statusCode}');
  print('getqrInfo set-cookie=${info.headers['set-cookie']}');
  print('getqrInfo body=${info.data}');
  final json = await _parse(info.data);
  final token = json['qrToken']?.toString() ?? '';
  final content = json['content']?.toString() ?? '';
  final uri = Uri.tryParse(content);
  print('content params=${uri?.queryParameters}');
  final cookies = _cookiesOf(info);
  final cookieHeader = cookies.entries.map((e) => '${e.key}=${e.value}').join('; ');
  print('parsed cookies=$cookieHeader');

  Future<void> poll(String label, String host, {bool withCookie = false}) async {
    final res = await dio.post<String>(
      '$host/DimensionalCode/async',
      queryParameters: _query(),
      data: 'qrToken=${Uri.encodeQueryComponent(token)}',
      options: _options(
        deviceId,
        extra: {if (withCookie && cookieHeader.isNotEmpty) 'Cookie': cookieHeader},
      ),
    );
    print('poll[$label] status=${res.statusCode} body=${res.data}');
  }

  await poll('primary/no-cookie/0s', _host);
  await Future<void>.delayed(const Duration(seconds: 2));
  await poll('primary/no-cookie/2s', _host);
  await poll('primary/with-cookie/2s', _host, withCookie: true);
  await poll('alt-host/no-cookie/2s', _hostAlt);
}
