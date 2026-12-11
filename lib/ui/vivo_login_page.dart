import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../channels/impl/vivo_adapter.dart';
import '../core/protocol/vivo_login.dart';
import '../core/protocol/ysdk_qq.dart';

class VivoLoginPage extends StatefulWidget {
  const VivoLoginPage({super.key, required this.adapter, required this.login});

  final VivoAdapter adapter;
  final VivoLogin login;

  static const loginUrl =
      'https://passport.vivo.com.cn/#/login?client_id=67'
      '&redirect_uri=https%3A%2F%2Fjoint.vivo.com.cn%2Fgame-subaccount-login%3Ffrom%3Dlogin';

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required VivoAdapter adapter,
    required VivoLogin login,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => VivoLoginPage(adapter: adapter, login: login),
    ),
  );

  @override
  State<VivoLoginPage> createState() => _VivoLoginPageState();
}

class _VivoLoginPageState extends State<VivoLoginPage> {
  late final WebViewController _controller;
  bool _finishing = false;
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
            if (uri != null &&
                uri.host == 'joint.vivo.com.cn' &&
                uri.path.replaceAll(RegExp(r'/+$'), '') ==
                    '/game-subaccount-login') {
              _finish();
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
      // 平台不支持时忽略；登录页仍会正常加载。
    }
    if (!mounted) return;
    await _controller.loadRequest(Uri.parse(VivoLoginPage.loginUrl));
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    setState(() => _error = null);
    try {
      final cookies = await WebViewCookieManager().getCookies(
        domain: Uri.parse('https://joint.vivo.com.cn'),
      );
      final cookieHeader = cookies
          .map((c) => '${c.name}=${c.value}')
          .join('; ');
      if (cookieHeader.isEmpty) {
        throw Exception('未获取到 vivo 登录 Cookie，请重新登录');
      }
      final account = await widget.login.fetchAccount(
        cookieHeader: cookieHeader,
        gamePackage: widget.adapter.gamePackage,
      );
      final selected = await _selectSubAccount(account);
      if (selected == null) {
        _finishing = false;
        if (mounted) {
          await _controller.loadRequest(Uri.parse(VivoLoginPage.loginUrl));
        }
        return;
      }
      final token = await widget.login.openSubAccount(
        cookieHeader: cookieHeader,
        gamePackage: widget.adapter.gamePackage,
        subOpenId: selected.subOpenId,
      );
      if (!mounted) return;
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final nick = account.nickName.isEmpty
          ? selected.nickName
          : '${account.nickName}-${selected.nickName}';
      Navigator.of(context).pop((
        session: MyappSession(
          atk: token,
          openid: selected.subOpenId,
          atkExpire: 7 * 86400,
          issuedAt: now,
          extra: {
            'cookieHeader': cookieHeader,
            'parentOpenId': account.openId,
            'vivoNick': nick,
          },
        ),
        nickname: nick,
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
      _finishing = false;
    }
  }

  Future<VivoSubAccount?> _selectSubAccount(VivoAccount account) async {
    if (account.subAccounts.length == 1) return account.preferred;
    return showDialog<VivoSubAccount>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择 vivo 小号'),
        children: [
          for (final sub in account.subAccounts)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(sub),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  '${sub.nickName}（${sub.subOpenId}）'
                  '${sub.lastLogin ? ' · 最近登录' : ''}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('vivo 账号登录')),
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
