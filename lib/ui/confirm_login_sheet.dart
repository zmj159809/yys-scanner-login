import 'package:material_ui/material_ui.dart';

import '../channels/channel_adapter.dart';
import '../channels/impl/official_netease_adapter.dart';
import '../core/config/channel_config.dart';
import '../core/protocol/http.dart';
import '../core/protocol/netease_qr.dart';
import '../core/protocol/ysdk_qq.dart';
import '../core/util/json_value.dart';

/// 扫码后的二次确认弹窗（防误扫）。
///
/// **只有用户在这里明确确认，才会调用 confirm_login 真正登录。**
class ConfirmLoginSheet extends StatefulWidget {
  const ConfirmLoginSheet({
    super.key,
    required this.uuid,
    required this.adapter,
    required this.session,
    required this.config,
    required this.qr,
    this.nickname,
  });

  final String uuid;
  final ChannelAdapter adapter;
  final MyappSession session;
  final ChannelConfig config;
  final NeteaseQr qr;
  final String? nickname;

  static Future<bool?> show(
    BuildContext context, {
    required String uuid,
    required ChannelAdapter adapter,
    required MyappSession session,
    required ChannelConfig config,
    required NeteaseQr qr,
    String? nickname,
  }) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ConfirmLoginSheet(
        uuid: uuid,
        adapter: adapter,
        session: session,
        config: config,
        qr: qr,
        nickname: nickname,
      ),
    );
  }

  @override
  State<ConfirmLoginSheet> createState() => _ConfirmLoginSheetState();
}

class _ConfirmLoginSheetState extends State<ConfirmLoginSheet> {
  bool _running = false;
  bool? _ok;
  String _stage = '';
  String? _error;

  Future<void> _run() async {
    setState(() {
      _running = true;
      _error = null;
      _ok = null;
    });
    try {
      final Map<String, dynamic> res;
      if (widget.adapter case final OfficialNeteaseAdapter official) {
        res = await official.scanAndConfirm(
          uuid: widget.uuid,
          session: widget.session,
          onStage: (s) {
            if (mounted) setState(() => _stage = s);
          },
        );
      } else {
        setState(() => _stage = '换取 unisdk 登录数据 (uni_sauth)...');
        final channelData = await widget.adapter.buildChannelData(
          session: widget.session,
          gameId: widget.config.gameId,
          versions: widget.config.clientVersions,
        );

        setState(() => _stage = '扫码 (qrcode/scan)...');
        final scanned = await widget.qr.scan(
          uuid: widget.uuid,
          channelName: widget.adapter.loginChannel,
          gameId: widget.config.gameId,
          versions: widget.config.clientVersions,
        );
        final game = (scanned.json['qrcode_info'] as Map?)?['game'] as Map?;
        final alias = game?['game_alias']?.toString();
        if (alias != null && alias != widget.config.gameId) {
          throw ProtocolException('qrcode/scan', '二维码属于其它游戏: $alias');
        }

        setState(() => _stage = '确认登录 (confirm_login)...');
        res = await widget.qr.confirmLogin(
          channelData: channelData,
          uuid: widget.uuid,
          gameId: scanned.gameId,
        );
      }
      final code = asInt(res['code']);
      if (!mounted) return;
      setState(() {
        _running = false;
        // 上游：返回空字典也算成功。
        _ok = res.isEmpty || code == null || code == 200 || code == 0;
        _stage = _ok! ? '登录成功，请回到 PC 端查看。' : '服务端返回失败';
        if (!_ok!) _error = res.toString();
      });
    } on ProtocolException catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _ok = false;
        _stage = '失败于 ${e.stage}';
        _error = e.looksLikeSignatureError
            ? '${e.message}（疑似签名问题，请反馈）'
            : e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _ok = false;
        _stage = '失败';
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final who = widget.nickname ?? widget.session.openid;
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 4,
          bottom: 24 + MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '确认登录',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: cs.outlineVariant.withValues(alpha: 0.5),
                  width: 0.8,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.account_circle_outlined,
                        size: 20,
                        color: cs.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '账号：$who（${widget.adapter.displayName}）',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        Icons.qr_code_2_rounded,
                        size: 18,
                        color: cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '二维码 uuid：${widget.uuid}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                color: cs.errorContainer.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: cs.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '确认即把该游戏角色的登录权限交给出示二维码的一方。\n'
                      '不要给主播、代肝、共号等陌生人扫码；渠道服凭据泄露可能波及该渠道下所有游戏角色，'
                      '且改密后不一定立即失效。如确需短期托管，请开启游戏二级密码并至少每 3 天检查一次。',
                      style: TextStyle(
                        color: cs.onErrorContainer,
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (_running) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: const LinearProgressIndicator(minHeight: 4),
              ),
              const SizedBox(height: 10),
              Text(
                _stage,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ] else if (_ok != null) ...[
              Row(
                children: [
                  Icon(
                    _ok!
                        ? Icons.check_circle_rounded
                        : Icons.error_outline_rounded,
                    size: 20,
                    color: _ok! ? cs.primary : cs.error,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _stage,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: _ok! ? cs.primary : cs.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: cs.error, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(_ok),
                child: const Text('关闭'),
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _run,
                      child: const Text('确认登录'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
