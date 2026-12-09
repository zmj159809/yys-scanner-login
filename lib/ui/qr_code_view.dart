import 'package:material_ui/material_ui.dart';
import 'package:zxing2/qrcode.dart' show Encoder, ErrorCorrectionLevel;

class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.content, this.size = 280});

  final String content;
  final double size;

  @override
  Widget build(BuildContext context) {
    final matrix = Encoder.encode(content, ErrorCorrectionLevel.m).matrix!;
    return Semantics(
      label: 'Bilibili 登录二维码',
      image: true,
      child: CustomPaint(
        size: Size.square(size),
        painter: _QrPainter(matrix),
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.matrix);

  final dynamic matrix;

  @override
  void paint(Canvas canvas, Size size) {
    const quietZone = 4;
    final dimension = matrix.width + quietZone * 2;
    final cell = size.width / dimension;
    canvas.drawColor(Colors.white, BlendMode.src);
    final paint = Paint()..color = Colors.black;
    for (var y = 0; y < matrix.height; y++) {
      for (var x = 0; x < matrix.width; x++) {
        if (matrix.get(x, y) == 1) {
          canvas.drawRect(
            Rect.fromLTWH(
              (x + quietZone) * cell,
              (y + quietZone) * cell,
              cell,
              cell,
            ),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter oldDelegate) => oldDelegate.matrix != matrix;
}
