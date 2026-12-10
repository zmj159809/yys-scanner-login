import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yys_scanner_login/ui/scanner_page.dart';

void main() {
  testWidgets(
    'ScannerPage shows live QR scanning and gallery import without manual paste UI',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: ScannerPage()));
      await tester.pumpAndSettle();

      expect(find.text('将 PC 端二维码放入取景框'), findsOneWidget);
      expect(find.textContaining('相机预览会自动识别'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('从相册选择二维码'),
        250,
        scrollable: find.descendant(
          of: find.byType(Scaffold),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('从相册选择二维码'), findsOneWidget);

      expect(find.byType(TextField), findsNothing);
      expect(find.text('手动粘贴'), findsNothing);
      expect(find.text('解析并继续'), findsNothing);
      expect(find.textContaining('三种方式'), findsNothing);
      expect(find.textContaining('手动粘贴'), findsNothing);
    },
  );
}
