import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'ui/home_page.dart';

void main() {
  runApp(const ProviderScope(child: YysScannerApp()));
}

class YysScannerApp extends StatelessWidget {
  const YysScannerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '阴阳师扫码登录',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: const Color(0xFF5C6BC0),
      ),
      home: const HomePage(),
    );
  }
}
