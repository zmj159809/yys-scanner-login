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
  MyappSession validSession(String openid, String atk) => MyappSession(
    atk: atk,
    openid: openid,
    atkExpire: 3600,
    issuedAt: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  );

  const expiredSession = MyappSession(
    atk: 'bili-token',
    openid: 'bili-account',
    atkExpire: 0,
    issuedAt: 0,
  );

  Widget buildApp(AccountVault vault) => ProviderScope(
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
        (ref) => const DeviceProfile(udid: 'test-device'),
      ),
      vaultProvider.overrideWithValue(vault),
    ],
    child: const MaterialApp(home: HomePage()),
  );

  Future<void> switchChannelViaSheet(
    WidgetTester tester,
    String channelName,
  ) async {
    await tester.tap(find.byKey(const Key('channel_switcher')));
    await tester.pumpAndSettle();
    expect(find.text('切换登录渠道'), findsOneWidget);
    await tester.ensureVisible(find.text(channelName).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(channelName).last);
    await tester.pumpAndSettle();
  }

  testWidgets('edits and clears a saved account display name', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final vault = AccountVault();
    await vault.saveSession(
      adapterId: MyappQqAdapter.id,
      session: validSession('qq-primary', 'qq-token'),
      nickname: 'QQ 账号',
    );
    await tester.pumpWidget(buildApp(vault));
    await tester.pumpAndSettle();

    final rename = find.byTooltip('修改账号名称');
    final field = find.byType(TextFormField);
    final save = find.widgetWithText(FilledButton, '保存');
    await tester.tap(rename);
    await tester.pumpAndSettle();
    await tester.enterText(field, '  我的主账号  ');
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('我的主账号'), findsNWidgets(2));
    expect(
      (await AccountVault().loadLatestSession(adapterId: MyappQqAdapter.id))
          ?.customName,
      '我的主账号',
    );

    await tester.tap(rename);
    await tester.pumpAndSettle();
    expect(find.text('我的主账号'), findsNWidgets(3));
    await tester.enterText(field, '');
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('我的主账号'), findsNothing);
    expect(find.text('QQ 账号'), findsNWidgets(2));
  });

  testWidgets(
    'switches channels via bottom sheet, switches active account with persistence, and deletes only the chosen account',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final vault = AccountVault();
      await vault.saveSession(
        adapterId: MyappQqAdapter.id,
        session: validSession('qq-primary', 'qq-token-1'),
        nickname: 'QQ 大号',
      );
      await vault.saveSession(
        adapterId: MyappQqAdapter.id,
        session: validSession('qq-alt', 'qq-token-2'),
        nickname: 'QQ 小号',
      );
      await vault.saveSession(
        adapterId: BilibiliAdapter.id,
        session: expiredSession,
        nickname: '哔哩哔哩测试账号',
      );

      await tester.pumpWidget(buildApp(vault));
      await tester.pumpAndSettle();

      // Flat ChoiceChips are replaced by the channel switcher button.
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byKey(const Key('channel_switcher')), findsOneWidget);

      final hero = find.byKey(const Key('active_account_hero'));
      final scan = find.widgetWithText(FilledButton, '扫码登录 PC 端');

      // Startup restores the most recently active channel (Bilibili).
      expect(
        find.descendant(of: hero, matching: find.text('哔哩哔哩测试账号')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: hero, matching: find.text('凭据已过期')),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(scan).onPressed, isNull);

      // Switch to QQ via the channel picker bottom sheet.
      await switchChannelViaSheet(tester, '应用宝 QQ');
      expect(find.text('已存 2 个账号'), findsOneWidget);
      expect(
        find.descendant(of: hero, matching: find.text('QQ 小号')),
        findsOneWidget,
      );
      expect(find.text('QQ 大号'), findsOneWidget);
      expect(tester.widget<FilledButton>(scan).onPressed, isNotNull);

      // Switch active account within QQ to 'QQ 大号' and verify persistence.
      await tester.tap(find.text('QQ 大号'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: hero, matching: find.text('QQ 大号')),
        findsOneWidget,
      );
      final persistedOrder = await AccountVault().listSessions(
        adapterId: MyappQqAdapter.id,
      );
      expect(persistedOrder.map((e) => e.session.openid).toList(), [
        'qq-primary',
        'qq-alt',
      ]);

      // Delete the active QQ account ('QQ 大号') through the confirmation dialog.
      await tester.tap(find.byTooltip('删除账号').first);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: hero, matching: find.text('QQ 大号')),
        findsOneWidget,
      );

      await tester.tap(find.byTooltip('删除账号').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认删除'));
      await tester.pumpAndSettle();

      // Sibling QQ account ('QQ 小号') remains and becomes active.
      expect(find.text('QQ 大号'), findsNothing);
      expect(
        find.descendant(of: hero, matching: find.text('QQ 小号')),
        findsOneWidget,
      );
      expect(find.text('已存 1 个账号'), findsOneWidget);

      // Other channel's saved account (Bilibili) is unaffected.
      await switchChannelViaSheet(tester, '哔哩哔哩');
      expect(
        find.descendant(of: hero, matching: find.text('哔哩哔哩测试账号')),
        findsOneWidget,
      );
    },
  );
}
