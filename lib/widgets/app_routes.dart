import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import 'app_motion.dart';

/// 全局页面路由观察者：供需要在被覆盖/恢复时感知可见性的页面（如屏幕常亮/亮度控制）订阅。
final RouteObserver<PageRoute<dynamic>> appRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// 桌面端嵌套内容区 Navigator 专用路由观察者，避免与根级共享实例触发重复绑定断言。
final RouteObserver<PageRoute<dynamic>> appContentRouteObserver =
    RouteObserver<PageRoute<dynamic>>();

/// 按当前路由所属的 Navigator 返回对应的 [RouteObserver]。
RouteObserver<PageRoute<dynamic>> routeObserverFor(BuildContext context) {
  final route = ModalRoute.of(context);
  final rootNav = Navigator.maybeOf(context, rootNavigator: true);
  if (route != null &&
      rootNav != null &&
      !identical(route.navigator, rootNav)) {
    return appContentRouteObserver;
  }
  return appRouteObserver;
}

/// 当前页面路由是否处于最顶层且未被根级弹窗/浮层遮挡。
bool isPageRouteTopmost(BuildContext context) {
  final route = ModalRoute.of(context);
  if (route == null || !route.isCurrent) return false;
  final rootNav = Navigator.maybeOf(context, rootNavigator: true);
  if (rootNav != null &&
      !identical(rootNav, route.navigator) &&
      rootNav.canPop()) {
    return false;
  }
  return true;
}

/// 当前焦点是否位于文本输入框内（避免快捷键抢占输入）。
bool isTextInputFocused() {
  final focus = FocusManager.instance.primaryFocus;
  if (focus == null) return false;
  if (focus.debugLabel == 'EditableText') return true;
  final ctx = focus.context;
  if (ctx == null) return false;
  return ctx.widget is EditableText ||
      ctx.findAncestorWidgetOfExactType<EditableText>() != null;
}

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
