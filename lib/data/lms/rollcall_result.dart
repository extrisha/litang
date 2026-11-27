/// 签到提交结果。
class SignResult {
  const SignResult({required this.success, this.message, this.statusName});

  final bool success;
  final String? message;

  /// 服务端返回的状态名，如「已签到」「迟到」。
  final String? statusName;
}
