import 'package:material_ui/material_ui.dart';

import '../channels/impl/official_netease_adapter.dart';
import '../core/protocol/http.dart';
import '../core/protocol/ysdk_qq.dart';

/// 官服网易大神预授权登录页。
///
/// 流程：
/// 1. 自动注册/复用固定 `mpayDeviceId` 并申请 `access_token`；
/// 2. 拉起手机上安装的正版「网易大神」App 点确认授权；
/// 3. 用户切回本 App（监听 `AppLifecycleState.resumed` 自动换票，或手动点完成）。
class OfficialLoginPage extends StatefulWidget {
  const OfficialLoginPage({super.key, required this.adapter});

  final OfficialNeteaseAdapter adapter;

  static Future<({MyappSession session, String? nickname})?> open(
    BuildContext context, {
    required OfficialNeteaseAdapter adapter,
  }) => Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => OfficialLoginPage(adapter: adapter)),
  );

  @override
  State<OfficialLoginPage> createState() => _OfficialLoginPageState();
}

class _OfficialLoginPageState extends State<OfficialLoginPage>
    with WidgetsBindingObserver {
  bool _busy = true;
  bool _waitingResume = false;
  bool _completed = false;
  String _status = '正在向网易 MPay 申请预授权…';
  String? _error;

  String? _deviceId;
  String? _accessToken;
  Uri? _authUri;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _prepareAndLaunch();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _waitingResume &&
        !_busy &&
        !_completed) {
      _waitingResume = false;
      _completeAuth(autoTriggered: true);
    }
  }

  Future<void> _prepareAndLaunch() async {
    setState(() {
      _busy = true;
      _waitingResume = false;
      _deviceId = null;
      _accessToken = null;
      _authUri = null;
      _error = null;
      _status = '正在向网易 MPay 申请预授权…';
    });
    try {
      final prep = await widget.adapter.prepareDashenAuth();
      if (!mounted) return;
      _deviceId = prep.deviceId;
      _accessToken = prep.accessToken;
      _authUri = prep.authUri;
      await _launchDashen();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '申请预授权失败: $e';
        _status = '预授权准备失败';
      });
    }
  }

  Future<void> _launchDashen() async {
    final uri = _authUri;
    if (uri == null) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = '正在拉起网易大神 App…';
    });
    final launched = await widget.adapter.launchDashen(uri);
    if (!mounted) return;
    if (launched) {
      _waitingResume = true;
      setState(() {
        _busy = false;
        _status = '请在「网易大神」中点击确认授权，完成后切回本应用即可自动登录。';
      });
    } else {
      setState(() {
        _busy = false;
        _status = '未能拉起网易大神';
        _error = '未检测到「网易大神」App 或系统拦截了跳转，请先安装并登录网易大神后重试。';
      });
    }
  }

  Future<void> _completeAuth({bool autoTriggered = false}) async {
    final deviceId = _deviceId;
    final accessToken = _accessToken;
    if (deviceId == null || accessToken == null || _busy || _completed) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = '正在向网易服务端换取官服长期凭据…';
    });
    try {
      final res = await widget.adapter.completeLogin(
        deviceId: deviceId,
        accessToken: accessToken,
      );
      _completed = true;
      if (!mounted) return;
      Navigator.of(context).pop((session: res.session, nickname: res.nickname));
    } on ProtocolException catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _waitingResume = true;
        _status = '等待网易大神授权确认';
        _error = autoTriggered
            ? '尚未检测到授权完成（${e.message}）。请确认已在网易大神点击同意，或重新发起授权。'
            : '换取凭据失败: ${e.message}';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = '换取凭据失败';
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final hasPreauth = _accessToken != null && _authUri != null;

    return Scaffold(
      appBar: AppBar(title: const Text('官方服（网易大神授权）')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '登录说明',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '1. 本应用会向网易 MPay 申请一次性预授权码，并拉起正版「网易大神」App；\n'
                    '2. 你只需在网易大神中点击确认授权，无需在本应用输入网易密码或验证码；\n'
                    '3. 点击确认后直接切回本应用，系统会自动完成登录并安全保存官服凭据。',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_busy) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: const LinearProgressIndicator(minHeight: 4),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    _status,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.error,
                        height: 1.45,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (hasPreauth) ...[
            FilledButton.icon(
              onPressed: _busy ? null : () => _completeAuth(),
              icon: const Icon(Icons.check_circle_outline),
              label: const Text('我已在网易大神确认，完成登录'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _launchDashen,
              icon: const Icon(Icons.open_in_new),
              label: const Text('重新拉起网易大神'),
            ),
            const SizedBox(height: 12),
          ],
          TextButton.icon(
            onPressed: _busy ? null : _prepareAndLaunch,
            icon: const Icon(Icons.refresh),
            label: const Text('重新申请预授权码'),
          ),
        ],
      ),
    );
  }
}
