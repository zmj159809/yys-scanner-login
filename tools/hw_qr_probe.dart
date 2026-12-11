// ignore_for_file: avoid_print
// 临时诊断：验证 Flutter 侧 Dio 请求与华为二维码接口的真实交互。
// 运行：dart run tools/hw_qr_probe.dart
import 'dart:convert';

import 'package:dio/dio.dart';

const _host = 'https://id1.cloud.huawei.com';
const _ua =
    'com.huawei.hwid/5.3.0.312 (Linux; Android 12; SM-G9910) RestClient/5.3.0.312';

String _ctr() => '${DateTime.now().millisecondsSinceEpoch}1234567890123456789';

Options _options(Map<String, String> extraHeaders) => Options(
  contentType: 'application/x-www-form-urlencoded; charset=UTF-8',
  headers: {
    'Connection': 'Keep-Alive',
    'Authorization': '${DateTime.now().millisecondsSinceEpoch}',
    'User-Agent': _ua,
    ...extraHeaders,
  },
);

Map<String, String> _query() => {
  'Version': '53000',
  'cVersion': 'HwID_5.3.0.312',
  'blackScreen': '0',
  'appBrand': 'HUAWEI',
  'ctrID': _ctr(),
};

Future<void> main() async {
  final dio = Dio(
    BaseOptions(
      responseType: ResponseType.plain,
      validateStatus: (s) => s != null && s >= 200 && s < 600,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(seconds: 20),
    ),
  );

  final info = await dio.post<String>(
    '$_host/DimensionalCode/getqrInfo',
    queryParameters: _query(),
    data:
        'version=53000&appID=com.huawei.hwid&loginChannel=7000700'
        '&reqClientType=701&confirmFlag=1&lang=zh_CN',
    options: _options(const {}),
  );
  print('getqrInfo: status=${info.statusCode}');
  print('body=${info.data}');
  final json = jsonDecode(info.data ?? '{}') as Map<String, dynamic>;
  final token = json['qrToken']?.toString() ?? '';

  final cookies = <String, String>{};
  for (final raw in info.headers['set-cookie'] ?? const <String>[]) {
    final pair = raw.split(';').first;
    final i = pair.indexOf('=');
    if (i > 0) {
      cookies[pair.substring(0, i).trim()] = pair.substring(i + 1).trim();
    }
  }
  print('cookies=$cookies');

  for (final withCookie in [true, false]) {
    final poll = await dio.post<String>(
      '$_host/DimensionalCode/async',
      queryParameters: _query(),
      data: 'qrToken=$token',
      options: _options({
        if (withCookie && cookies.isNotEmpty)
          'Cookie': cookies.entries
              .map((e) => '${e.key}=${e.value}')
              .join('; '),
      }),
    );
    print(
      'poll withCookie=$withCookie status=${poll.statusCode} '
      'body=${poll.data}',
    );
  }
}
