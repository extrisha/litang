import 'dart:async';

import 'package:flutter/material.dart';

import '../app_tokens.dart';
import 'app_overlays.dart';
import 'app_spinner.dart';
import 'app_surfaces.dart';

/// 当前是否已有一个遮罩在显示。
///
/// 连点很容易触发两次「打开网页端」之类的操作，叠出两个 `barrierDismissible: false`
/// 的遮罩；之后两次 `pop` 会把路由栈弹错——最坏情况下把页面本身弹掉。
bool _progressVisible = false;

/// 在「不可取消的遮罩」下执行一段异步任务，无论成功、失败还是抛异常，
/// 都保证遮罩被关掉。
///
/// 关遮罩只有一条正确路径：**拿着遮罩自己的路由句柄去关**。
/// 两种错法都踩过：
///   * `Navigator.pop()` 关的是栈顶——遮罩已经不在栈顶时，弹掉的是用户正在看的
///     那个页面；
///   * 用 `builder` 里捕获的 `dialogContext` 判断——任务几乎瞬间完成时（静默登录
///     命中缓存、立刻抛异常），路由还没 build，捕获到的是 null，`finally` 里什么都
///     没关，于是这块 `barrierDismissible: false` 的遮罩永久留在屏上，
///     **整个 App 点不动**（表现为「登录之后什么都不能点了」）。
Future<T> runWithBlockingProgress<T>(
  BuildContext context,
  String message,
  Future<T> Function() task,
) async {
  // 没有 context 可用时就不弹遮罩，直接跑任务
  if (!context.mounted) return task();

  // 已经有一个遮罩：绝不再叠一个
  if (_progressVisible) return task();

  _progressVisible = true;
  AppDialogRoute<void>? route;
  try {
    final pushed = showAppDialogRoute<void>(
      context: context,
      barrierDismissible: false,
      // iOS 的 HUD 只淡入，不从 1.15 弹出来
      startScale: 1,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxl),
            child: AppCard(
              // 按内容收拢成居中卡片，不铺满屏宽
              width: null,
              radius: AppRadius.card,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.xxl,
                vertical: AppSpace.lg,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const AppSpinner.hud(),
                  const SizedBox(width: AppSpace.lg),
                  Flexible(
                    child: Text(
                      message,
                      style: const TextStyle(fontSize: AppType.body),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    route = pushed.route;
    unawaited(pushed.future);
    return await task();
  } finally {
    if (route != null) {
      _dismiss(route);
    }
    _progressVisible = false;
  }
}

/// 关掉遮罩：还在栈顶就正常 pop（带淡出），已经不在栈顶就直接摘掉，
/// **绝不 pop 别人的页面**。
void _dismiss(AppDialogRoute<void> route) {
  final navigator = route.navigator;
  if (navigator == null || !route.isActive) return;
  if (route.isCurrent) {
    navigator.pop();
  } else {
    navigator.removeRoute(route);
  }
}
