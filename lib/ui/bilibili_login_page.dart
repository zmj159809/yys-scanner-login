import 'package:material_ui/material_ui.dart';

import '../channels/impl/bilibili_adapter.dart';
import '../core/protocol/bilibili_login.dart';
import '../core/protocol/ysdk_qq.dart';
import 'qr_code_view.dart';

class BilibiliLoginPage extends StatefulWidget {
  const BilibiliLoginPage({
    super.key,
    required this.adapter,
    required this.login,
  });

  final BilibiliAdapter adapter;
  final BilibiliLogin login;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required BilibiliAdapter adapter,
    required BilibiliLogin login,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => BilibiliLoginPage(adapter: adapter, login: login),
    ),
  );

  @override
  State<BilibiliLoginPage> createState() => _BilibiliLoginPageState();
}

class _BilibiliLoginPageState extends State<BilibiliLoginPage> {
  String? _qrContent;
  String _status = '正在获取二维码…';
  String? _error;
  bool _loading = true;
  bool get _isActive => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    _startLogin();
  }

  Future<void> _startLogin() async {
    setState(() {
      _qrContent = null;
      _status = '正在获取二维码…';
      _error = null;
      _loading = true;
    });
    try {
      final qr = await widget.login.generateQr(
        gameId: widget.adapter.biliGameId,
        appKey: widget.adapter.biliAppKey,
      );
      if (!_isActive) return;
      setState(() {
        _qrContent = qr.content;
        _status = '请用哔哩哔哩 App 扫码，并在手机上确认登录。';
        _loading = false;
      });

      final stopwatch = Stopwatch()..start();
      while (_isActive && stopwatch.elapsed < const Duration(minutes: 3)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!_isActive) return;
        if (stopwatch.elapsed >= const Duration(minutes: 3)) break;
        final result = await widget.login.pollQr(
          ticket: qr.ticket,
          gameId: widget.adapter.biliGameId,
          appKey: widget.adapter.biliAppKey,
          onWaiting: (status) {
            if (_isActive && status != _status) {
              setState(() => _status = status);
            }
          },
        );
        if (!mounted || !_isActive) return;
        if (result == null) continue;
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        final expiry = result.expiresAt ?? now + 30 * 86400;
        final session = MyappSession(
          atk: result.accessKey,
          openid: result.uid,
          atkExpire: (expiry - now).clamp(1, 30 * 86400),
          issuedAt: now,
        );
        Navigator.of(context)
            .pop((session: session, nickname: result.nickname));
        return;
      }
      if (_isActive) _fail('二维码已过期，请刷新后重试。');
    } catch (e) {
      if (_isActive) _fail(e.toString());
    }
  }

  void _fail(String message) {
    setState(() {
      _qrContent = null;
      _status = '未能完成哔哩哔哩扫码登录';
      _error = message;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('哔哩哔哩扫码登录')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_qrContent != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: cs.outlineVariant.withValues(alpha: 0.45),
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: QrCodeView(content: _qrContent!),
                      ),
                    ),
                  const SizedBox(height: 18),
                  Text(
                    _status,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_loading) ...[
                    const SizedBox(height: 16),
                    const CircularProgressIndicator(),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.error,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: _startLogin,
                      child: const Text('刷新二维码'),
                    ),
                  ],
                  const SizedBox(height: 16),
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('取消'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
