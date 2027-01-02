import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_routes.dart';
import 'app_spinner.dart';

/// iOS 观感的下拉刷新。
///
/// 为什么不用 Material 的 [RefreshIndicator]：它是 Android 那套「白底圆盘从
/// 上方滑下来」。全站现在用的是 iOS 的 rubber-band 物理（`BouncingScrollPhysics`），
/// 圆盘跟手性差、还带投影，和回弹放在一起很出戏。iOS 的 UIRefreshControl 是：
///
///   1. 一根细圆环，随下拉进度画弧（拉多少画多少）；
///   2. 越过阈值后颜色变实，松手才开始转；
///   3. 旋转停在顶部，完成后淡出。
///
/// 这里就用一只 [ValueNotifier] 记录下拉距离 + 一个旋转控制器复刻这三步，
/// 不动布局、不改物理，[child] 仍可以是任意可滚动组件。
class AppRefreshView extends StatefulWidget {
  const AppRefreshView({
    super.key,
    required this.onRefresh,
    required this.child,
    this.trigger = 72,
    this.color,
  });

  /// 下拉超过 [trigger] 后松手触发
  final double trigger;

  final Future<void> Function() onRefresh;

  /// 任意可滚动组件（`ListView` / `CustomScrollView` / `SingleChildScrollView`）
  final Widget child;

  final Color? color;

  /// 当前子树是否位于桌面端 [AppRefreshView] 内部（右下角存在「刷新 (F5)」按钮）。
  static bool hasDesktopRefreshButton(BuildContext context) =>
      AppMotion.isDesktop &&
      context.dependOnInheritedWidgetOfExactType<_DesktopRefreshScope>() !=
          null;

  @override
  State<AppRefreshView> createState() => _AppRefreshViewState();
}

class _DesktopRefreshScope extends InheritedWidget {
  const _DesktopRefreshScope({required super.child});

  @override
  bool updateShouldNotify(covariant _DesktopRefreshScope oldWidget) => false;
}

class _AppRefreshViewState extends State<AppRefreshView> {
  final ValueNotifier<double> _pull = ValueNotifier<double>(0);

  bool _refreshing = false;
  bool _fadingOut = false;
  bool _dragging = false;
  bool _armed = false;
  bool _keyHandlerAttached = false;

