import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config/channel_config.dart';
import 'core/device/device_profile.dart';
import 'core/protocol/http.dart';
import 'core/storage/account_vault.dart';

final configProvider = FutureProvider<ChannelConfig>((ref) => ChannelConfig.load());

final deviceProvider = FutureProvider<DeviceProfile>((ref) => DeviceProfile.loadOrCreate());

final dioProvider = Provider(
  (ref) => Http.create(device: ref.watch(deviceProvider).value),
);

final vaultProvider = Provider((ref) => AccountVault());
