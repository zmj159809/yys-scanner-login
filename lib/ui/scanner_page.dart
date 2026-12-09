import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/protocol/netease_qr.dart';
import '../core/qr/qr_image_decoder.dart';

/// 取二维码内容，三条路：
/// 1. **调起系统相机拍照**后解码（`ACTION_IMAGE_CAPTURE`，本 App 无需 CAMERA 权限）；
/// 2. 相册选图解码；
/// 3. 手动粘贴二维码内容或纯数字 uuid。
///
/// 解码走纯 Dart `zxing2`，不引入闭源 MLKit 或需要 NDK 的原生依赖。
/// App 内实时取景扫码（camera 插件逐帧解码）尚未接入，如有需要可后续追加。
class ScannerPage extends StatefulWidget {
  const ScannerPage({super.key});

  static Future<String?> open(BuildContext context) => Navigator.of(context).push<String>(
        MaterialPageRoute(builder: (_) => const ScannerPage()),
      );

  @override
  State<ScannerPage> createState() => _ScannerPageState();
}

class _ScannerPageState extends State<ScannerPage> {
  final _controller = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _accept(QrParseResult r) {
    if (!r.usable) {
      setState(() => _error = '未能从内容中提取 uuid，请确认这是阴阳师 PC 端登录二维码。');
      return;
    }
    if (!r.strictMatch) {
      setState(() => _error = '格式与实测标准形态不同，已提取 uuid=${r.uuid}，请人工核对后再继续。');
    }
    Navigator.of(context).pop(r.uuid);
  }

  /// 取图并解码。[source] 为 camera 时调起**系统相机**拍照。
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
                  '（尽量避开反光与摩尔纹），或改用相册 / 手动粘贴。'
              : '图片中未识别到二维码。可改用手动粘贴。';
        });
        return;
      }
      _accept(NeteaseQr.parse(text));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '取图/解码失败: $e';
        });
      }
    }
  }

  void _submitText() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    // 允许直接粘贴纯数字 uuid。
    if (RegExp(r'^\d{6,}$').hasMatch(text)) {
      Navigator.of(context).pop(text);
      return;
    }
    _accept(NeteaseQr.parse(text));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('获取登录二维码')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '三种方式任选：\n'
              '① 打开相机，直接拍 PC 屏幕上的二维码；\n'
              '② 先在 PC 端截图，再从相册选择；\n'
              '③ 直接粘贴二维码内容或 uuid。',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.camera),
              icon: const Icon(Icons.photo_camera_outlined),
              label: const Text('打开相机拍照识别'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _pick(ImageSource.gallery),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('从相册选择二维码'),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _controller,
              maxLines: 3,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                labelText: '手动粘贴',
                hintText: 'https://service.mkey.163.com/mpay/api/qrcode/scan?uuid=...',
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: _submitText, child: const Text('解析并继续')),
            if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: LinearProgressIndicator()),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
    );
  }
}
