import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// 荣耀 OAuth 授权页：用于账号二维码登录后，游戏包尚未授权时的网页兜底授权。
class HonorOAuthPage extends StatefulWidget {
  const HonorOAuthPage({
    super.key,
    required this.url,
    required this.expectedState,
  });

  final String url;
  final String expectedState;

  static Future<String?> open(
    BuildContext context, {
    required String url,
    required String expectedState,
  }) => Navigator.of(context).push<String>(
    MaterialPageRoute(
      builder: (_) => HonorOAuthPage(url: url, expectedState: expectedState),
    ),
  );

  @override
  State<HonorOAuthPage> createState() => _HonorOAuthPageState();
}

class _HonorOAuthPageState extends State<HonorOAuthPage> {
  late final WebViewController _controller;
  bool _handled = false;
  double _progress = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36',
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onNavigationRequest: (request) {
            final uri = Uri.tryParse(request.url);
            if (uri != null && uri.scheme.toLowerCase() == 'honorid') {
              _finish(uri);
              return NavigationDecision.prevent;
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
      // 平台不支持时忽略；授权页仍会正常加载。
    }
    if (!mounted) return;
    await _controller.loadRequest(Uri.parse(widget.url));
  }

  void _finish(Uri uri) {
    if (_handled) return;
    final code = uri.queryParameters['code'] ?? '';
    final state = uri.queryParameters['state'] ?? '';
    if (code.isEmpty) {
      if (mounted) setState(() => _error = '荣耀授权页未返回 code');
      return;
    }
    if (state != widget.expectedState) {
      if (mounted) setState(() => _error = '荣耀授权回调 state 校验失败，请重试');
      return;
    }
    _handled = true;
    Navigator.of(context).pop(code);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('荣耀账号授权')),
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
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
