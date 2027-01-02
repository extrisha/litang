import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/auth_session_coordinator.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../pages/chaoxing_login_page.dart';
import '../pages/login_page.dart';
import 'app_notice.dart';
import 'app_routes.dart';
import 'app_toast.dart';
import 'async_state.dart';

/// 「要登录哪个系统」这件事只有一处定义。
///
/// 统一前同一件事散在 20 多处，措辞各不相同：`请先登录教务系统` / `未登录教务系统` /
/// `请先登录统一身份认证后查询全校排课` / `请先登录学习通` / `学习通未登录` /
/// `学习通登录已失效` / `学习通未登录或登录已过期，点上方按钮重新登录`。
/// 用户看到的是"每个页面各说一套"，测试也只能一个个盯字面量。
enum AuthGate {
  /// 统一身份认证（教务：课表、成绩、排名、空间预约…）
  jwgl(name: '教务系统', loginLabel: '去登录'),

  /// 学习通 / 超星（签到、作业、考试）
  chaoxing(name: '学习通', loginLabel: '去登录'),

  /// 一网畅学（TRONCLASS 论坛、作业）
  tron(name: '一网畅学', loginLabel: '去登录');

  const AuthGate({required this.name, required this.loginLabel});

  /// 系统名（用在「请先登录<系统>」里）
  final String name;

  /// 登录按钮文案
  final String loginLabel;

  /// 完全没登录
  String get message => '请先登录$name';

  /// 有过会话但已经失效
  String get expiredMessage => '$name登录已失效，请重新登录';

  /// 「登录了才能做某件事」的说法（例如「查询全校排课」）
  String messageFor(String action) => '请先登录$name后$action';

  /// 反查：这条文案是不是「要登录」（页面只有一段 `_error` 时用它分流）。
  static AuthGate? parse(String message) {
    for (final gate in AuthGate.values) {
      if (message == gate.expiredMessage) return gate;
      if (message.startsWith('请先登录${gate.name}')) return gate;
    }
    const authCues = <String>['登录已失效', '登录失效', '未登录', '重新登录'];
    if (authCues.any(message.contains)) {
      if (message.contains('学习通')) return AuthGate.chaoxing;
      if (message.contains('一网畅学')) return AuthGate.tron;
      if (message.contains('教务') || message.contains('统一身份认证')) {
        return AuthGate.jwgl;
      }
    }
    return null;
  }
}

/// 打开对应系统的登录页，返回是否登录成功。
///
/// 以前三个页面各自 `Navigator.push(appRoute((_) => LoginPage()))`，再各自去问
/// 「现在登录上了吗」。入口收在这里，登录方式变了只要改一处。
Future<bool> openAuthLogin(BuildContext context, AuthGate gate) async {
  if (!context.mounted) return false;
  switch (gate) {
    case AuthGate.chaoxing:
      await Navigator.of(context)
          .push(appRoute<void>((_) => const ChaoxingLoginPage()));
      return ChaoxingAuth.instance.isLoggedIn;
    case AuthGate.jwgl:
    case AuthGate.tron:
      final previousAccount = JwglAuth.instance.activeAccount;
      final ok = await Navigator.of(context)
          .push(appRoute<bool>((_) => const LoginPage()));
      final currentAccount = JwglAuth.instance.activeAccount;
      if (ok == true && currentAccount.isNotEmpty) {
        await AuthSessionCoordinator.onLoginSucceeded(
          previousAccount: previousAccount,
          currentAccount: currentAccount,
        );
      }
      return JwglAuth.instance.client != null;
  }
}

/// 轻提示版的「要登录」。
///
/// 只用于"点了一下但当前没有权限"的即时反馈；页面级仍然应该用
/// [LoginRequiredNotice] 或 `AsyncStateView(error: …)`，因为 toast 会飘走。
void showAuthToast(BuildContext context, AuthGate gate) {
  AppToast.show(context, gate.message);
}

/// 页面级错误占位：是「需要登录」就给登录入口（重试一万次也不会成功），
/// 其余错误照旧给「重试」。
///
/// 各页面只有一段 `_error`（网络失败和未登录都写在这里），这个组件按文案
/// 反查系统，把按钮换掉，页面不用为登录态单独加分支。
class AuthAwareErrorState extends StatelessWidget {
  const AuthAwareErrorState({
    super.key,
    required this.message,
    required this.onRetry,
    this.gate,
    this.secondaryLabel,
    this.onSecondary,
    this.compact = false,
  });

  final String message;

  /// 重试（也可能是登录成功后的重新加载）
  final VoidCallback onRetry;

  /// 显式指定系统；不传就从 [message] 反查
  final AuthGate? gate;

  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final gate = this.gate ?? AuthGate.parse(message);
    if (gate == null) {
      return AsyncStateView(
        error: message,
        onRetry: onRetry,
        secondaryLabel: secondaryLabel,
        onSecondary: onSecondary,
        compact: compact,
      );
    }
    return AsyncStateView(
      error: message,
      errorIcon: PhosphorIconsRegular.lock,
      // 按钮文案由系统决定（去登录），点完登录成功再重新加载
      retryLabel: gate.loginLabel,
      onRetry: () async {
        final ok = await openAuthLogin(context, gate);
        if (ok && context.mounted) onRetry();
      },
      secondaryLabel: secondaryLabel,
      onSecondary: onSecondary,
      compact: compact,
    );
  }
}

///
/// 用它替代各页面自己拼的「错误文案 + 重试按钮」——未登录不是网络错误，
/// 重试一万次也不会成功，给登录入口才有用。
class LoginRequiredNotice extends StatelessWidget {
  const LoginRequiredNotice({
    super.key,
    this.gate = AuthGate.jwgl,
    this.expired = false,
    this.action,
    this.onLogin,
    this.margin = const EdgeInsets.fromLTRB(
      AppSpace.lg,
      AppSpace.sm,
      AppSpace.lg,
      AppSpace.sm,
    ),
    this.dense = false,
  });

  final AuthGate gate;

  /// true = 会话失效（"登录已失效，请重新登录"），false = 从未登录
  final bool expired;

  /// 具体动作（「查询全校排课」「查看成绩」…）；给了就变成"登录后才能…"
  final String? action;

  final VoidCallback? onLogin;
  final EdgeInsetsGeometry margin;
  final bool dense;

  String get message {
    if (expired) return gate.expiredMessage;
    final action = this.action;
    return action == null ? gate.message : gate.messageFor(action);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppNoticeBlock(
      tone: AppNoticeTone.info,
      dense: dense,
      margin: margin,
      icon: PhosphorIconsRegular.lock,
      message: message,
      action: onLogin == null
          ? null
          : TextButton(
              onPressed: onLogin,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: p.usstRedText,
              ),
              child: Text(
                gate.loginLabel,
                style: const TextStyle(fontSize: AppType.footnote),
              ),
            ),
    );
  }
}
