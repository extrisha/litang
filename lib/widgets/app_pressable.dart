import 'package:flutter/material.dart';

import '../app_palette.dart';
import 'app_motion.dart';

/// 给任意可点元素加「按下变色」的视觉反馈。
///
/// 项目里大量可点元素是裸 `GestureDetector`（筛选 chip、tab、用户卡、标签…），
/// 全局又关掉了水波（`NoSplash`），所以点下去屏幕上什么都不会发生——只有
/// `AppTile` 那种包过的才有反馈。
///
/// 这层用 [Container.foregroundDecoration] 把半透明色**叠在内容之上**：
///   * 不改变布局，chip 自己的圆角/描边保持原样；
///   * 圆角交给 [borderRadius]，和元素形状对齐；
///   * 用 `Listener` 而不是 `GestureDetector`，不参与手势竞技场，
///     不会抢掉 child 内部自己的点击。
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.enabled = true,
    this.pressedColor,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 高亮层的圆角，通常填元素自己的圆角
  final BorderRadius? borderRadius;

  final bool enabled;

  /// 自定义按下色，默认当前主题的 `pressOverlay`
  final Color? pressedColor;

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable> {
  bool _pressed = false;

  bool get _interactive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _setPressed(bool value) {
    if (!_interactive || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = AnimatedContainer(
      // 时长与曲线都来自 AppMotion：系统开了「移除动画」时这里退化成 0ms，
      // 而不是继续播一段 110ms 的变色。
      duration: AppMotion.of(context, AppMotion.press),
      curve: AppMotion.standard,
      foregroundDecoration: _pressed
          ? BoxDecoration(
              color: widget.pressedColor ?? p.pressOverlay,
              borderRadius: widget.borderRadius,
            )
          : null,
      child: widget.child,
    );

    if (!_interactive) return content;

    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        onLongPress: widget.onLongPress,
        child: content,
      ),
    );
  }
}
