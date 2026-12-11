import 'ysdk_qq.dart';

/// 登录页展示二维码所需的数据。
///
/// 微信返回的是 PNG base64，华为/荣耀返回的是可编码成 QR 的文本 URL。
class QrLoginChallenge {
  const QrLoginChallenge({
    this.content,
    this.imageBase64,
    this.state = const {},
  }) : assert(content != null || imageBase64 != null);

  final String? content;
  final String? imageBase64;
  final Map<String, Object?> state;
}

enum QrPollStatus { waiting, scanned, success, expired, failed }

class QrPollResult {
  const QrPollResult(this.status, {this.message, this.session, this.nickname})
    : assert(status != QrPollStatus.success || session != null);

  final QrPollStatus status;
  final String? message;
  final MyappSession? session;
  final String? nickname;
}

/// 纯 Dart 扫码登录流程。页面只负责展示、轮询和退出。
abstract interface class QrLoginFlow {
  String get title;
  String get instruction;
  Future<QrLoginChallenge> start();

  /// 单次轮询。长轮询渠道（微信）可以阻塞几十秒。
  ///
  /// [onStage] 用于在“已确认、正在换票”等耗时阶段向页面回报进度，
  /// 避免手机确认后页面长时间停在“等待扫码”。
  Future<QrPollResult> poll(
    QrLoginChallenge challenge, {
    void Function(String message)? onStage,
  });

  /// 两次轮询之间的间隔。长轮询接口本身会阻塞，间隔可以设得很小。
  Duration get pollInterval => const Duration(milliseconds: 1500);
}
