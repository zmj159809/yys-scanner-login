import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yys_scanner_login/channels/impl/bilibili_adapter.dart';
import 'package:yys_scanner_login/channels/impl/myapp_qq_adapter.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';
import 'package:yys_scanner_login/core/device/device_profile.dart';
import 'package:yys_scanner_login/core/protocol/ysdk_qq.dart';
import 'package:yys_scanner_login/core/storage/account_vault.dart';
import 'package:yys_scanner_login/providers.dart';
import 'package:yys_scanner_login/ui/home_page.dart';

void main() {
  testWidgets('switches restored channel accounts without authorizing again', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({});
    final vault = AccountVault();
    await vault.saveSession(
      adapterId: MyappQqAdapter.id,
      session: MyappSession(
        atk: 'qq-token',
        openid: 'qq-account',
        atkExpire: 3600,
        issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      ),
      nickname: 'QQ 测试账号',
    );
    await vault.saveSession(
      adapterId: BilibiliAdapter.id,
      session: const MyappSession(
        atk: 'bili-token',
        openid: 'bili-account',
        atkExpire: 0,
        issuedAt: 0,
      ),
      nickname: '哔哩哔哩测试账号',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          configProvider.overrideWith(
            (ref) => const ChannelConfig(
              gameId: 'g37',
              logKey: '',
              channels: {
                'myapp': ChannelEntry(
                  appChannel: 'myapp',
                  packageName: '',
                  logKey: '',
                ),
                BilibiliAdapter.id: ChannelEntry(
                  appChannel: BilibiliAdapter.id,
                  packageName: '',
                  logKey: '',
                ),
              },
              clientVersions: ClientVersions(gv: '', gvn: '', cv: ''),
            ),
          ),
          deviceProvider.overrideWith(
            (ref) => const DeviceProfile(udid: 'test'),
          ),
          vaultProvider.overrideWithValue(vault),
        ],
        child: const MaterialApp(home: HomePage()),
      ),
    );
    await tester.pumpAndSettle();

    final scan = find.widgetWithText(FilledButton, '扫码登录 PC 端');
    final bilibili = find.widgetWithText(ChoiceChip, '哔哩哔哩');
    final qq = find.widgetWithText(ChoiceChip, '应用宝 QQ');
    expect(find.text('哔哩哔哩测试账号'), findsOneWidget);
    expect(find.text('凭据已过期，请重新登录'), findsOneWidget);
    expect(tester.widget<FilledButton>(scan).onPressed, isNull);

    await tester.tap(qq);
    await tester.pumpAndSettle();
    expect(find.text('QQ 测试账号'), findsOneWidget);
    expect(find.text('哔哩哔哩测试账号'), findsNothing);
    expect(tester.widget<FilledButton>(scan).onPressed, isNotNull);

    await tester.tap(bilibili);
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除当前账号的本地记录'));
    await tester.pumpAndSettle();
    expect(find.text('未登录'), findsOneWidget);

    await tester.tap(qq);
    await tester.pumpAndSettle();
    expect(find.text('QQ 测试账号'), findsOneWidget);
    expect(tester.widget<FilledButton>(scan).onPressed, isNotNull);
  });
}
