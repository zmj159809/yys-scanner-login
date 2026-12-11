import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../channels/impl/oppo_adapter.dart';
import '../core/protocol/http.dart';
import '../core/protocol/oppo_consts.dart';
import '../core/protocol/oppo_game_sdk.dart';
import '../core/protocol/oppo_login.dart';
import '../core/protocol/oppo_open_account.dart';
import '../core/protocol/ysdk_qq.dart';

class OppoLoginPage extends StatefulWidget {
  const OppoLoginPage({
    super.key,
    required this.adapter,
    required this.login,
    required this.identity,
    this.bridge,
  });

  final OppoAdapter adapter;
  final OppoLogin login;
  final OppoDeviceIdentity identity;
  final OppoNativeBridge? bridge;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required OppoAdapter adapter,
    required OppoLogin login,
    required OppoDeviceIdentity identity,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          OppoLoginPage(adapter: adapter, login: login, identity: identity),
    ),
  );

  @override
  State<OppoLoginPage> createState() => _OppoLoginPageState();
}

class _OppoLoginPageState extends State<OppoLoginPage> {
  late final OppoNativeBridge _bridge = widget.bridge ?? OppoNativeBridge();
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final config = jsonEncode(
        OppoNativeConsts.nativeConfig(
          guid: widget.identity.guid,
          guidUuid: widget.identity.guidUuid,
          deviceId: widget.identity.guid,
        ),
      );
      final native = await _bridge.login(config);
      if (!mounted) return;
      if (native.isCancelled) {
        Navigator.of(context).pop();
        return;
      }
      if (!native.isOk) {
        throw ProtocolException(
          'oppo_native',
          native.message ?? 'OPPO 网页登录失败',
          code: int.tryParse(native.code ?? ''),
        );
      }
      final loginResp = native.loginResp!;
      final prepared = await widget.login.prepare(
        loginResp: loginResp,
        state: const OppoOpenAccountState(),
      );
      if (!mounted) return;
      final selected = await _selectAccount(prepared.roles);
      if (selected == null) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = '未选择 OPPO 游戏账号';
          });
        }
        return;
      }
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final extra = <String, Object?>{
        'loginResp': loginResp,
        'oppoOpenAccount': prepared.state.toJson(),
        'chosenAccount': selected.toJson(),
        'sdkVersion': '6070105',
        'age': prepared.userLogin.age,
        'deviceId': prepared.state.deviceId,
      };
      final session = MyappSession(
        atk: prepared.userLogin.ticket,
        openid: selected.accountId,
        atkExpire: 30 * 86400,
        issuedAt: now,
        extra: extra,
      );
      if (!mounted) return;
      Navigator.of(context)
          .pop((session: session, nickname: selected.displayName));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is ProtocolException ? e.message : '$e';
      });
    }
  }

  Future<OppoGameAccount?> _selectAccount(
    List<OppoGameAccount> accounts,
  ) async {
    if (accounts.length == 1) return accounts.first;
    return showDialog<OppoGameAccount>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择 OPPO 游戏账号'),
        children: [
          for (var i = 0; i < accounts.length; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(accounts[i]),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  '${accounts[i].displayName}'
                  '${accounts[i].realmName.isEmpty ? '' : ' · ${accounts[i].realmName}'}'
                  '${accounts[i].roleLevel > 0 ? ' · Lv.${accounts[i].roleLevel}' : ''}',
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('OPPO 账号登录')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_busy) const CircularProgressIndicator(),
              if (_busy) const SizedBox(height: 16),
              if (_busy)
                const Text(
                  '正在打开 OPPO 官方网页登录…\n支持手机验证码或账号密码登录',
                  textAlign: TextAlign.center,
                ),
              if (_error != null)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: cs.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: cs.onErrorContainer),
                  ),
                ),
              if (!_busy && _error != null) ...[
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _start,
                  child: const Text('重新打开 OPPO 登录'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
