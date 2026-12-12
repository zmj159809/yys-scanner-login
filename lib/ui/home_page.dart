import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/protocol/wechat_refresh.dart';
import '../channels/channel_adapter.dart';
import '../channels/impl/bilibili_adapter.dart';
import '../channels/impl/honor_adapter.dart';
import '../channels/impl/huawei_adapter.dart';
import '../channels/impl/m4399_adapter.dart';
import '../channels/impl/myapp_qq_adapter.dart';
import '../channels/impl/official_netease_adapter.dart';
import '../channels/impl/oppo_adapter.dart';
import '../channels/impl/vivo_adapter.dart';
import '../channels/impl/wechat_adapter.dart';
import '../channels/webview/qq_oauth_page.dart';
import '../core/config/channel_config.dart';
import '../core/device/device_profile.dart';
import '../core/protocol/bilibili_login.dart';
import '../core/protocol/honor_login.dart';
import '../core/protocol/huawei_login.dart';
import '../core/protocol/m4399_login.dart';
import '../core/protocol/netease_mpay_official.dart';
import '../core/protocol/netease_qr.dart';
import '../core/protocol/netease_sauth.dart';
import '../core/protocol/oppo_login.dart';
import '../core/protocol/vivo_login.dart';
import '../core/protocol/wechat_login.dart';
import '../core/protocol/ysdk_qq.dart';
import '../core/storage/account_vault.dart';
import '../providers.dart';
import 'bilibili_login_page.dart';
import 'confirm_login_sheet.dart';
import 'honor_oauth_page.dart';
import 'm4399_login_page.dart';
import 'official_login_page.dart';
import 'oppo_login_page.dart';
import 'qr_login_page.dart';
import 'scanner_page.dart';
import 'vivo_login_page.dart';

class _ChannelSpec {
  const _ChannelSpec({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.loginButtonLabel,
    required this.loginHint,
    required this.icon,
    required this.accentColor,
  });

