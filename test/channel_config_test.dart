import 'package:flutter_test/flutter_test.dart';
import 'package:yys_scanner_login/core/config/channel_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('loads g37 and h55 from games_channels.json with honest support status', () async {
    final catalog = await GameCatalog.load();

    expect(catalog.defaultGameId, 'g37');
    expect(catalog.orderedGames.map((g) => g.gameId).toList(), ['g37', 'h55']);

    final g37 = catalog.findByAnyId('g37');
    expect(g37, isNotNull);
    expect(g37!.name, '阴阳师');
    expect(g37.official, isNotNull);
    expect(
      g37.supportStatusForAdapter('netease_official'),
      ChannelSupportStatus.verified,
    );
    expect(
      g37.supportStatusForAdapter('bilibili_sdk'),
      ChannelSupportStatus.verified,
    );
    expect(catalog.findByAnyId('aecflsysdmaaaag3-g-g37')?.gameId, 'g37');

    final h55 = catalog.findByAnyId('h55');
    expect(h55, isNotNull);
    expect(h55!.name, '第五人格');
    expect(h55.logKey, 'SvShWXDcmogbZJoU3YWe3Su3Ci-mCRcw');
    expect(h55.official, isNull);
    expect(
      h55.supportStatusForAdapter('netease_official'),
      ChannelSupportStatus.unsupported,
    );

    final h55Bili = h55.channel('bilibili_sdk');
    expect(h55Bili, isNotNull);
    expect(h55Bili!.bilibiliGameId, '301');
    expect(h55Bili.bilibiliAppKey, 'h9Ejat5tFh81cq8');
    expect(h55Bili.packageName, 'com.netease.dwrg');
    expect(
      h55.supportStatusForAdapter('bilibili_sdk'),
      ChannelSupportStatus.configured,
    );
  });
}
