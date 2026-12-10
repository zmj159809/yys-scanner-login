import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/protocol/netease_qr.dart';
import '../core/qr/qr_image_decoder.dart';

/// 获取 PC 端登录二维码：
/// 1. 调起系统相机拍照后解码（`ACTION_IMAGE_CAPTURE`，本 App 无需 CAMERA 权限）；
/// 2. 从相册选择二维码截图后解码。
///
/// 解码走纯 Dart `zxing2`，100% 本机离线完成，不上传图片。
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  static Future<String?> open(BuildContext context) => Navigator.of(
    context,
  ).push<String>(MaterialPageRoute(builder: (_) => const ScannerPage()));

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  bool _busy = false;
  String? _error;

  void _accept(QrParseResult r) {
    if (!r.usable) {
      setState(() => _error = '未能从二维码中提取有效登录信息，请确认这是阴阳师 PC 端登录二维码。');
      return;
    }
    if (!r.strictMatch) {
      setState(() => _error = '格式与实测标准形态不同，已提取 uuid=${r.uuid}，请人工核对后再继续。');
    }
    Navigator.of(context).pop(r.uuid);
  }

  /// 取图并解码。[source] 为 camera 时调起系统相机拍照。
  ///
  /// 走 `ACTION_IMAGE_CAPTURE` 交给系统相机 App，本 App 无需声明 CAMERA 权限。
  /// 限制最长边 1920：纯 Dart 解码整幅像素，原图过大既慢又占内存，
  /// 而 1920 对二维码识别绰绰有余。
  Future<void> _pick(ImageSource source) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(
        source: source,
        maxWidth: 1920,
        maxHeight: 1920,
      );
      if (file == null) {
        if (mounted) setState(() => _busy = false);
        return;
      }
      final bytes = await file.readAsBytes();
      final text = await QrImageDecoder.decodeBytes(bytes);
      if (!mounted) return;
      if (text == null) {
        setState(() {
          _busy = false;
          _error = source == ImageSource.camera
              ? '照片里未识别到二维码。请对准 PC 屏幕上的二维码重拍'
                    '（尽量避开反光与摩尔纹），或改用相册选图。'
              : '图片中未识别到二维码，请确认截图清晰且包含完整二维码后重试。';
        });
        return;
      }
      _accept(NeteaseQr.parse(text));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '取图或解码失败: $e';
        });
      }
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
                    '支持系统相机拍照或从相册导入截图，图片仅在本地离线解码。',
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
          _ScanActionCard(
            icon: Icons.photo_camera_outlined,
            title: '打开相机拍照识别',
            subtitle: '直接对准 PC 屏幕拍摄登录二维码，无需授予相机权限',
            primary: true,
            enabled: !_busy,
            onTap: () => _pick(ImageSource.camera),
          ),
          const SizedBox(height: 12),
          _ScanActionCard(
            icon: Icons.photo_library_outlined,
            title: '从相册选择二维码',
            subtitle: '导入已保存的 PC 端二维码截图进行离线识别',
            primary: false,
            enabled: !_busy,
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
                    '拍照建议：保持二维码完整清晰、尽量避开屏幕反光与摩尔纹，识别后会先弹出二次确认再执行登录。',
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
                Icon(
                  Icons.chevron_right_rounded,
                  color: subColor,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
