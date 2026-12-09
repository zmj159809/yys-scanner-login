import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:zxing2/qrcode.dart';

/// 纯 Dart 二维码解码（zxing2），**不依赖闭源 MLKit**，与 GPLv3 兼容。
///
/// 实测要点（2026-12-09）：阴阳师 PC 二维码为 RGBA 透明底，
/// **必须先把透明像素合成到白底**，否则透明区域被当作黑色导致解码失败。
/// 中心头像 logo 遮挡不影响（EC 等级 M 的纠错足够）。
class QrImageDecoder {
  static Future<String?> decodeBytes(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final w = image.width;
    final h = image.height;
    final bd = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    if (bd == null) return null;

    final rgba = bd.buffer.asUint8List();
    final argb = Int32List(w * h);
    for (var i = 0; i < w * h; i++) {
      final o = i * 4;
      final a = rgba[o + 3];
      // alpha 合成到白底：c' = (c*a + 255*(255-a)) / 255
      final r = (rgba[o] * a + 255 * (255 - a)) ~/ 255;
      final g = (rgba[o + 1] * a + 255 * (255 - a)) ~/ 255;
      final b = (rgba[o + 2] * a + 255 * (255 - a)) ~/ 255;
      argb[i] = (0xff << 24) | (r << 16) | (g << 8) | b;
    }

    final source = RGBLuminanceSource(w, h, argb);
    final hints = DecodeHints()..put(DecodeHintType.tryHarder);
    for (final binarizer in [
      HybridBinarizer(source),
      GlobalHistogramBinarizer(source),
      HybridBinarizer(InvertedLuminanceSource(source)),
    ]) {
      try {
        final result = QRCodeReader().decode(BinaryBitmap(binarizer), hints: hints);
        if (result.text.isNotEmpty) return result.text;
      } catch (_) {
        // 换下一种二值化策略继续尝试。
      }
    }
    return null;
  }
}
