import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channels/channel_adapter.dart';
import '../channels/impl/bilibili_adapter.dart';
import '../channels/impl/myapp_qq_adapter.dart';
import '../channels/impl/official_netease_adapter.dart';
import '../channels/webview/qq_oauth_page.dart';
import '../core/device/device_profile.dart';
import '../core/protocol/bilibili_login.dart';
import '../core/protocol/netease_mpay_official.dart';
import '../core/protocol/netease_qr.dart';
import '../core/protocol/netease_sauth.dart';
import '../core/protocol/ysdk_qq.dart';
import '../core/storage/account_vault.dart';
import '../providers.dart';
import 'bilibili_login_page.dart';
import 'confirm_login_sheet.dart';
import 'official_login_page.dart';
import 'scanner_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static const _channels = {
    OfficialNeteaseAdapter.id: '官方服',
    MyappQqAdapter.id: '应用宝 QQ',
    BilibiliAdapter.id: '哔哩哔哩',
  };

  final _accounts = <String, SavedSession>{};
  String _activeAdapterId = OfficialNeteaseAdapter.id;
  bool _busy = false;
  bool _restoring = true;
  String? _message;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreSession());
  }

  Future<void> _restoreSession() async {
    try {
      final accounts = await ref
          .read(vaultProvider)
          .loadLatestSessions(adapterIds: _channels.keys);
      if (!mounted) return;
      setState(() {
        _accounts.addAll(accounts);
        if (accounts.isNotEmpty) _activeAdapterId = accounts.keys.first;
        _restoring = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _message = '读取本地凭证失败，请重启应用重试。';
      });
    }
  }

  void _selectChannel(String adapterId) {
    if (adapterId == _activeAdapterId || _busy) return;
    setState(() {
      _activeAdapterId = adapterId;
      _message = null;
    });
  }

  ChannelAdapter? _adapterFor(String adapterId) {
    final config = ref.read(configProvider).value;
    final device = ref.read(deviceProvider).value;
    if (config == null || device == null) return null;
    final dio = ref.read(dioProvider);
    if (adapterId == OfficialNeteaseAdapter.id) {
      return OfficialNeteaseAdapter(
        device: device,
        mpay: NeteaseMpayOfficial(dio),
        vault: ref.read(vaultProvider),
      );
    }
    if (adapterId == MyappQqAdapter.id) {
      final entry = config.channel('myapp');
      if (entry == null) return null;
      return MyappQqAdapter(
        entry: entry,
        device: device,
        sauth: NeteaseSauth(dio),
        ysdk: YsdkQq(dio),
      );
    }
    if (adapterId == BilibiliAdapter.id) {
      final entry = config.channel(BilibiliAdapter.id);
      if (entry == null) return null;
      return BilibiliAdapter(
        entry: entry,
        device: device,
        sauth: NeteaseSauth(dio),
      );
    }
    return null;
  }

  Future<void> _loginOfficial() async {
    final adapter =
        _adapterFor(OfficialNeteaseAdapter.id) as OfficialNeteaseAdapter?;
    if (adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await OfficialLoginPage.open(context, adapter: adapter);
      if (result == null || !mounted) return;
      await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: result.session,
            nickname: result.nickname,
          );
      if (!mounted) return;
      setState(() {
        _accounts[adapter.adapterId] = result;
        _message = '官方服登录成功，凭据已存入 Keystore。';
      });
    } catch (e) {
      if (mounted) setState(() => _message = '官方服登录失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginQq() async {
    final adapter = _adapterFor(MyappQqAdapter.id) as MyappQqAdapter?;
    if (adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final cb = await QqOAuthPage.open(
        context,
        adapter.loginUrl!,
        qrHint: true,
      );
      if (!mounted) return;
      if (cb == null) {
        setState(() {
          _busy = false;
          _message = '已取消登录。';
        });
        return;
      }
      final session = await adapter.sessionFromCallback(cb);
      final nick = await adapter.ysdk.nickname(
        qqAppId: adapter.qqAppId,
        atk: session.atk,
        openid: session.openid,
      );
      if (!mounted) return;
      await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: session,
            nickname: nick,
          );
      if (!mounted) return;
      setState(() {
        _accounts[adapter.adapterId] = (session: session, nickname: nick);
        _busy = false;
        final days = (session.atkExpire / 86400).toStringAsFixed(1);
        _message = '登录成功，凭据已存入 Keystore（有效期约 $days 天）。';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '登录失败: $e';
      });
    }
  }

  Future<void> _loginBilibili() async {
    final adapter = _adapterFor(BilibiliAdapter.id) as BilibiliAdapter?;
    if (adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final result = await BilibiliLoginPage.open(
        context,
        adapter: adapter,
        login: BilibiliLogin(ref.read(dioProvider)),
      );
      if (result == null || !mounted) return;
      await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: result.session,
            nickname: result.nickname,
          );
      if (!mounted) return;
      setState(() {
        _accounts[adapter.adapterId] = result;
        _message = '哔哩哔哩登录成功，凭据已存入 Keystore。';
      });
    } catch (e) {
      if (mounted) setState(() => _message = '哔哩哔哩登录失败: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final adapter = _adapterFor(_activeAdapterId);
    final account = _accounts[_activeAdapterId];
    final config = ref.read(configProvider).value;
    if (adapter == null || account == null || config == null) return;
    if (!account.session.isValid) {
      setState(() => _message = '凭据已过期，请重新登录。');
      return;
    }
    final uuid = await ScannerPage.open(context);
    if (uuid == null || !mounted) return;
    await ConfirmLoginSheet.show(
      context,
      uuid: uuid,
      adapter: adapter,
      session: account.session,
      config: config,
      qr: NeteaseQr(ref.read(dioProvider)),
      nickname: account.nickname,
    );
  }

  Future<void> _logout() async {
    final adapterId = _activeAdapterId;
    final account = _accounts[adapterId];
    if (account == null || _busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final vault = ref.read(vaultProvider);
    try {
      await vault.delete(adapterId: adapterId, openid: account.session.openid);
      if (!mounted) return;
      setState(() {
        _accounts.remove(adapterId);
        _message = '已删除当前账号的本地记录；其他渠道不受影响。';
      });
      final previous = await vault.loadLatestSession(adapterId: adapterId);
      if (!mounted || previous == null) return;
      setState(() => _accounts[adapterId] = previous);
    } catch (_) {
      if (mounted) setState(() => _message = '无法更新本地账号记录，请重试。');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    final device = ref.watch(deviceProvider);
    final ready = !_busy && _adapterFor(_activeAdapterId) != null;
    final cs = Theme.of(context).colorScheme;
    final account = _accounts[_activeAdapterId];
    final session = account?.session;
    final valid = session?.isValid ?? false;
    final isOfficial = _activeAdapterId == OfficialNeteaseAdapter.id;
    final isBilibili = _activeAdapterId == BilibiliAdapter.id;

    return Scaffold(
      appBar: AppBar(title: const Text('阴阳师扫码登录')),
      body: config.isLoading || device.isLoading || _restoring
          ? const Center(child: CircularProgressIndicator())
          : config.hasError || device.hasError
          ? Center(child: Text('初始化失败: ${config.error ?? device.error}'))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('登录渠道', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final channel in _channels.entries)
                      ChoiceChip(
                        label: Text(channel.value),
                        selected: channel.key == _activeAdapterId,
                        onSelected: _busy
                            ? null
                            : (_) => _selectChannel(channel.key),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '当前账号 · ${_channels[_activeAdapterId]}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        if (session == null)
                          const Text('未登录')
                        else ...[
                          Text(account?.nickname ?? session.openid),
                          Text(
                            'openid: ${session.openid}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            valid ? '凭据有效' : '凭据已过期，请重新登录',
                            style: TextStyle(
                              color: valid ? cs.primary : cs.error,
                              fontSize: 12,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          '设备 udid: ${device.value?.udid ?? '-'}',
                          style: const TextStyle(fontSize: 12),
                        ),
                        Text(
                          device.value?.source == DeviceIdSource.androidId
                              ? '来源：设备固有 ANDROID_ID（卸载重装不变）'
                              : '来源：本机生成（重装可能变化）',
                          style: TextStyle(fontSize: 11, color: cs.outline),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: ready
                      ? (isOfficial
                            ? _loginOfficial
                            : isBilibili
                            ? _loginBilibili
                            : _loginQq)
                      : null,
                  icon: Icon(
                    isOfficial ? Icons.open_in_new : Icons.qr_code_2,
                  ),
                  label: Text(
                    isOfficial
                        ? (session == null
                              ? '登录官方服（网易大神授权）'
                              : '重新登录官方服（网易大神授权）')
                        : (session == null
                              ? '登录当前渠道（扫码授权）'
                              : '重新登录当前渠道（扫码授权）'),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  isOfficial
                      ? '将拉起正版「网易大神」App 完成授权：本应用不会接触你的网易密码或验证码。'
                      : isBilibili
                      ? '使用哔哩哔哩 App 扫码授权。'
                      : '仅支持扫码授权：本 App 不会要求你输入 QQ 账号密码。',
                  style: TextStyle(fontSize: 12, color: cs.outline),
                ),
                const SizedBox(height: 12),
                FilledButton.tonalIcon(
                  onPressed: ready && valid ? _scan : null,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('扫码登录 PC 端'),
                ),
                const SizedBox(height: 12),
                if (session != null)
                  TextButton(
                    onPressed: _busy ? null : _logout,
                    child: const Text('删除当前账号的本地记录'),
                  ),
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: LinearProgressIndicator(),
                  ),
                if (_message != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(_message!),
                  ),
                const SizedBox(height: 24),
                Text(
                  '安全提醒：不要在不信任的网络（如公共 Wi-Fi）下使用；'
                  '不要给陌生人扫码。删除本地记录不等于服务端凭据失效。',
                  style: TextStyle(fontSize: 12, color: cs.outline),
                ),
              ],
            ),
    );
  }
}
