import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../app_tokens.dart';
import 'app_motion.dart';

/// 统一的「可点行」。
///
/// 设置页这类列表里，之前同一个页面出现三种行为：
///   * 有的行整行可点（`ListTile.onTap`），
///   * 有的行只有右侧小按钮能点（`trailing: TextButton`，`onTap` 忘了传），
///   * 内部模式入口还挂在 `GestureDetector.onLongPress` 上，连点击反馈都没有。
///
/// 反馈走**视觉**，不依赖震动：按下时整行叠一层 [AppColors.pressOverlay]
/// （[AppMotion.press] 的时长），松手退掉。有些人常年关着系统震动，靠
/// HapticFeedback 做的"反馈"等于没有；这里用 `Listener` 而不是
/// `GestureDetector`，不参与手势竞技场，所以不会抢掉 `ListTile` 自己的点击。
class AppTile extends StatefulWidget {
  const AppTile({
    super.key,
    required this.title,
    this.icon,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.destructive = false,
    this.iconColor,
    this.busy = false,
  });

  final String title;
  final IconData? icon;
  final String? subtitle;

  /// 右侧内容（"清理"这种动作按钮、开关、箭头）。它自己也是热区——
  /// 点它会走它自己的回调，不会和整行的 [onTap] 打架。
  final Widget? trailing;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 破坏性操作：图标与标题都用危险色
  final bool destructive;

  final Color? iconColor;

  /// 正在执行中：右侧换成菊花，并禁止重复点击
  final bool busy;

  @override
  State<AppTile> createState() => _AppTileState();
}

class _AppTileState extends State<AppTile> {
  bool _pressed = false;

  bool get _enabled =>
      (widget.onTap != null || widget.onLongPress != null) && !widget.busy;

  void _setPressed(bool value) {
    if (_pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.destructive
        ? AppColors.danger
        : (widget.iconColor ?? AppColors.usstRed);

    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedContainer(
        // 用自己画的底色做按压反馈，而不是 ListTile 的 ink highlight：
        // highlight 由最近的 Material 绘制，在外层做任何变换时它会露白，
        // 看起来"没盖满"。底色 + pressOverlay 这层不会跟着变形状。
        duration: AppMotion.of(context, AppMotion.press),
        curve: AppMotion.standard,
        color: _pressed && _enabled
            ? AppColors.pressOverlay
            : Colors.transparent,
        // ListTile 的直接父级必须是 Material（框架会因为父级带底色而 assert
        // "ink splashes may be invisible"），所以底色在外、Material 在中。
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            splashColor: Colors.transparent,
            leading: widget.icon == null
                ? null
                : Icon(
                    widget.icon,
                    size: 20,
                    color: _enabled ? accent : AppColors.textMuted,
                  ),
            title: Text(
              widget.title,
              style: TextStyle(
                fontSize: AppType.body,
                color: widget.destructive
                    ? AppColors.danger
                    : AppColors.textPrimary,
              ),
            ),
            subtitle: widget.subtitle == null
                ? null
                : Text(
                    widget.subtitle!,
                    style: const TextStyle(
                      fontSize: AppType.caption1,
                      color: AppColors.textSecondary,
                    ),
                  ),
            trailing: widget.busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : widget.trailing,
            onTap: _enabled ? widget.onTap : null,
            onLongPress: widget.busy ? null : widget.onLongPress,
          ),
        ),
      ),
    );
  }
}
