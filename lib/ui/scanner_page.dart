import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../core/protocol/netease_qr.dart';
import '../core/qr/qr_image_decoder.dart';

/// 使用实时相机预览或相册图片识别 PC 端登录二维码。
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  static Future<QrParseResult?> open(BuildContext context) => Navigator.of(
    context,
  ).push<QrParseResult>(MaterialPageRoute(builder: (_) => const ScannerPage()));

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  bool _busy = false;
  String? _error;
  QrParseResult? _unverified;
  late final MobileScannerController _cameraController =
      MobileScannerController(
        formats: const [BarcodeFormat.qrCode],
        detectionSpeed: DetectionSpeed.noDuplicates,
      );

  /// 处理一次解析结果。
  ///
  /// 标准网易二维码直接返回；非标准格式必须停留在当前页，等用户单独点
  /// 「仍然继续」后才允许进入确认登录流程，避免「扫到就确认」。
  Future<void> _handleResult(
    QrParseResult r, {
    required bool fromGallery,
  }) async {
    if (!mounted) return;
    if (!r.usable) {
      setState(() {
        _busy = false;
        _error = '未能从二维码中提取有效登录信息，请确认这是阴阳师 PC 端登录二维码。';
      });
      if (fromGallery) await _resumeCamera();
      return;
    }
    if (!r.strictMatch) {
      await _pauseForReview(r);
      return;
    }
    setState(() => _busy = true);
    if (!mounted) return;
    Navigator.of(context).pop(r);
  }

  Future<void> _pauseForReview(QrParseResult r) async {
    // 先置 busy，防止相机在 stop 完成前再次回调 _onDetect 造成重复处理。
    if (mounted) setState(() => _busy = true);
    try {
      await _cameraController.stop();
    } catch (_) {
      // 相机未运行时 stop 也可能抛错，忽略即可。
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _unverified = r;
      _error = null;
    });
    final source = [
      r.host,
      r.path,
    ].whereType<String>().where((part) => part.isNotEmpty).join();
    final proceed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        final cs = theme.colorScheme;
        return AlertDialog(
          icon: Icon(Icons.gpp_bad_outlined, color: cs.error),
          title: const Text('二维码来源无法验证'),
          content: Text(
            '这不是标准的网易 PC 端登录二维码格式。\n'
            '识别到的地址：${source.isEmpty ? '未知' : source}\n\n'
            '请勿扫描陌生人发来的二维码。只有确认这张码是你本人电脑刚刚生成时，才应继续。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: const Text('仍然继续'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('重新扫描'),
            ),
          ],
        );
      },
    );
    if (!mounted) return;
    if (proceed != true) {
      _rescan();
      return;
    }
    setState(() => _busy = true);
    Navigator.of(context).pop(r);
  }

  void _rescan() {
    setState(() {
      _unverified = null;
      _busy = false;
      _error = null;
    });
    _resumeCamera();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_busy || _unverified != null) return;
    String? raw;
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.isNotEmpty) {
        raw = value;
        break;
      }
    }
    if (raw == null || raw.isEmpty) return;
    _handleResult(NeteaseQr.parse(raw), fromGallery: false);
  }

  void _onCameraError(Object error, StackTrace stackTrace) {
    if (!mounted) return;
    setState(() => _error = '无法启动相机，请检查相机权限后重试。\n$error');
  }

  @override
  void dispose() {
    _cameraController.dispose();
    super.dispose();
  }

  /// 从相册取图并离线解码。限制最长边 1920，控制解码时间和内存占用。
  Future<void> _pick(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _unverified = null;
    });
    try {
      await _cameraController.stop();
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (file == null) {
        if (mounted) setState(() => _busy = false);
        await _resumeCamera();
        return;
      }
      final bytes = await file.readAsBytes();
      final text = await QrImageDecoder.decodeBytes(bytes);
      if (!mounted) return;
      if (text == null) {
        setState(() {
          _busy = false;
          _error = '图片中未识别到二维码，请确认截图清晰且包含完整二维码后重试。';
        });
        await _resumeCamera();
        return;
      }
      // 先释放 _busy，再交给 _handleResult；否则相册识别结果会被 busy 检查吞掉，
      // 页面会永远停在「正在本地识别二维码…」。
      if (!mounted) return;
      setState(() => _busy = false);
      await _handleResult(NeteaseQr.parse(text), fromGallery: true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '选择图片或解码失败: $e';
        });
        await _resumeCamera();
      }
    }
  }

  Future<void> _resumeCamera() async {
    try {
      await _cameraController.start();
    } catch (_) {
      // MobileScanner reports camera errors through onDetectError.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('获取登录二维码')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.7),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Icon(
                      Icons.qr_code_scanner_rounded,
                      size: 32,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '识别 PC 端登录二维码',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '相机预览会自动识别 PC 端二维码。也可以从相册导入截图，图片仅在本地识别。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Card(
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              height: 360,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  MobileScanner(
                    controller: _cameraController,
                    onDetect: _onDetect,
                    onDetectError: _onCameraError,
                    errorBuilder: (context, error) => Center(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          '相机不可用，请检查相机权限后重试。\n$error',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: Center(
                      child: Container(
                        width: 240,
                        height: 240,
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.white, width: 2.5),
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                  const Positioned(
                    left: 12,
                    right: 12,
                    bottom: 12,
                    child: IgnorePointer(
                      child: Text(
                        '将 PC 端二维码放入取景框',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: Colors.white,
                          shadows: [Shadow(blurRadius: 8, color: Colors.black)],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          _ScanActionCard(
            icon: Icons.photo_library_outlined,
            title: '从相册选择二维码',
            subtitle: '导入已保存的 PC 端二维码截图进行离线识别',
            primary: false,
            enabled: !_busy && _unverified == null,
            onTap: () => _pick(ImageSource.gallery),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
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
                        Text(
                          '正在本地识别二维码…',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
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
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cs.errorContainer.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 20,
                    color: cs.onErrorContainer,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onErrorContainer,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.tips_and_updates_outlined,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '识别成功后会返回应用并弹出确认登录面板，展示服务端核验的游戏与二维码生成端。'
                    '只有在面板中确认后才会向游戏发送登录请求。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ScanActionCard extends StatelessWidget {
  const _ScanActionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.primary,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool primary;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    final bgColor = primary ? cs.primary : theme.cardTheme.color ?? cs.surface;
    final fgColor = primary ? cs.onPrimary : cs.onSurface;
    final subColor = primary
        ? cs.onPrimary.withValues(alpha: 0.82)
        : cs.onSurfaceVariant;
    final badgeBg = primary
        ? cs.onPrimary.withValues(alpha: 0.16)
        : cs.primaryContainer.withValues(alpha: 0.7);
    final badgeFg = primary ? cs.onPrimary : cs.onPrimaryContainer;

    return Opacity(
      opacity: enabled ? 1 : 0.55,
      child: Material(
        color: bgColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: primary
              ? BorderSide.none
              : BorderSide(
                  color: cs.outlineVariant.withValues(alpha: 0.75),
                  width: 0.9,
                ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: badgeBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(icon, color: badgeFg, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: fgColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: subColor,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: subColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
