import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channels/impl/myapp_qq_adapter.dart';
import '../channels/webview/qq_oauth_page.dart';
import '../core/device/device_profile.dart';
import '../core/protocol/netease_qr.dart';
import '../core/protocol/netease_sauth.dart';
import '../core/protocol/ysdk_qq.dart';
import '../providers.dart';
import 'confirm_login_sheet.dart';
import 'scanner_page.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  MyappSession? _session;
  String? _nickname;
  bool _busy = false;
  String? _message;

  MyappQqAdapter? _adapter() {
    final config = ref.read(configProvider).value;
    final device = ref.read(deviceProvider).value;
    if (config == null || device == null) return null;
    final entry = config.channel('myapp');
    if (entry == null) return null;
    final dio = ref.read(dioProvider);
    return MyappQqAdapter(
      entry: entry,
      device: device,
      sauth: NeteaseSauth(dio),
      ysdk: YsdkQq(dio),
    );
  }

  Future<void> _login() async {
    final adapter = _adapter();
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
      await ref.read(vaultProvider).saveSession(
            adapterId: adapter.adapterId,
            session: session,
            nickname: nick,
          );
      if (!mounted) return;
      setState(() {
        _session = session;
        _nickname = nick;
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

  Future<void> _scan() async {
    final adapter = _adapter();
    final session = _session;
    final config = ref.read(configProvider).value;
    if (adapter == null || session == null || config == null) return;
    if (!session.isValid) {
      setState(() => _message = '凭据已过期，请重新登录。');
      return;
    }
    final uuid = await ScannerPage.open(context);
    if (uuid == null || !mounted) return;
    await ConfirmLoginSheet.show(
      context,
      uuid: uuid,
      adapter: adapter,
      session: session,
      config: config,
      qr: NeteaseQr(ref.read(dioProvider)),
      nickname: _nickname,
    );
  }

  Future<void> _logout() async {
    final adapter = _adapter();
    final session = _session;
    if (adapter == null || session == null) return;
    await ref.read(vaultProvider).delete(
          adapterId: adapter.adapterId,
          openid: session.openid,
        );
    if (!mounted) return;
    setState(() {
      _session = null;
      _nickname = null;
      _message = '已删除本地记录。注意：这不会让服务端凭据失效，'
          '如需止损请到 QQ 授权管理解除游戏授权。';
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    final device = ref.watch(deviceProvider);
    final ready = config.value != null && device.value != null;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('阴阳师扫码登录')),
      body: config.isLoading || device.isLoading
          ? const Center(child: CircularProgressIndicator())
          : config.hasError || device.hasError
              ? Center(child: Text('初始化失败: ${config.error ?? device.error}'))
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('当前账号', style: Theme.of(context).textTheme.titleMedium),
                            const SizedBox(height: 8),
                            if (_session == null)
                              const Text('未登录')
                            else ...[
                              Text(_nickname ?? _session!.openid),
                              Text('openid: ${_session!.openid}',
                                  style: const TextStyle(fontSize: 12)),
                              Text(
                                _session!.isValid ? '凭据有效' : '凭据已过期',
                                style: TextStyle(
                                  color: _session!.isValid ? cs.primary : cs.error,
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
                      onPressed: ready && !_busy ? _login : null,
                      icon: const Icon(Icons.qr_code_2),
                      label: Text(_session == null
                          ? '登录应用宝 QQ（扫码授权）'
                          : '重新登录（扫码授权）'),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '仅支持扫码授权：本 App 不会要求你输入 QQ 账号密码。',
                      style: TextStyle(fontSize: 12, color: cs.outline),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: ready && !_busy && _session != null ? _scan : null,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('扫码登录 PC 端'),
                    ),
                    const SizedBox(height: 12),
                    if (_session != null)
                      TextButton(onPressed: _logout, child: const Text('删除本地账号记录')),
                    if (_busy) const Padding(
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
