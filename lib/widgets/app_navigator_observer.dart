import 'package:flutter/widgets.dart';

/// 页面跳转时收掉键盘。
///
/// 为什么需要它：Flutter 会给每个路由一个 `FocusScope`。push 时新路由的 scope
/// 成为 primary，键盘收起；**pop 回来时旧 scope 又变回 primary，里面那个
/// `TextField` 仍然是它的 focused child，于是焦点被恢复、键盘自己又弹出来**——
/// 表现就是「点进内页，返回时莫名其妙拉起键盘」。
///
/// 所以在 push 的瞬间把焦点彻底清掉（`unfocus()` 清的是当前 focused child，
/// 不只是 scope），返回时旧页面就没有"记得住的输入框"了。
///
/// 两个边界：
///   * 对话框 / 底部弹层（[PopupRoute]）不动：口令输入、发帖这类弹层里
///     用户正在打字，被收掉键盘会很突兀；
///   * 首屏（`previousRoute == null`）不动：没有"上一页"可返回。
class DismissKeyboardObserver extends NavigatorObserver {
  DismissKeyboardObserver();

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute == null) return;
    if (route is PopupRoute) return;
    _dismiss();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is PopupRoute) return;
    _dismiss();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (newRoute is PopupRoute) return;
    _dismiss();
  }

  static void _dismiss() {
    FocusManager.instance.primaryFocus?.unfocus();
  }
}