  static const double _indicatorSize = 22;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
  }

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    _pull.dispose();
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted || _refreshing || event is! KeyDownEvent) return false;
    if (isTextInputFocused()) {
      return false;
    }
    final hw = HardwareKeyboard.instance;
    final isF5 =
        event.logicalKey == LogicalKeyboardKey.f5 &&
        !hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed;
    final isCtrlR =
        event.logicalKey == LogicalKeyboardKey.keyR &&
        hw.isControlPressed &&
        !hw.isShiftPressed &&
        !hw.isAltPressed &&
        !hw.isMetaPressed;
    if (!isF5 && !isCtrlR) return false;
    if (!isPageRouteTopmost(context) || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    triggerRefresh();
    return true;
  }

  bool _onScroll(ScrollNotification notification) {
    // 只跟最外层纵向滚动，别被列表里的横向滚动带跑
    if (notification.depth != 0) return false;

    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (_refreshing) return false;

    if (notification is ScrollStartNotification) {
      _dragging = notification.dragDetails != null;
      if (!_dragging) {
        _armed = false;
      }
      return false;
    }

    if (notification is OverscrollNotification) {
      // clamping 物理（Android 默认）：仅在手指拖拽期间累计越界量，
      // 惯性撞边（dragDetails == null）绝不触发刷新。
      if (notification.dragDetails != null) {
        _dragging = true;
        _pull.value = (_pull.value - notification.overscroll).clamp(
          0.0,
          widget.trigger + 40,
        );
        _armed = _pull.value >= widget.trigger;
      }
      return false;
    }

    if (notification is ScrollUpdateNotification) {
      if (notification.dragDetails != null) {
        // bouncing 物理（iOS / 全站默认）：仅手指拖拽期间记录负越界，
        // 避免长列表快速向下甩动回顶时惯性冲进负区间误触发刷新。
        _dragging = true;
        final overscroll = metrics.minScrollExtent - metrics.pixels;
        _pull.value = overscroll > 0
            ? overscroll.clamp(0.0, widget.trigger + 40)
            : 0;
        _armed = _pull.value >= widget.trigger;
      } else if (_dragging) {
        // 松手后进入非拖拽滚动（dragDetails == null）的第一帧立刻判定，
        // 不等回弹动画结束，保持跟手灵敏度。
        _dragging = false;
        final shouldTrigger = _armed && _pull.value >= widget.trigger;
        _armed = false;
        if (shouldTrigger) {
          _handleRelease();
        } else if (_pull.value > 0) {
          _pull.value = 0;
        }
      }
      return false;
    }

    if (notification is ScrollEndNotification) {
      final shouldTrigger =
          _dragging && _armed && _pull.value >= widget.trigger;
      _dragging = false;
      _armed = false;
      if (shouldTrigger) {
        _handleRelease();
      } else if (_pull.value > 0) {
        _pull.value = 0;
      }
    }
    return false;
  }

  Future<void> _handleRelease() async {
    if (_refreshing) return;
    if (_pull.value < widget.trigger) {
      _pull.value = 0;
      return;
    }
    await triggerRefresh();
  }

  /// 触发一次刷新并展示顶部加载指示器（供下拉松手与桌面端刷新按钮/快捷键共用）。
  Future<void> triggerRefresh() async {
    if (_refreshing) return;

    _dragging = false;
    _armed = false;
    setState(() => _refreshing = true);
    _pull.value = widget.trigger;

    try {
      await widget.onRefresh();
    } on Object {
      // 刷新失败由页面自己提示，这里只负责收起动画
    }
    if (!mounted) return;

    // 淡出时长必须和下面 AnimatedOpacity 的那个值同源，否则要么菊花先消失、
    // 要么收完还在屏上多停一下。
    final fadeOut = AppMotion.of(context, AppMotion.quick);
    setState(() => _fadingOut = true);
    await Future<void>.delayed(fadeOut);
    if (!mounted) return;

    setState(() {
      _refreshing = false;
      _fadingOut = false;
    });
    _pull.value = 0;
  }

  @override
  Widget build(BuildContext context) {
    final child = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: widget.child,
    );
    return Stack(
      children: <Widget>[
        if (AppMotion.isDesktop) _DesktopRefreshScope(child: child) else child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: RepaintBoundary(
            child: IgnorePointer(
              child: ValueListenableBuilder<double>(
                valueListenable: _pull,
                builder: (context, pull, _) {
                  final visible = pull > 0 || _refreshing;
                  // 下拉时圆环跟着手指往下走；刷新时停在顶部附近
                  final top = _refreshing
                      ? AppSpace.md
                      : (pull * 0.6).clamp(0.0, widget.trigger * 0.9);
                  return AnimatedOpacity(
                    opacity: visible ? (_fadingOut ? 0 : 1) : 0,
                    duration: AppMotion.of(context, AppMotion.quick),
                    curve: AppMotion.standard,
                    child: Transform.translate(
                      offset: Offset(0, top),
                      child: Center(
                        // 下拉时是"拉多少画多少"的细弧；松手进入刷新后换成
                        // iOS 的菊花（UIActivityIndicatorView），两者不是同一个
                        // 形态——一直转同一个黑环看着像卡住了。
                        child: AnimatedSwitcher(
                          duration: AppMotion.of(context, AppMotion.quick),
                          switchInCurve: AppMotion.standard,
                          switchOutCurve: AppMotion.exit,
                          child: _refreshing
                              ? const AppSpinner(key: ValueKey<String>('busy'))
                              : _Ring(
                                  key: const ValueKey<String>('pull'),
                                  size: _indicatorSize,
                                  progress: (pull / widget.trigger).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                  armed: pull >= widget.trigger,
                                  color: widget.color,
                                ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
        if (AppMotion.isDesktop)
          Positioned(
            right: AppSpace.lg,
            bottom: AppSpace.lg,
            child: _DesktopRefreshButton(
              refreshing: _refreshing,
              onPressed: triggerRefresh,
            ),
          ),
      ],
    );
  }
}

class _DesktopRefreshButton extends StatelessWidget {
  const _DesktopRefreshButton({
    required this.refreshing,
    required this.onPressed,
  });

  final bool refreshing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.card,
        shape: BoxShape.circle,
        border: Border.all(color: p.divider, width: 0.8),
        boxShadow: AppShadow.overlay,
      ),
      child: SizedBox.square(
        dimension: 44,
        child: AppPressable(
          tooltip: '刷新 (F5)',
          borderRadius: BorderRadius.circular(AppRadius.pill),
          onTap: refreshing ? null : onPressed,
          child: Center(
            child: refreshing
                ? const AppSpinner.inline()
                : Icon(
                    PhosphorIconsRegular.arrowClockwise,
                    size: 20,
                    color: p.textSecondary,
                  ),
          ),
        ),
      ),
    );
  }
}

/// 下拉阶段的细圆环。
///
/// 未达阈值：只画一段弧（拉多少画多少），偏灰；
/// 达到阈值：整圈，颜色变深，提示"可以松手了"。
class _Ring extends StatelessWidget {
  const _Ring({
    super.key,
    required this.size,
    required this.progress,
    required this.armed,
    this.color,
  });

  final double size;
  final double progress;
  final bool armed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final paintColor = color ?? (armed ? p.textPrimary : p.iconMuted);
    return CustomPaint(
      size: Size.square(size),
      painter: _RingPainter(progress: armed ? 1 : progress, color: paintColor),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 1.6;
    final rect =
        Offset(stroke, stroke) &
        Size(size.width - stroke * 2, size.height - stroke * 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;

    // 底圈永远画得很淡，让人知道"这里有个可拉的圈"
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color.withValues(alpha: 0.16),
    );

    if (progress <= 0) return;
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * progress, false, paint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.color != color;
}
