import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'app_motion.dart';

/// 全 App 的页面路由入口。别直接 `new MaterialPageRoute`。
///
/// **Apple 平台**用 [AppCupertinoPageRoute]：只有 Cupertino 那套带**左边缘
/// 右滑返回**手势。视觉上再怎么像 iOS，手指一摸左边缘没反应就露馅了。
///
/// **其他平台**继续用 [MaterialPageRoute]：Android 10+ 的系统返回手势本来
/// 就吃屏幕边缘，再叠一个 Flutter 的拖拽手势会互相抢。
///
/// 两边的转场都是 iOS 观感（Android 侧由 `AppPageTransitionsBuilder` 提供），
/// 系统开「移除动画」时都直接切页。
Route<T> appRoute<T>(
  WidgetBuilder builder, {
  bool fullscreenDialog = false,
  RouteSettings? settings,
  bool maintainState = true,
}) {
  final apple =
      defaultTargetPlatform == TargetPlatform.iOS ||
      defaultTargetPlatform == TargetPlatform.macOS;

  Widget wrapped(BuildContext context) => AppMotion.isDesktop
      ? SelectionArea(child: builder(context))
      : builder(context);

  if (apple) {
    return AppCupertinoPageRoute<T>(
      builder: wrapped,
      fullscreenDialog: fullscreenDialog,
      settings: settings,
      maintainState: maintainState,
    );
  }
  return MaterialPageRoute<T>(
    builder: wrapped,
    fullscreenDialog: fullscreenDialog,
    settings: settings,
    maintainState: maintainState,
  );
}

/// iOS 原生转场 + 边缘返回手势，时长按 iOS 的 350ms 而不是 Flutter 默认的 500ms。
///
/// 另外补了 `AppMotion.reduce` 门控：`CupertinoPageRoute` 自己不看
/// `MediaQuery.disableAnimations`（那是 Material 的 `PageTransitionsTheme` 的事）。
class AppCupertinoPageRoute<T> extends CupertinoPageRoute<T> {
  AppCupertinoPageRoute({
    required super.builder,
    super.fullscreenDialog,
    super.settings,
    super.maintainState,
  });

  @override
  Duration get transitionDuration => AppMotion.page;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduce(context)) return child;
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}
