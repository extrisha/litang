import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../app_tokens.dart';
import 'app_motion.dart';

/// 全 App 的弹层入口：iOS 观感的 alert / sheet。
///
/// 别直接调 `showDialog` / `showModalBottomSheet`——那两套用的是 Material 的
/// 参数（150ms 的 fade + scale 0.85、黑 54% 遮罩、easeOutCubic），和页面转场
/// 的 iOS 曲线、300ms 时长对不上，观感会"两种系统混着来"。
///
/// 这里统一：遮罩黑 20%（iOS 的 dimming 程度）、往返都走 [AppMotion] 的
/// 时长与曲线，系统开了「移除动画」时直接不播。

/// iOS 的遮罩是黑 20%，不是 Material 的黑 54%。
const Color _appBarrierColor = AppColors.scrim;

/// iOS 观感的底部弹层。
///
/// 保留 `showModalBottomSheet` 的全部行为（拖拽关闭、`DraggableScrollableSheet`、
/// `isScrollControlled`），只把入场/退场的时长、曲线、遮罩换成统一的。
///
/// 圆角和底色**不再由调用点传**：统一白底 + 顶部圆角 [AppRadius.xxl]（20），
/// 和 iOS 的 sheet 一致。之前各页面自己写，出现了 20 / 16 两种圆角和
/// 「白底 + shape」/「透明底 + 内容自绘容器」两套写法。
///
/// [showGrabber] 默认开启：顶部一条 36×5 的灰色小横条。内容里用了
/// `DraggableScrollableSheet` 的调用点要传 `false`（外面多套一层 Column 会改变
/// 高度约束），那种情况自己在内容顶部放 [AppSheetGrabber]。
Future<T?> showAppSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool showDragHandle = false,
  bool showGrabber = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
  Color? backgroundColor,
  ShapeBorder? shape,
  BoxConstraints? constraints,
}) {
  final reduce = AppMotion.reduce(context);
  final style = reduce
      ? const AnimationStyle(
          duration: Duration.zero,
          reverseDuration: Duration.zero,
        )
      : const AnimationStyle(
          duration: AppMotion.base,
          curve: AppMotion.emphasized,
          reverseDuration: AppMotion.quick,
          reverseCurve: AppMotion.exit,
        );

  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    showDragHandle: showDragHandle,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    backgroundColor: backgroundColor ?? Colors.white,
    shape:
        shape ??
        const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xxl),
          ),
        ),
    constraints: constraints,
    clipBehavior: Clip.antiAlias,
    barrierColor: _appBarrierColor,
    sheetAnimationStyle: style,
    builder: (sheetContext) {
      final child = builder(sheetContext);
      if (!showGrabber) return child;
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const AppSheetGrabber(),
          Flexible(child: child),
        ],
      );
    },
  );
}

/// 弹层顶部的 iOS 小横条（36×5，圆角 2.5）。
///
/// `showAppSheet` 默认会加；用了 `DraggableScrollableSheet` 的调用点自己放一个。
class AppSheetGrabber extends StatelessWidget {
  const AppSheetGrabber({super.key, this.padding});

  final EdgeInsets? padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding:
          padding ??
          const EdgeInsets.only(top: AppSpace.sm, bottom: AppSpace.sm),
      child: Center(
        child: Container(
          width: 36,
          height: 5,
          decoration: BoxDecoration(
            color: AppColors.borderStrong,
            borderRadius: BorderRadius.circular(AppRadius.hairline),
          ),
        ),
      ),
    );
  }
}

/// iOS 观感的弹窗：遮罩淡入 + 内容从 1.15 缩回原位。
///
/// 用 `showGeneralDialog` 而不是 `showDialog`：后者的转场（fade + scale 0.85、
/// 150ms）写死在 `DialogRoute` 里，主题改不到。
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  bool useSafeArea = true,
  Color? barrierColor,
  String? barrierLabel,
  RouteSettings? routeSettings,
  double startScale = AppMotion.dialogScale,
}) {
  final reduce = AppMotion.reduce(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel:
        barrierLabel ??
        MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: barrierColor ?? _appBarrierColor,
    transitionDuration: reduce ? Duration.zero : AppMotion.base,
    useRootNavigator: useRootNavigator,
    routeSettings: routeSettings,
    pageBuilder: (dialogContext, _, _) {
      final content = builder(dialogContext);
      return useSafeArea ? SafeArea(child: content) : content;
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, child) {
      if (reduce) return child;
      // 用 drive 而不是 CurvedAnimation：transitionBuilder 会随键盘、重建
      // 反复执行，每次都新建 CurvedAnimation 会往 route 的 animation 上
      // 累计监听（而没人 dispose）。
      final curved = animation.drive(CurveTween(curve: AppMotion.emphasized));
      if (startScale == 1) {
        // 全屏遮罩这类：iOS 的 HUD 只淡入，不做缩放
        return FadeTransition(opacity: curved, child: child);
      }
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          // 框架里别处也有 ScaleTransition（按钮状态层等），给这层一个 key
          // 让测试和调试都能精确指到"弹窗本身"
          key: const ValueKey<String>('app-dialog-scale'),
          scale: Tween<double>(begin: startScale, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  );
}
