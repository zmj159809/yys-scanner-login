import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/protocol/ysdk_qq.dart';

/// QQ OAuth 登录页。拦截 `auth://tauth.qq.com/?code=` 或
/// `imgcache.qq.com/.../proxy.htm#access_token=` 后回传 [QqCallback]。
///
/// 选用官方 `webview_flutter` 而非计划里写的 `flutter_inappwebview`：
/// 后者 android 实现 1.1.3 仍使用 `getDefaultProguardFile('proguard-android.txt')`，
/// 该 API 在 Flutter 3.50 模板自带的 **AGP 9.3.1** 中已被移除，导致构建直接失败；
/// 且 6.1.5 已是最新版，无可升级的修复版本。官方插件维护更及时。
///
/// Cookie 隔离（IMPLEMENTATION_PLAN §4 坑位 2）：Android 的 CookieManager 是
/// 全局单例，打开前先清空，避免上一个账号的会话串进来。
class QqOAuthPage extends StatefulWidget {
  const QqOAuthPage({super.key, required this.loginUrl});

  final String loginUrl;

  static const _mobileUA =
      'Mozilla/5.0 (Linux; Android 12; M2102K1AC) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  static Future<QqCallback?> open(BuildContext context, String loginUrl) async {
    try {
      await WebViewCookieManager().clearCookies();
    } catch (_) {
      // 平台不支持时忽略。
    }
    if (!context.mounted) return null;
    return Navigator.of(context).push<QqCallback>(
      MaterialPageRoute(builder: (_) => QqOAuthPage(loginUrl: loginUrl)),
    );
  }

  @override
  State<QqOAuthPage> createState() => _QqOAuthPageState();
}

class _QqOAuthPageState extends State<QqOAuthPage> {
  late final WebViewController _controller;
  bool _done = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setUserAgent(QqOAuthPage._mobileUA)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p / 100.0);
          },
          onNavigationRequest: (request) {
            final cb = YsdkQq.parseCallback(request.url);
            if (cb != null) {
              _finish(cb);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.loginUrl));
  }

  void _finish(QqCallback cb) {
    if (_done) return;
    _done = true;
    if (mounted) Navigator.of(context).pop(cb);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('应用宝 QQ 登录')),
      body: Column(
        children: [
          if (_progress < 1.0) LinearProgressIndicator(value: _progress),
          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}
