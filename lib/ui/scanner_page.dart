import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../core/protocol/netease_qr.dart';
import '../core/qr/qr_image_decoder.dart';

/// 取二维码内容：相册选图解码，或手动粘贴。
///
/// 首版先做相册 + 手动输入两条路（足以打通端到端）；
/// 相机实时扫码留到后续接入，避免引入需要 NDK 的原生依赖。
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

  Future<void> _pickImage() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) {
        setState(() => _busy = false);
        return;
      }
      final bytes = await file.readAsBytes();
      final text = await QrImageDecoder.decodeBytes(bytes);
      if (!mounted) return;
      if (text == null) {
        setState(() {
          _busy = false;
          _error = '图片中未识别到二维码。可改用手动粘贴。';
        });
        return;
      }
      _accept(NeteaseQr.parse(text));
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '选图/解码失败: $e';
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
              '在 PC 端阴阳师登录界面截图二维码，然后从相册选择；'
              '或直接粘贴二维码内容 / uuid。',
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _busy ? null : _pickImage,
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
