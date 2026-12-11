import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../channels/impl/xiaomi_adapter.dart';
import '../core/protocol/ysdk_qq.dart';
import '../core/protocol/xiaomi_login.dart';

class XiaomiLoginPage extends StatefulWidget {
  const XiaomiLoginPage({
    super.key,
    required this.adapter,
    required this.login,
  });

  final XiaomiAdapter adapter;
  final XiaomiLogin login;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required XiaomiAdapter adapter,
    required XiaomiLogin login,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => XiaomiLoginPage(adapter: adapter, login: login),
    ),
  );

  @override
  State<XiaomiLoginPage> createState() => _XiaomiLoginPageState();
}

class _XiaomiLoginPageState extends State<XiaomiLoginPage> {
  late final WebViewController _controller;
  late final String _state;
  late final String _loginUrl;
  bool _finishing = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _state = _randomState();
    _loginUrl =
        'https://account.xiaomi.com/oauth2/authorize'
        '?client_id=2882303761517516898&response_type=code&scope=1%203'
        '&redirect_uri=https%3A%2F%2Fgame.xiaomi.com%2Foauthcallback%2Fmioauth'
        '&state=$_state';
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 12; M2102K1AC) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null &&
                uri.host == 'game.xiaomi.com' &&
                uri.path == '/oauthcallback/mioauth') {
              final code = uri.queryParameters['code'] ?? '';
              final state = uri.queryParameters['state'] ?? '';
              if (code.isNotEmpty && state == _state) {
                _finish(code);
                return NavigationDecision.prevent;
              }
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (e) {
            if (mounted) setState(() => _error = e.description);
          },
        ),
      );
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {
      // 平台不支持时忽略；登录页仍会正常加载。
    }
    if (!mounted) return;
    await _controller.loadRequest(Uri.parse(_loginUrl));
  }

  Future<void> _finish(String code) async {
    if (_finishing) return;
    _finishing = true;
    setState(() => _error = null);
    try {
      final oauth = await widget.login.exchangeCode(
        code: code,
        appId: widget.adapter.appId,
        device: widget.adapter.xiaomiDevice,
      );
      final game = await widget.login.gameSession(
        oauth: oauth,
        appId: widget.adapter.appId,
      );
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      Navigator.of(context).pop((
        session: MyappSession(
          atk: oauth.st,
          openid: oauth.uuid,
          atkExpire: 30 * 86400,
          issuedAt: now,
          extra: {
            'appAccountId': game.appAccountId,
            'gameSession': game.session,
            'xiaomiNick': oauth.nick,
            'device': oauth.device.toJson(),
          },
        ),
        nickname: oauth.nick.isEmpty ? null : oauth.nick,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      _finishing = false;
    }
  }

  static String _randomState() {
    final rng = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('小米账号登录')),
      body: Column(
        children: [
          if (_progress < 1) LinearProgressIndicator(value: _progress),
          if (_error != null)
            Container(
              width: double.infinity,
              color: cs.errorContainer,
              padding: const EdgeInsets.all(10),
              child: Text(
                _error!,
                style: TextStyle(color: cs.onErrorContainer, fontSize: 12),
              ),
            ),
          Expanded(
            child: Stack(
              children: [
                WebViewWidget(controller: _controller),
                if (_finishing)
                  const ColoredBox(
                    color: Color(0x66000000),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
