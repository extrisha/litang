import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';

/// 全局唯一的轻量提示（toast）。
///
/// 之前全项目有四种写法，风格各不相同：
///   1. 裸 `SnackBar(content: Text(...))` —— 贴底、方角、Material 深灰，
///      页面一多就显得"哪儿都能弹，但每处长得不一样"；
///   2. 手写 `behavior: SnackBarBehavior.floating` + 自己加圆角；
///   3. 带 action 的多行 `SnackBar`；
///   4. `runWithBlockingProgress` 的全屏遮罩卡片。
///
/// 统一成 iOS 的做法：一条**深色浮起圆角条（`AppRadius.lg`）**，[AppMotion.toast]（1.8 秒）后自动
/// 消失，不挡内容、不带按钮。
/// 需要用户做决定的（重试/取消/前往设置）应该用 `showAppDialog`，
/// 长任务的等待应该用 `runWithBlockingProgress`，都不该塞进 toast。
class AppToast {
  AppToast._();

  /// 停留时长与去重窗口都在 [AppMotion] 里（那里是"观感值"的唯一真值处）。
  static const Duration _duration = AppMotion.toast;
  static const Duration _dedupe = AppMotion.toastDedupe;

  /// 上一条消息与时间：连点同一句时不重复弹（避免刷屏）
  static String? _lastMessage;
  static DateTime? _lastAt;

  static void show(BuildContext context, String message) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    showWith(messenger, message, background: context.palette.hud);
  }

  /// 直接给 messenger：在 `await` 之后、`context` 不能再用的地方用它，
  /// 避免 `use_build_context_synchronously`。
  static void showWith(
    ScaffoldMessengerState messenger,
    String message, {
    Color? background,
  }) {
    if (message.trim().isEmpty) return;
    if (!messenger.mounted) return;

    final now = DateTime.now();
    final last = _lastAt;
    if (_lastMessage == message &&
        last != null &&
        now.difference(last) < _dedupe) {
      return;
    }
    _lastMessage = message;
    _lastAt = now;

    final viewportWidth = MediaQuery.sizeOf(messenger.context).width;
    final isWide =
        (AppMotion.isDesktop && viewportWidth >= 400) || viewportWidth >= 600;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppType.subhead,
              color: Colors.white,
              height: AppType.lineSnug,
            ),
          ),
          duration: _duration,
          behavior: SnackBarBehavior.floating,
          // 兜底色只有"没传 background 且没有 context"时才会用到；这里仍取
          // 主题里的 hud，不另存一个色值（早先是硬写的 0xF01C1C1E）。
          backgroundColor:
              background ??
              (messenger.mounted
                  ? messenger.context.palette.hud
                  : AppPalette.light.hud),
          elevation: 0,
          width: isWide ? 360 : null,
          margin: isWide
              ? null
              : const EdgeInsets.fromLTRB(
                  AppSpace.xxl,
                  0,
                  AppSpace.xxl,
                  AppSpace.xxl,
                ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
        ),
      );
  }
}
