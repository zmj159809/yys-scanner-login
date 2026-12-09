import '../core/config/channel_config.dart';
import '../core/protocol/ysdk_qq.dart';

/// 渠道适配器统一接口。
///
/// 注意 `adapterId` 与 `loginChannel` 的区别（上游 channelmgr.py:551-558）：
/// 应用宝 QQ 与微信**共用** `loginChannel = myapp` 及同一份 g37 云端配置，
/// 仅适配器与 uuid 前缀不同。所以是「8 份云端配置 + 9 个客户端适配器」。
abstract interface class ChannelAdapter {
  /// 客户端适配器标识，例如 `myapp_qq`。
  String get adapterId;

  /// 提交给 uni_sauth / qrcode 的渠道名，例如 `myapp`。
  String get loginChannel;

  String get displayName;

  /// WebView 登录入口；纯扫码渠道可为 null。
  String? get loginUrl;

  Future<Map<String, Object?>> buildChannelData({
    required MyappSession session,
    required String gameId,
    required ClientVersions versions,
  });
}