  final String id;
  final String name;
  final String subtitle;
  final String loginButtonLabel;
  final String loginHint;
  final IconData icon;
  final Color accentColor;
}

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  static final _channelOrder = <String>[
    OfficialNeteaseAdapter.id,
    BilibiliAdapter.id,
    HuaweiAdapter.id,
    HonorAdapter.id,
    VivoAdapter.id,
    if (defaultTargetPlatform == TargetPlatform.android) OppoAdapter.id,
    // 小米渠道已于 2026-12 停服：入口、配置与适配器接线一并下线，
    // 协议实现（xiaomi_login.dart）仍保留在仓库中以备渠道复活。
    M4399Adapter.id,
    MyappQqAdapter.id,
    WechatAdapter.id,
  ];

  static const _channels = <String, _ChannelSpec>{
    OfficialNeteaseAdapter.id: _ChannelSpec(
      id: OfficialNeteaseAdapter.id,
      name: '官方服',
      subtitle: '通过正版网易大神 App 预授权登录',
      loginButtonLabel: '使用网易大神授权登录',
      loginHint: '将拉起正版「网易大神」App 完成授权：本应用不会接触你的网易密码或验证码。',
      icon: Icons.verified_user_rounded,
      accentColor: Color(0xFFC62828),
    ),
    BilibiliAdapter.id: _ChannelSpec(
      id: BilibiliAdapter.id,
      name: '哔哩哔哩',
      subtitle: '使用哔哩哔哩 App 扫码授权登录',
      loginButtonLabel: '使用哔哩哔哩扫码登录',
      loginHint: '使用哔哩哔哩 App 扫码授权。',
      icon: Icons.live_tv_rounded,
      accentColor: Color(0xFFD81B60),
    ),
    HuaweiAdapter.id: _ChannelSpec(
      id: HuaweiAdapter.id,
      name: '华为账号',
      subtitle: '华为账号扫码登录并签发游戏会话',
      loginButtonLabel: '使用华为账号扫码登录',
      loginHint: '扫码只用于获取华为账号 ST，游戏登录由服务端签发，不会接触密码。',
      icon: Icons.phone_android_rounded,
      accentColor: Color(0xFFCF0A2C),
    ),
    HonorAdapter.id: _ChannelSpec(
      id: HonorAdapter.id,
      name: '荣耀账号',
      subtitle: '荣耀账号扫码 + 游戏中心授权',
      loginButtonLabel: '使用荣耀账号扫码登录',
      loginHint: '荣耀账号扫码后会自动为阴阳师包名静默授权。',
      icon: Icons.auto_awesome_rounded,
      accentColor: Color(0xFF1D6FF2),
    ),
    VivoAdapter.id: _ChannelSpec(
      id: VivoAdapter.id,
      name: 'vivo账号',
      subtitle: 'vivo 网页登录后选择小号',
      loginButtonLabel: '使用 vivo 账号登录',
      loginHint: '登录在 vivo 官方网页完成，本应用只读取登录后的会话 Cookie。',
      icon: Icons.blur_circular_rounded,
      accentColor: Color(0xFF415FFF),
    ),
    OppoAdapter.id: _ChannelSpec(
      id: OppoAdapter.id,
      name: 'OPPO',
      subtitle: 'OPPO 官方网页登录后签发游戏会话',
      loginButtonLabel: '使用 OPPO 账号登录',
      loginHint: '在 OPPO 官方网页完成手机验证码或账号密码登录；国区暂不支持一键授权。',
      icon: Icons.phone_android_rounded,
      accentColor: Color(0xFF1D9E5C),
    ),
    M4399Adapter.id: _ChannelSpec(
      id: M4399Adapter.id,
      name: '4399账号',
      subtitle: '4399 OAuth 网页登录',
      loginButtonLabel: '使用 4399 账号登录',
      loginHint: '4399 登录完成后会自动读取回调页 JSON，不需要手动复制凭据。',
      icon: Icons.sports_esports_rounded,
      accentColor: Color(0xFF00A0E9),
    ),
    MyappQqAdapter.id: _ChannelSpec(
      id: MyappQqAdapter.id,
      name: '应用宝 QQ',
      subtitle: '使用手机 QQ 扫码授权登录',
      loginButtonLabel: '使用 QQ 扫码登录',
      loginHint: '仅支持扫码授权：本 App 不会要求你输入 QQ 账号密码。',
      icon: Icons.chat_bubble_rounded,
      accentColor: Color(0xFF1565C0),
    ),
    WechatAdapter.id: _ChannelSpec(
      id: WechatAdapter.id,
      name: '应用宝微信',
      subtitle: '使用微信扫码授权登录',
      loginButtonLabel: '使用微信扫码登录',
      loginHint: '二维码由应用宝 YSDK 生成，扫完在本应用内自动换票。',
      icon: Icons.wechat_rounded,
      accentColor: Color(0xFF07C160),
    ),
  };

  final Map<String, List<SavedSession>> _accountsByChannel = {
    for (final id in _channelOrder) id: <SavedSession>[],
  };
  String _activeAdapterId = OfficialNeteaseAdapter.id;
  bool _busy = false;
  bool _restoring = true;
  String? _message;
  bool _messageIsError = false;

  _ChannelSpec get _activeSpec => _channels[_activeAdapterId]!;

  List<SavedSession> get _activeAccounts =>
      _accountsByChannel[_activeAdapterId] ?? const [];

  SavedSession? get _activeAccount =>
      _activeAccounts.isEmpty ? null : _activeAccounts.first;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _restoreSession());
  }

  Future<void> _restoreSession() async {
    try {
      final vault = ref.read(vaultProvider);
      final all = await vault.loadAllSessions(adapterIds: _channelOrder);
      final index = await vault.listAccountIds();
      if (!mounted) return;
      String? latestChannel;
      for (final raw in index.reversed) {
        final sep = raw.indexOf(':');
        if (sep <= 0) continue;
        final adapterId = raw.substring(0, sep);
        if ((all[adapterId]?.isNotEmpty ?? false)) {
          latestChannel = adapterId;
          break;
        }
      }
      setState(() {
        for (final id in _channelOrder) {
          _accountsByChannel[id] = List<SavedSession>.from(all[id] ?? const []);
        }
        if (latestChannel != null) {
          _activeAdapterId = latestChannel;
        }
        _restoring = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _restoring = false;
        _message = '读取本地凭证失败，请重启应用重试。';
        _messageIsError = true;
      });
    }
  }

  void _selectChannel(String adapterId) {
    if (adapterId == _activeAdapterId || _busy) return;
    setState(() {
      _activeAdapterId = adapterId;
      _message = null;
      _messageIsError = false;
    });
  }

  Future<void> _openChannelPicker() async {
    if (_busy) return;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _ChannelPickerSheet(
        specs: [for (final id in _channelOrder) _channels[id]!],
        activeAdapterId: _activeAdapterId,
        countsByChannel: {
          for (final id in _channelOrder)
            id: _accountsByChannel[id]?.length ?? 0,
        },
      ),
    );
    if (selected != null && mounted) {
      _selectChannel(selected);
    }
  }

  Future<ChannelAdapter?> _adapterFor(String adapterId) async {
    final config = ref.read(configProvider).value;
    final device = ref.read(deviceProvider).value;
    if (config == null || device == null) return null;
    final dio = ref.read(dioProvider);
    final sauth = NeteaseSauth(dio);
    final vault = ref.read(vaultProvider);
    switch (adapterId) {
      case OfficialNeteaseAdapter.id:
        return OfficialNeteaseAdapter(
          device: device,
          mpay: NeteaseMpayOfficial(dio),
          vault: vault,
        );
      case MyappQqAdapter.id:
        final entry = config.channel('myapp');
        if (entry == null) return null;
        return MyappQqAdapter(
          entry: entry,
          device: device,
          sauth: sauth,
          ysdk: YsdkQq(dio),
        );
      case WechatAdapter.id:
        final entry = config.channel('myapp');
        if (entry == null) return null;
        return WechatAdapter(entry: entry, device: device, sauth: sauth);
      case BilibiliAdapter.id:
        final entry = config.channel(BilibiliAdapter.id);
        if (entry == null) return null;
        return BilibiliAdapter(entry: entry, device: device, sauth: sauth);
      case HonorAdapter.id:
        final entry = config.channel(HonorAdapter.id);
        if (entry == null) return null;
        return HonorAdapter(
          entry: entry,
          device: device,
          sauth: sauth,
          login: await createHonorLogin(sauth: sauth, vault: vault),
        );
      case HuaweiAdapter.id:
        final entry = config.channel(HuaweiAdapter.id);
        if (entry == null) return null;
        return HuaweiAdapter(
          entry: entry,
          device: device,
          sauth: sauth,
          login: await createHuaweiLogin(
            sauth: sauth,
            device: device,
            vault: vault,
          ),
        );
      case VivoAdapter.id:
        final entry = config.channel(VivoAdapter.id);
        if (entry == null) return null;
        return VivoAdapter(entry: entry, device: device, sauth: sauth);
      case OppoAdapter.id:
        final entry = config.channel(OppoAdapter.id);
        if (entry == null) return null;
        final identity = await OppoDeviceIdentity.load(vault);
        final pkgName = entry.params['oppo']?.toString().trim();
        final login = OppoLogin(
          dio,
          udid: device.udid,
          vaid: identity.vaid,
          guid: identity.guid,
          guidUuid: identity.guidUuid,
          pkgName: pkgName == null || pkgName.isEmpty
              ? entry.packageName
              : pkgName,
        );
        return OppoAdapter(
          entry: entry,
          device: device,
          sauth: sauth,
          login: login,
          vault: vault,
        );
      case M4399Adapter.id:
        final entry = config.channel(M4399Adapter.id);
        if (entry == null) return null;
        final udid = await vault.loadOrCreateChannelValue(
          channel: M4399Adapter.id,
          field: 'udid',
          create: () => _randomHex(62),
        );
        return M4399Adapter(
          entry: entry,
          device: device,
          sauth: sauth,
          login: M4399Login(dio),
          udid: udid,
        );
      default:
        return null;
    }
  }

  static String _configKeyFor(String adapterId) =>
      adapterId == MyappQqAdapter.id || adapterId == WechatAdapter.id
      ? 'myapp'
      : adapterId;

  bool _adapterConfigured(ChannelConfig config, String adapterId) =>
      adapterId == OfficialNeteaseAdapter.id ||
      config.channel(_configKeyFor(adapterId)) != null;

  static String _randomHex(int length) {
    final rng = Random.secure();
    const chars = '0123456789abcdef';
    return List.generate(
      length,
      (_) => chars[rng.nextInt(chars.length)],
    ).join();
  }

  void _promoteLocalAccount(String adapterId, SavedSession saved) {
    final list = _accountsByChannel.putIfAbsent(adapterId, () => []);
    list.removeWhere((item) => item.session.openid == saved.session.openid);
    list.insert(0, saved);
  }

  Future<void> _loginCurrentChannel() {
    switch (_activeAdapterId) {
      case OfficialNeteaseAdapter.id:
        return _loginOfficial();
      case BilibiliAdapter.id:
        return _loginBilibili();
      case MyappQqAdapter.id:
        return _loginQq();
      case WechatAdapter.id:
        return _loginWechat();
      case HonorAdapter.id:
        return _loginHonor();
      case HuaweiAdapter.id:
        return _loginHuawei();
      case VivoAdapter.id:
        return _loginVivo();
      case OppoAdapter.id:
        return _loginOppo();
      case M4399Adapter.id:
        return _login4399();
      default:
        return Future.value();
    }
  }

  Future<void> _loginOfficial() async {
    final adapter = (await _adapterFor(
      OfficialNeteaseAdapter.id,
    )) as OfficialNeteaseAdapter?;
    if (!mounted || adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final result = await OfficialLoginPage.open(context, adapter: adapter);
      if (result == null || !mounted) return;
      final saved = await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: result.session,
            nickname: result.nickname,
          );
      if (!mounted) return;
      setState(() {
        _promoteLocalAccount(adapter.adapterId, saved);
        _message = '官方服登录成功，凭据已存入 Keystore。';
        _messageIsError = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '官方服登录失败: $e';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginQq() async {
    final adapter = (await _adapterFor(MyappQqAdapter.id)) as MyappQqAdapter?;
    if (!mounted || adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final cb = await QqOAuthPage.open(
        context,
        adapter.loginUrl!,
        qrHint: true,
        userAgent: ref.read(deviceProvider).value?.mobileWebUserAgent,
      );
      if (!mounted) return;
      if (cb == null) {
        setState(() {
          _busy = false;
          _message = '已取消登录。';
          _messageIsError = false;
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
      final saved = await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: session,
            nickname: nick,
          );
      if (!mounted) return;
      setState(() {
        _promoteLocalAccount(adapter.adapterId, saved);
        _busy = false;
        final days = (session.atkExpire / 86400).toStringAsFixed(1);
        _message = '登录成功，凭据已存入 Keystore（有效期约 $days 天）。';
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _message = '登录失败: $e';
        _messageIsError = true;
      });
    }
  }

  Future<void> _loginBilibili() async {
    final adapter = (await _adapterFor(BilibiliAdapter.id)) as BilibiliAdapter?;
    if (!mounted || adapter == null) return;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final result = await BilibiliLoginPage.open(
        context,
        adapter: adapter,
        login: BilibiliLogin(ref.read(dioProvider)),
      );
      if (result == null || !mounted) return;
      final saved = await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: result.session,
            nickname: result.nickname,
          );
      if (!mounted) return;
      setState(() {
        _promoteLocalAccount(adapter.adapterId, saved);
        _message = '哔哩哔哩登录成功，凭据已存入 Keystore。';
        _messageIsError = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _message = '哔哩哔哩登录失败: $e';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loginWechat() async {
    final adapter = (await _adapterFor(WechatAdapter.id)) as WechatAdapter?;
    if (!mounted || adapter == null) return;
    await _runChannelLogin(
      adapter,
      () => QrLoginPage.open(
        context,
        flow: WechatQrFlow(
          login: WechatLogin(ref.read(dioProvider)),
          wxAppId: adapter.wxAppId,
          offerId: adapter.offerId,
        ),
      ),
    );
  }

  Future<void> _loginHonor() async {
    final adapter = (await _adapterFor(HonorAdapter.id)) as HonorAdapter?;
    if (!mounted || adapter == null) return;
    await _runChannelLogin(
      adapter,
      () => QrLoginPage.open(
        context,
        flow: HonorQrFlow(
          login: adapter.login,
          entry: adapter.entry,
          authorize: (url, state) =>
              HonorOAuthPage.open(context, url: url, expectedState: state),
        ),
      ),
    );
  }

  Future<void> _loginHuawei() async {
    final adapter = (await _adapterFor(HuaweiAdapter.id)) as HuaweiAdapter?;
    if (!mounted || adapter == null) return;
    await _runChannelLogin(
      adapter,
      () => QrLoginPage.open(
        context,
        flow: HuaweiQrFlow(
          login: adapter.login,
          entry: adapter.entry,
          selectAccount: _selectHuaweiAccount,
        ),
      ),
    );
  }

  Future<String?> _selectHuaweiAccount(List<HuaweiGameAccount> accounts) async {
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择华为游戏号'),
        children: [
          for (final account in accounts)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(account.gaOutId),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  '${account.name.isEmpty ? account.gaOutId : account.name}'
                  '${account.isDefault ? '（默认）' : ''}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _loginVivo() async {
    final adapter = (await _adapterFor(VivoAdapter.id)) as VivoAdapter?;
    if (!mounted || adapter == null) return;
    await _runChannelLogin(
      adapter,
      () => VivoLoginPage.open(
        context,
        adapter: adapter,
        login: VivoLogin(ref.read(dioProvider)),
      ),
    );
  }

  Future<void> _loginOppo() async {
    final adapter = (await _adapterFor(OppoAdapter.id)) as OppoAdapter?;
    if (!mounted || adapter == null) return;
    final identity = await OppoDeviceIdentity.load(ref.read(vaultProvider));
    if (!mounted) return;
    await _runChannelLogin(
      adapter,
      () => OppoLoginPage.open(
        context,
        adapter: adapter,
        login: adapter.login,
        identity: identity,
      ),
    );
  }

  Future<void> _login4399() async {
    final adapter = (await _adapterFor(M4399Adapter.id)) as M4399Adapter?;
    if (!mounted || adapter == null) return;
    await _runChannelLogin(
      adapter,
      () =>
          M4399LoginPage.open(context, adapter: adapter, login: adapter.login),
    );
  }

  Future<void> _runChannelLogin(
    ChannelAdapter adapter,
    Future<({MyappSession session, String? nickname})?> Function() open,
  ) async {
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final result = await open();
      if (result == null || !mounted) return;
      final saved = await ref
          .read(vaultProvider)
          .saveSession(
            adapterId: adapter.adapterId,
            session: result.session,
            nickname: result.nickname,
          );
      if (!mounted) return;
      setState(() {
        _promoteLocalAccount(adapter.adapterId, saved);
        _message = '${adapter.displayName}登录成功，凭据已存入 Keystore。';
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = '${adapter.displayName}登录失败: $e';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _activateAccount(SavedSession target) async {
    if (_busy) return;
    if (_activeAccount?.session.openid == target.session.openid) return;
    final adapterId = _activeAdapterId;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      await ref
          .read(vaultProvider)
          .setActiveAccount(
            adapterId: adapterId,
            openid: target.session.openid,
          );
      if (!mounted) return;
      setState(() {
        _promoteLocalAccount(adapterId, target);
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = '切换账号失败，请重试。';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renameAccount(SavedSession target) async {
    if (_busy) return;
    final adapterId = _activeAdapterId;
    var name = target.customName ?? '';
    final submittedName = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('修改账号名称'),
        scrollable: true,
        content: TextFormField(
          initialValue: name,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: '自定义名称',
            helperText: '留空可恢复默认名称',
          ),
          onChanged: (value) => name = value,
          onFieldSubmitted: (value) => Navigator.of(context).pop(value),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(name),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (submittedName == null || !mounted || _busy) return;

    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      final saved = await ref
          .read(vaultProvider)
          .setCustomName(
            adapterId: adapterId,
            openid: target.session.openid,
            name: submittedName,
          );
      if (!mounted) return;
      final accounts = _accountsByChannel[adapterId]!;
      final index = accounts.indexWhere(
        (item) => item.session.openid == target.session.openid,
      );
      if (index >= 0) setState(() => accounts[index] = saved);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _message = '保存账号名称失败，请重试。';
        _messageIsError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmAndDeleteAccount(SavedSession target) async {
    if (_busy) return;
    final label = _displayName(target);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        final cs = Theme.of(context).colorScheme;
        return AlertDialog(
          title: const Text('删除账号'),
          content: Text(
            '确定要删除「$label」的本地凭据吗？\n\n'
            '仅移除本机保存记录，不影响当前渠道及其他渠道的其余账号，也不会让服务端凭据失效。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: cs.error,
                foregroundColor: cs.onError,
                minimumSize: const Size(0, 42),
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确认删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;

    final adapterId = _activeAdapterId;
    setState(() {
      _busy = true;
      _message = null;
      _messageIsError = false;
    });
    try {
      await ref
          .read(vaultProvider)
          .delete(adapterId: adapterId, openid: target.session.openid);
      if (!mounted) return;
      setState(() {
        _accountsByChannel[adapterId]?.removeWhere(
          (item) => item.session.openid == target.session.openid,
        );
        _message = '已删除「$label」的本地记录。';
        _messageIsError = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _message = '无法更新本地账号记录，请重试。';
          _messageIsError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scan() async {
    final adapter = await _adapterFor(_activeAdapterId);
    if (_busy) return;
    if (!mounted) return;
    final account = _activeAccount;
    final config = ref.read(configProvider).value;
    if (adapter == null || account == null || config == null) return;
    var session = account.session;
    if (adapter is WechatAdapter) {
      setState(() {
        _busy = true;
        _message = null;
      });
      try {
        final vault = ref.read(vaultProvider);
        session = await refreshWechatIfNeeded(
          ref.read(dioProvider),
          adapter.wxAppId,
          session,
        );
        if (!identical(session, account.session)) {
          final saved = await vault.saveSession(
            adapterId: adapter.adapterId,
            session: session,
            nickname: account.nickname,
          );
          if (!mounted) return;
          setState(() => _promoteLocalAccount(adapter.adapterId, saved));
        }
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _message = error == WechatRefreshFailure.reauthorize
              ? '微信授权已失效，请重新授权。'
              : '微信续期未完成，请稍后重试。';
          _messageIsError = true;
        });
        return;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      if (!mounted) return;
    }
    if (!session.isValid) {
      setState(() {
        _message = '凭据已过期，请重新登录。';
        _messageIsError = true;
      });
      return;
    }
    final qrCode = await ScannerPage.open(context);
    if (qrCode == null || !mounted) return;
    await ConfirmLoginSheet.show(
      context,
      qrCode: qrCode,
      adapter: adapter,
      session: session,
      config: config,
      qr: NeteaseQr(ref.read(dioProvider)),
      nickname: _displayName(account),
    );
  }

  static String _displayName(SavedSession item) {
    final name = item.customName;
    if (name != null && name.isNotEmpty) return name;
    final nick = item.nickname?.trim();
    return (nick != null && nick.isNotEmpty) ? nick : item.session.openid;
  }

  static String _compactId(String openid) {
    if (openid.length <= 18) return openid;
    return '${openid.substring(0, 8)}…${openid.substring(openid.length - 6)}';
  }

  static String _monogram(String name) {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '帐';
    return String.fromCharCode(trimmed.runes.first).toUpperCase();
  }

  static Color _adaptedAccent(BuildContext context, Color base) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? Color.lerp(base, Colors.white, 0.3)! : base;
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(configProvider);
    final device = ref.watch(deviceProvider);
    final ready =
        !_busy &&
        config.hasValue &&
        _adapterConfigured(config.requireValue, _activeAdapterId);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final spec = _activeSpec;
    final accent = _adaptedAccent(context, spec.accentColor);
    final accounts = _activeAccounts;
    final activeAccount = _activeAccount;
    final activeValid = activeAccount?.session.isValid ?? false;

    return Scaffold(
      appBar: AppBar(title: const Text('阴阳师扫码登录')),
      body: config.isLoading || device.isLoading || _restoring
          ? const Center(child: CircularProgressIndicator())
          : config.hasError || device.hasError
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '初始化失败: ${config.error ?? device.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                _ChannelSwitcherCard(
                  spec: spec,
                  accent: accent,
                  accountCount: accounts.length,
                  enabled: !_busy,
                  onTap: _openChannelPicker,
                ),
                const SizedBox(height: 14),
                _ActiveAccountHeroCard(
                  spec: spec,
                  accent: accent,
                  account: activeAccount,
                  valid: activeValid,
                  ready: ready,
                  onScan: _scan,
                  onLogin: _loginCurrentChannel,
                ),
                if (_busy) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: const LinearProgressIndicator(minHeight: 3),
                  ),
                ],
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  _StatusBanner(message: _message!, isError: _messageIsError),
                ],
                if (accounts.isNotEmpty) ...[
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Text(
                        '已保存账号',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: cs.surfaceContainerHighest.withValues(
                            alpha: 0.75,
                          ),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${accounts.length}',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const Spacer(),
                      FilledButton.tonalIcon(
                        onPressed: ready ? _loginCurrentChannel : null,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        icon: const Icon(
                          Icons.person_add_alt_1_rounded,
                          size: 16,
                        ),
                        label: const Text('添加账号'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < accounts.length; i++) ...[
                          if (i > 0) const Divider(indent: 64),
                          _AccountListTile(
                            account: accounts[i],
                            isActive: i == 0,
                            accent: accent,
                            enabled: !_busy,
                            onSelect: () => _activateAccount(accounts[i]),
                            onRename: () => _renameAccount(accounts[i]),
                            onDelete: () =>
                                _confirmAndDeleteAccount(accounts[i]),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      spec.loginHint,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                _DeviceAndSecurityFooter(device: device.value),
              ],
            ),
    );
  }
}

class _ChannelSwitcherCard extends StatelessWidget {
  const _ChannelSwitcherCard({
    required this.spec,
    required this.accent,
    required this.accountCount,
    required this.enabled,
    required this.onTap,
  });

  final _ChannelSpec spec;
  final Color accent;
  final int accountCount;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final countLabel = accountCount > 0 ? '已存 $accountCount 个账号' : '未添加账号';

    return Card(
      key: const Key('channel_switcher'),
      child: InkWell(
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.13),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(spec.icon, color: accent, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          spec.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accountCount > 0
                                ? accent.withValues(alpha: 0.12)
                                : cs.surfaceContainerHighest.withValues(
                                    alpha: 0.7,
                                  ),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            countLabel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accountCount > 0
                                  ? accent
                                  : cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spec.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '切换',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 2),
                    Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelPickerSheet extends StatelessWidget {
  const _ChannelPickerSheet({
    required this.specs,
    required this.activeAdapterId,
    required this.countsByChannel,
  });

  final List<_ChannelSpec> specs;
  final String activeAdapterId;
  final Map<String, int> countsByChannel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '切换登录渠道',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '各渠道账号独立保存，可随时切换使用',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              for (var i = 0; i < specs.length; i++) ...[
                if (i > 0) const SizedBox(height: 8),
                _ChannelOptionTile(
                  spec: specs[i],
                  selected: specs[i].id == activeAdapterId,
                  count: countsByChannel[specs[i].id] ?? 0,
                  onTap: () => Navigator.of(context).pop(specs[i].id),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _ChannelOptionTile extends StatelessWidget {
  const _ChannelOptionTile({
    required this.spec,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final _ChannelSpec spec;
  final bool selected;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final accent = _HomePageState._adaptedAccent(context, spec.accentColor);
    final countText = count > 0 ? '已存 $count 个' : '未添加';

    return Material(
      color: selected
          ? accent.withValues(alpha: 0.08)
          : cs.surfaceContainerHighest.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: selected
              ? accent.withValues(alpha: 0.55)
              : cs.outlineVariant.withValues(alpha: 0.45),
          width: selected ? 1.2 : 0.8,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(spec.icon, color: accent, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          spec.name,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: count > 0
                                ? accent.withValues(alpha: 0.12)
                                : cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            countText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: count > 0 ? accent : cs.onSurfaceVariant,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      spec.subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (selected)
                Icon(Icons.check_circle_rounded, color: accent, size: 22)
              else
                Icon(Icons.circle_outlined, color: cs.outlineVariant, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActiveAccountHeroCard extends StatelessWidget {
  const _ActiveAccountHeroCard({
    required this.spec,
    required this.accent,
    required this.account,
    required this.valid,
    required this.ready,
    required this.onScan,
    required this.onLogin,
  });

  final _ChannelSpec spec;
  final Color accent;
  final SavedSession? account;
  final bool valid;
  final bool ready;
  final VoidCallback onScan;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Card(
      key: const Key('active_account_hero'),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: account != null
              ? accent.withValues(alpha: isDark ? 0.35 : 0.25)
              : cs.outlineVariant.withValues(alpha: isDark ? 0.45 : 0.72),
          width: 0.9,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: isDark ? 0.14 : 0.06),
              (theme.cardTheme.color ?? cs.surface).withValues(alpha: 0),
            ],
          ),
        ),
        padding: const EdgeInsets.all(18),
        child: account == null
            ? _buildEmptyState(context, theme, cs)
            : _buildActiveState(context, theme, cs, account!),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(spec.icon, color: accent, size: 26),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '尚未添加${spec.name}账号',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '授权后即可一键扫描 PC 端二维码登录',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: ready ? onLogin : null,
          icon: Icon(
            spec.id == OfficialNeteaseAdapter.id
                ? Icons.open_in_new_rounded
                : Icons.qr_code_2_rounded,
          ),
          label: Text(spec.loginButtonLabel),
        ),
        const SizedBox(height: 10),
        Text(
          spec.loginHint,
          style: theme.textTheme.bodySmall?.copyWith(
            color: cs.onSurfaceVariant,
            height: 1.4,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveState(
    BuildContext context,
    ThemeData theme,
    ColorScheme cs,
    SavedSession active,
  ) {
    final name = _HomePageState._displayName(active);
    final compactId = _HomePageState._compactId(active.session.openid);
    final renewable =
        spec.id == WechatAdapter.id && canRefreshWechat(active.session);
    final statusBg = valid
        ? const Color(0xFF1B8A5A).withValues(alpha: 0.14)
        : cs.errorContainer.withValues(alpha: 0.9);
    final statusFg = valid
        ? (theme.brightness == Brightness.dark
              ? const Color(0xFF6EE7B7)
              : const Color(0xFF146C43))
        : cs.onErrorContainer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: accent.withValues(alpha: 0.3)),
              ),
              alignment: Alignment.center,
              child: Text(
                _HomePageState._monogram(name),
                style: theme.textTheme.titleLarge?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'ID: $compactId',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      fontFamily: 'monospace',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: statusBg,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    valid ? Icons.check_circle_rounded : Icons.schedule_rounded,
                    size: 14,
                    color: statusFg,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    valid
                        ? '凭据有效'
                        : renewable
                        ? '扫码时续期'
                        : '凭据已过期',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: statusFg,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: ready && (valid || renewable) ? onScan : null,
          icon: const Icon(Icons.qr_code_scanner_rounded),
          label: const Text('扫码登录 PC 端'),
        ),
        if (!valid) ...[
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: ready ? onLogin : null,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: Text('重新授权（${spec.name}）'),
          ),
        ],
      ],
    );
  }
}

class _AccountListTile extends StatelessWidget {
  const _AccountListTile({
    required this.account,
    required this.isActive,
    required this.accent,
    required this.enabled,
    required this.onSelect,
    required this.onRename,
    required this.onDelete,
  });

  final SavedSession account;
  final bool isActive;
  final Color accent;
  final bool enabled;
  final VoidCallback onSelect;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final name = _HomePageState._displayName(account);
    final compactId = _HomePageState._compactId(account.session.openid);
    final valid = account.session.isValid;

    return InkWell(
      onTap: enabled && !isActive ? onSelect : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 11, 6, 11),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isActive
                    ? accent.withValues(alpha: 0.14)
                    : cs.surfaceContainerHighest.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Text(
                _HomePageState._monogram(name),
                style: theme.textTheme.titleSmall?.copyWith(
                  color: isActive ? accent : cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: isActive
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (isActive) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.13),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '当前使用',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: accent,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          compactId,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        valid ? '· 有效' : '· 已过期',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: valid ? cs.onSurfaceVariant : cs.error,
                          fontWeight: valid ? FontWeight.w500 : FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (isActive)
              Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Icon(Icons.check_rounded, size: 18, color: accent),
              ),
            IconButton(
              onPressed: enabled ? onRename : null,
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: '修改账号名称',
              color: cs.onSurfaceVariant,
            ),
            IconButton(
              onPressed: enabled ? onDelete : null,
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              tooltip: '删除账号',
              color: cs.onSurfaceVariant,
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isError});

  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final bg = isError
        ? cs.errorContainer.withValues(alpha: 0.85)
        : cs.secondaryContainer.withValues(alpha: 0.75);
    final fg = isError ? cs.onErrorContainer : cs.onSecondaryContainer;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
            size: 18,
            color: fg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: fg,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeviceAndSecurityFooter extends StatelessWidget {
  const _DeviceAndSecurityFooter({required this.device});

  final DeviceProfile? device;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final sourceText = device?.source == DeviceIdSource.androidId
        ? '来源：设备固有 ANDROID_ID（卸载重装不变）'
        : '来源：本机生成（重装可能变化）';

    return Card(
      color: cs.surfaceContainerHighest.withValues(alpha: 0.38),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.smartphone_rounded,
                  size: 17,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '设备 udid: ${device?.udid ?? '-'}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: FontWeight.w600,
                          fontFamily: 'monospace',
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sourceText,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Divider(),
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.shield_outlined,
                  size: 17,
                  color: cs.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '安全提醒：不要在不信任的网络（如公共 Wi-Fi）下使用；'
                    '不要给陌生人扫码。删除本地记录不等于服务端凭据失效。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.45,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
