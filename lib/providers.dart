import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/config/channel_config.dart';
import 'core/device/device_profile.dart';
import 'core/protocol/http.dart';
import 'core/storage/account_vault.dart';

const _selectedGameIdPrefKey = 'selected_game_id';

final gameCatalogProvider = FutureProvider<GameCatalog>(
  (ref) => GameCatalog.load(),
);

class SelectedGameIdNotifier extends AsyncNotifier<String> {
  @override
  Future<String> build() async {
    final catalog = await ref.watch(gameCatalogProvider.future);
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_selectedGameIdPrefKey);
      if (saved != null && catalog.findByGameId(saved) != null) {
        return saved;
      }
    } catch (_) {
      // 无平台 SharedPreferences（如部分精简测试）时回退默认游戏。
    }
    return catalog.defaultGameId;
  }

  Future<void> selectGame(String gameId) async {
    final catalog = await ref.read(gameCatalogProvider.future);
    final matched = catalog.findByGameId(gameId);
    if (matched == null) return;
    if (state.value == matched.gameId) return;
    state = AsyncData(matched.gameId);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_selectedGameIdPrefKey, matched.gameId);
    } catch (_) {
      // 忽略测试环境无持久化插件的错误。
    }
  }
}

final selectedGameIdProvider =
    AsyncNotifierProvider<SelectedGameIdNotifier, String>(
      SelectedGameIdNotifier.new,
    );

final activeGameConfigProvider = FutureProvider<ChannelConfig>((ref) async {
  final catalog = await ref.watch(gameCatalogProvider.future);
  final selectedId = await ref.watch(selectedGameIdProvider.future);
  return catalog.findByGameId(selectedId) ?? catalog.defaultGame;
});

/// 兼容既有读取与测试覆盖：默认跟随 [activeGameConfigProvider]。
final configProvider = FutureProvider<ChannelConfig>(
  (ref) => ref.watch(activeGameConfigProvider.future),
);

final deviceProvider = FutureProvider<DeviceProfile>(
  (ref) => DeviceProfile.loadOrCreate(),
);

final dioProvider = Provider(
  (ref) => Http.create(device: ref.watch(deviceProvider).value),
);

final vaultProvider = Provider((ref) => AccountVault());
