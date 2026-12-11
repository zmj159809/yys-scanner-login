import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/protocol/qr_login.dart';
import '../core/protocol/ysdk_qq.dart';
import 'qr_code_view.dart';

/// 通用账号二维码登录页（微信 / 荣耀 / 华为）。
class QrLoginPage extends StatefulWidget {
  const QrLoginPage({
    super.key,
    required this.title,
    required this.instruction,
    required this.flow,
  });

  final String title;
  final String instruction;
  final QrLoginFlow flow;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required QrLoginFlow flow,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => QrLoginPage(
        title: flow.title,
        instruction: flow.instruction,
        flow: flow,
      ),
    ),
  );

  @override
  State<QrLoginPage> createState() => _QrLoginPageState();
}

class _QrLoginPageState extends State<QrLoginPage> {
  QrLoginChallenge? _challenge;
  String _status = '正在获取二维码…';
  String? _error;
  bool _loading = true;
  int _generation = 0;

  bool get _isActive => mounted && (ModalRoute.of(context)?.isCurrent ?? false);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    final generation = ++_generation;
    setState(() {
      _challenge = null;
      _status = '正在获取二维码…';
      _error = null;
      _loading = true;
    });
    try {
      final challenge = await widget.flow.start();
      if (!_isActive || generation != _generation) return;
      setState(() {
        _challenge = challenge;
        _loading = false;
        _status = '请使用对应 App 扫码，并在手机上确认。';
      });
      final stopwatch = Stopwatch()..start();
      while (_isActive &&
          generation == _generation &&
          stopwatch.elapsed < const Duration(minutes: 3)) {
        final r = await widget.flow.poll(
          challenge,
          onStage: (message) {
            if (!mounted || generation != _generation) return;
            if (message != _status) setState(() => _status = message);
          },
        );
        if (!_isActive || generation != _generation) return;
        switch (r.status) {
          case QrPollStatus.success:
            if (!mounted) return;
            Navigator.of(context)
                .pop((session: r.session!, nickname: r.nickname));
            return;
          case QrPollStatus.failed:
          case QrPollStatus.expired:
            _fail(r.message ?? '登录失败，请刷新二维码');
            return;
          case QrPollStatus.waiting:
          case QrPollStatus.scanned:
            final message = r.message ?? _status;
            if (message != _status) setState(() => _status = message);
        }
        if (_isActive && generation == _generation) {
          await Future<void>.delayed(widget.flow.pollInterval);
        }
      }
      if (_isActive && generation == _generation) {
        _fail('二维码已过期，请刷新后重试。');
      }
    } catch (e) {
      if (_isActive && generation == _generation) _fail(e.toString());
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _status = '未能完成扫码登录';
      _error = message;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final challenge = _challenge;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.instruction,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 16),
                  if (challenge != null)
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
                        child: challenge.content != null
                            ? QrCodeView(content: challenge.content!)
                            : _QrImage(base64Text: challenge.imageBase64!),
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
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(onPressed: _start, child: const Text('刷新二维码')),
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

class _QrImage extends StatelessWidget {
  const _QrImage({required this.base64Text});

  final String base64Text;

  @override
  Widget build(BuildContext context) {
    try {
      return Image.memory(
        base64Decode(base64Text),
        width: 280,
        height: 280,
        fit: BoxFit.contain,
        gaplessPlayback: true,
      );
    } catch (_) {
      return const SizedBox(
        width: 280,
        height: 280,
        child: Center(child: Text('二维码图片解析失败')),
      );
    }
  }
}
