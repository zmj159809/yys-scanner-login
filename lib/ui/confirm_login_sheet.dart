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
/// 打开后先调用 `qrcode/scan` 核对二维码属于哪个游戏、由哪类客户端生成，
/// 再把服务端返回的信息展示给用户。**只有用户在这里明确确认，才会调用
/// confirm_login 真正登录。**
class ConfirmLoginSheet extends StatefulWidget {
  const ConfirmLoginSheet({
    super.key,
    required this.qrCode,
    required this.adapter,
    required this.session,
    required this.config,
    required this.qr,
    this.nickname,
  });

  final QrParseResult qrCode;
  final ChannelAdapter adapter;
  final MyappSession session;
  final ChannelConfig config;
  final NeteaseQr qr;
  final String? nickname;

  String get uuid => qrCode.uuid!;

  static Future<bool?> show(
    BuildContext context, {
    required QrParseResult qrCode,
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
        qrCode: qrCode,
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
  bool _preparing = true;
  String _prepareStage = '正在核对二维码…';
  String? _prepareError;

  bool _running = false;
  bool? _ok;
  String _stage = '';
  String? _error;

  QrScanInfo? _info;
  Map<String, Object?>? _channelData;
  String? _confirmGameId;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      final QrScanInfo info;
      if (widget.adapter case final OfficialNeteaseAdapter official) {
        _setPrepareStage('正在核对二维码…');
        final scanned = await official.scanQr(widget.uuid);
        info = QrScanInfo.fromJson(scanned);
        final alias = info.gameAlias?.trim();
        if (alias == null || alias.isEmpty) {
          throw ProtocolException(
            'qrcode/scan',
            '服务端未返回游戏身份信息，无法确认二维码来源，禁止登录',
          );
        }
        if (!info.matchesGameAlias(official.gameId)) {
          final targetLabel = info.gameName != null
              ? '${info.gameName}（$alias）'
              : alias;
          throw ProtocolException(
            'qrcode/scan',
            '二维码属于其它游戏：$targetLabel，当前选择为《${widget.config.name}》（${widget.config.gameId}）。请返回首页从左侧边栏切换游戏后，重新选号扫码。',
          );
        }
      } else {
        _setPrepareStage('正在获取渠道凭据…');
        final channelData = await widget.adapter.buildChannelData(
          session: widget.session,
          gameId: widget.config.gameId,
          versions: widget.config.clientVersions,
        );
        _setPrepareStage('正在核对二维码…');
        final scanned = await widget.qr.scan(
          uuid: widget.uuid,
          channelName: widget.adapter.loginChannel,
          gameId: widget.config.gameId,
          versions: widget.config.clientVersions,
        );
        info = QrScanInfo.fromJson(scanned.json);
        final alias = info.gameAlias?.trim();
        if (alias == null || alias.isEmpty) {
          throw ProtocolException(
            'qrcode/scan',
            '服务端未返回游戏身份信息，无法确认二维码来源，禁止登录',
          );
        }
        if (alias != widget.config.gameId) {
          final targetLabel = info.gameName != null
              ? '${info.gameName}（$alias）'
              : alias;
          throw ProtocolException(
            'qrcode/scan',
            '二维码属于其它游戏：$targetLabel，当前选择为《${widget.config.name}》（${widget.config.gameId}）。请返回首页从左侧边栏切换游戏后，重新选号扫码。',
          );
        }
        _channelData = channelData;
        _confirmGameId = scanned.gameId;
      }
      if (!mounted) return;
      setState(() {
        _info = info;
        _preparing = false;
        _prepareError = null;
      });
    } on ProtocolException catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _prepareError = _describePrepareError(e);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _preparing = false;
        _prepareError = _describePrepareError(e);
      });
    }
  }

  void _setPrepareStage(String value) {
    if (mounted) setState(() => _prepareStage = value);
  }

  Future<void> _run() async {
    if (_preparing || _prepareError != null || _running) return;
    setState(() {
      _running = true;
      _error = null;
      _ok = null;
    });
    try {
      final Map<String, dynamic> res;
      if (widget.adapter case final OfficialNeteaseAdapter official) {
        res = await official.confirmScanned(
          uuid: widget.uuid,
          session: widget.session,
          onStage: (stage) {
            if (mounted) setState(() => _stage = stage);
          },
        );
      } else {
        final channelData = _channelData;
        final gameId = _confirmGameId;
        if (channelData == null || gameId == null) {
          throw ProtocolException('confirm_login', '二维码核验信息缺失，请重新扫码');
        }
        setState(() => _stage = '确认登录 (confirm_login)...');
        res = await widget.qr.confirmLogin(
          channelData: channelData,
          uuid: widget.uuid,
          gameId: gameId,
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
        _error = _redact(
          e.looksLikeSignatureError ? '${e.message}（疑似签名问题，请反馈）' : e.message,
        );
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _ok = false;
        _stage = '失败';
        _error = _redact(e.toString());
      });
    }
  }

  /// 网络错误里可能带完整请求 URL（含一次性 uuid），展示前统一脱敏。
  String _redact(String text) => text.replaceAll(widget.uuid, '******');

  /// 把 prepare 阶段的异常整理成「人话 + 可排障」文本。
  ///
  /// **真机实测坑**：早期版本只展示 `message`，"user unactivated" 这类
  /// 服务端状态既看不出是哪个接口返回的（`uni_sauth` / `qrcode/scan`），
  /// 也拿不到状态码和原始报文，无法定位。这里统一附带阶段、状态码与 raw。
  String _describePrepareError(Object error) {
    if (error is! ProtocolException) return _redact(error.toString());
    final buffer = StringBuffer(
      error.looksLikeSignatureError
          ? '${error.message}（疑似签名问题，请反馈）'
          : error.message,
    );
    final hint = _prepareHint(error);
    if (hint != null) buffer.write('\n$hint');
    buffer.write(
      '\n渠道：${widget.adapter.displayName}（${widget.adapter.adapterId}）',
    );
    buffer.write('\n阶段：${error.stage}');
    if (error.code != null) {
      buffer.write(' · code=${error.code}');
      if (error.subcode != null) buffer.write(' subcode=${error.subcode}');
    }
    final raw = error.raw;
    if (raw != null && raw.trim().isNotEmpty) {
      buffer.write('\n原始响应：${_clipRaw(raw)}');
    }
    return _redact(buffer.toString());
  }

  /// 常见服务端状态的中文提示；未知状态原样展示，便于继续排障。
  String? _prepareHint(ProtocolException e) {
    final message = e.message.toLowerCase();
    if (e.code == 1345 || message.contains('二维码已过期')) {
      return 'PC 端二维码已过期，请在电脑上重新打开登录二维码后再扫。';
    }
    if (message.contains('unactivated')) {
      return '网易侧判定该账号未激活：请确认用的是该渠道下已在官方客户端登录过'
          '${widget.config.name}的账号；否则请先在渠道官方客户端登录一次该游戏再试。';
    }
    return null;
  }

  static String _clipRaw(String raw, [int limit = 240]) {
    final compact = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (compact.length <= limit) return compact;
    return '${compact.substring(0, limit)}…';
  }

  String get _gameLabel {
    final name = _info?.gameName;
    final alias = _info?.gameAlias;
    if (name != null && alias != null) return '$name（$alias）';
    return name ?? alias ?? '未知';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final who = widget.nickname ?? widget.session.openid;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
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
            if (_preparing) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: cs.primary,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _prepareStage,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: const LinearProgressIndicator(minHeight: 4),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('取消'),
              ),
            ] else if (_prepareError != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: cs.errorContainer.withValues(alpha: 0.85),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 20,
                          color: cs.onErrorContainer,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            '无法核验二维码',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: cs.onErrorContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _prepareError!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('关闭'),
              ),
            ] else ...[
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
              const SizedBox(height: 12),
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
                          Icons.verified_user_outlined,
                          size: 20,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '服务端核验结果',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _InfoRow(label: '游戏', value: _gameLabel),
                    _InfoRow(
                      label: '二维码生成端',
                      value: _info?.qrcodeChannelName ?? '服务端未返回',
                    ),
                    if (_info?.deviceName != null)
                      _InfoRow(label: '设备', value: _info!.deviceName!),
                    if (_info?.sourceIp != null)
                      _InfoRow(label: '来源 IP', value: _info!.sourceIp!),
                    _InfoRow(label: '游戏 ID', value: _info?.gameId ?? '-'),
                    const SizedBox(height: 8),
                    Text(
                      '服务端只能确认游戏和生成端类型，无法确认具体是哪台电脑。'
                      '请确认你刚刚在本人电脑上打开过登录二维码。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              if (!widget.qrCode.strictMatch) ...[
                const SizedBox(height: 12),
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
                        Icons.gpp_bad_outlined,
                        size: 20,
                        color: cs.onErrorContainer,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '此二维码不符合网易官方标准格式（识别到 '
                          '${widget.qrCode.host ?? '未知域名'}'
                          '${widget.qrCode.path ?? ''}）。'
                          '你已选择继续，请再次确认它来自你本人的电脑。',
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
              ],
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
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
