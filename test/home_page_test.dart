import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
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

  testWidgets(
    'switches game via left drawer, closes drawer immediately, isolates accounts/channels, and persists selection',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final vault = AccountVault();
      await vault.saveSession(
        gameId: 'g37',
        adapterId: BilibiliAdapter.id,
        session: validSession('g37-bili', 'g37-atk'),
        nickname: '阴阳师B站号',
      );
      await vault.saveSession(
        gameId: 'h55',
        adapterId: BilibiliAdapter.id,
        session: validSession('h55-bili', 'h55-atk'),
        nickname: '第五人格B站号',
      );

      final catalog = GameCatalog.fromJson({
        'default_game_id': 'g37',
        'games': [
          {
            'game_id': 'g37',
            'name': '阴阳师',
            'log_key': 'g37-key',
            'client_versions': {'gv': '157', 'gvn': '1.5.80', 'cv': 'a1.5.0'},
            'official': {
              'game_id': 'aecflsysdmaaaag3-g-g37',
              'jf_game_id': 'g37',
              'gv': '260814',
              'gvn': '2.8.80',
              'cv': 'a5.18.0',
              'sv': '35',
              'app_channel': 'netease.wyzymnqsd_cps_dev',
              'package_name': 'com.netease.onmyoji.wyzymnqsd_cps',
              'mcount_app_key': 'EEkEEXLymcNjM42yLY3Bn6AO15aGy4yq',
              'support_status': 'verified',
            },
            'channels': [
              {
                'app_channel': 'bilibili_sdk',
                'package_name': 'com.netease.onmyoji.bili',
                'log_key': 'g37-key',
                'support_status': 'verified',
                'bilibili_sdk': {
                  'bili_game_id': '166',
                  'app_key': 'k1',
                  'sdk_ver': '5.9.6',
                },
              },
            ],
          },
          {
            'game_id': 'h55',
            'name': '第五人格',
            'log_key': 'h55-key',
            'client_versions': {
              'gv': '251881013',
              'gvn': '2025.0707.1013',
              'cv': 'a5.10.0',
            },
            'channels': [
              {
                'app_channel': 'bilibili_sdk',
                'package_name': 'com.netease.dwrg',
                'log_key': 'h55-key',
                'support_status': 'configured',
                'bilibili_sdk': {
                  'bili_game_id': '301',
                  'app_key': 'h9Ejat5tFh81cq8',
                  'sdk_ver': '5.9.6',
                },
              },
            ],
          },
        ],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            gameCatalogProvider.overrideWith((ref) => catalog),
            deviceProvider.overrideWith(
              (ref) => const DeviceProfile(udid: 'test-device'),
            ),
            vaultProvider.overrideWithValue(vault),
          ],
          child: const MaterialApp(home: HomePage()),
        ),
      );
      await tester.pumpAndSettle();

      // 初始为默认游戏 g37（阴阳师），首页不另加游戏选择卡片
      expect(find.text('阴阳师扫码登录'), findsOneWidget);
      expect(find.text('阴阳师B站号'), findsNWidgets(2));
      expect(find.text('第五人格B站号'), findsNothing);

      // 打开左侧 Drawer
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('game_drawer')), findsOneWidget);
      expect(find.byKey(const Key('game_drawer_item_g37')), findsOneWidget);
      expect(find.byKey(const Key('game_drawer_item_h55')), findsOneWidget);

      // 点选第五人格后立即收起抽屉，渠道账号自动共用一套（原 h55 账号会合并进共享池）
      await tester.tap(find.byKey(const Key('game_drawer_item_h55')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('game_drawer')), findsNothing);
      expect(find.text('第五人格扫码登录'), findsOneWidget);
      expect(find.text('第五人格B站号'), findsWidgets);
      expect(find.text('阴阳师B站号'), findsWidgets);

      // 持久化选中的游戏
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('selected_game_id'), 'h55');

      // 第五人格下官服未配置（暂不支持），哔哩哔哩为已配置 · 未实测
      await tester.tap(find.byKey(const Key('channel_switcher')));
      await tester.pumpAndSettle();
      expect(find.text('暂不支持'), findsWidgets);
      expect(find.text('已配置 · 未实测'), findsWidgets);

      // 点击暂不支持的官方服不会切换过去
      await tester.tap(find.text('官方服'));
      await tester.pumpAndSettle();
      expect(find.text('切换登录渠道'), findsOneWidget);
      await tester.tap(find.text('哔哩哔哩').last);
      await tester.pumpAndSettle();
      expect(find.text('第五人格B站号'), findsWidgets);

      // 切回阴阳师后同样共享同一套渠道账号
      await tester.tap(find.byTooltip('Open navigation menu'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('game_drawer_item_g37')));
      await tester.pumpAndSettle();
      expect(find.text('阴阳师扫码登录'), findsOneWidget);
      expect(find.text('阴阳师B站号'), findsWidgets);
      expect(find.text('第五人格B站号'), findsWidgets);
    },
  );
}
