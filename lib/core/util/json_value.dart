/// 宽松的 JSON 数值读取。
///
/// **真机实测坑（iQOO Neo8 / Android 16）**：腾讯 YSDK 会把数字字段返回成字符串
/// （如 `"ret":"0"`、`"expiresIn":"5184000"`），直接 `as num?` 会抛
/// `type 'String' is not a subtype of type 'num?' in type cast`，
/// 表现为授权明明成功但 App 报「登录失败」。
/// 网易 MPay 的 code/subcode 同样可能如此，故统一走这里。
library;

int? asInt(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is bool) return value ? 1 : 0;
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return null;
    return int.tryParse(s) ?? double.tryParse(s)?.toInt();
  }
  return null;
}
