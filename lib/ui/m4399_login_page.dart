import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../channels/impl/m4399_adapter.dart';
import '../core/protocol/m4399_login.dart';
import '../core/protocol/ysdk_qq.dart';

class M4399LoginPage extends StatefulWidget {
  const M4399LoginPage({super.key, required this.adapter, required this.login});

  final M4399Adapter adapter;
  final M4399Login login;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required M4399Adapter adapter,
    required M4399Login login,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => M4399LoginPage(adapter: adapter, login: login),
    ),
  );

  @override
  State<M4399LoginPage> createState() => _M4399LoginPageState();
}

class _M4399LoginPageState extends State<M4399LoginPage> {
  late final WebViewController _controller;
  M4399Callback? _callback;
  bool _finishing = false;
  bool _started = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(M4399Login.ua)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onNavigationRequest: (request) {
            final cb = widget.login.parseCallback(request.url);
            if (cb != null) _callback = cb;
            return NavigationDecision.navigate;
          },
          onPageFinished: (url) {
            final cb = widget.login.parseCallback(url);
            if (cb != null) {
              _callback ??= cb;
              _readCallback();
            }
          },
          onWebResourceError: (e) {
            if (mounted) setState(() => _error = e.description);
          },
        ),
      );
    _start();
  }

  Future<void> _start() async {
    try {
      try {
        await WebViewCookieManager().clearCookies();
      } catch (_) {
        // 平台不支持时忽略；登录页仍会正常加载。
      }
      if (!mounted) return;
      final url = await widget.login.getLoginUrl(
        gameKey: widget.adapter.gameKey,
        bid: widget.adapter.entry.packageName,
        canal: M4399Adapter.id,
        sdkVersion: widget.adapter.sdkVersion,
        udid: widget.adapter.udid,
      );
      if (!mounted) return;
      _started = true;
      await _controller.loadRequest(Uri.parse(url));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  Future<void> _readCallback() async {
    if (_finishing) return;
    _finishing = true;
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        'document.body.innerText',
      );
      var text = raw.toString();
      if (text.startsWith('"') && text.endsWith('"')) {
        text = jsonDecode(text) as String;
      }
      final credential = widget.login.credentialFromBody(text);
      if (credential == null) {
        throw Exception('4399 回调页不是有效的登录 JSON');
      }
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      if (!mounted) return;
      Navigator.of(context).pop((
        session: MyappSession(
          atk: credential.state,
          openid: credential.uid,
          atkExpire: 30 * 86400,
          issuedAt: now,
          extra: {
            'accessToken': credential.accessToken,
            'refreshToken': _callback?.refreshToken ?? '',
            'uid': credential.uid,
            'callbackExpiredAt': _callback?.expiredAt,
            'callbackExpiresIn': _callback?.expiresIn,
          },
        ),
        nickname: credential.nick.isEmpty ? null : credential.nick,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      _finishing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('4399 账号登录')),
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
                if (_started)
                  WebViewWidget(controller: _controller)
                else
                  const Center(child: CircularProgressIndicator()),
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
