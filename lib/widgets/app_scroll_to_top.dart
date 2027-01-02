import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_refresh.dart';

/// 悬浮于滚动容器右下角的「返回顶部」圆钮。
///
/// 纵向滚动超过 [threshold] 后以淡入与轻缩放出现，回到顶部附近自动淡出并卸载，
/// 平时不占位也不遮挡内容。滚得极深时先无感跃迁至接近顶部的缓冲高度，
/// 再以统一物理曲线平滑收尾，避免超长列表连续闪过数百屏。
class AppScrollToTop extends StatefulWidget {
  const AppScrollToTop({
    super.key,
    required this.controller,
    required this.child,
    this.enabled = true,
    this.threshold = 480,
    this.bottomPadding = AppSpace.lg,
  });

  final ScrollController controller;
  final Widget child;
  final bool enabled;
  final double threshold;
  final double bottomPadding;

  @override
  State<AppScrollToTop> createState() => _AppScrollToTopState();
}

class _AppScrollToTopState extends State<AppScrollToTop>
    with SingleTickerProviderStateMixin {
  static const double _deepThreshold = 1500;
  static const double _jumpBuffer = 1200;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: AppMotion.quick,
  );
  late final CurvedAnimation _curved = CurvedAnimation(
    parent: _anim,
    curve: AppMotion.standard,
    reverseCurve: AppMotion.exit,
  );
  late final Animation<double> _scale = Tween<double>(
    begin: 0.85,
    end: 1.0,
  ).animate(_curved);

  bool _visible = false;
  bool _reduceMotion = false;
  Duration _quickDuration = AppMotion.quick;
  bool _postFramePending = false;

  @override
  void initState() {
    super.initState();
    _visible = _computeVisible();
    if (_visible) _anim.value = 1;
    if (widget.enabled) {
      widget.controller.addListener(_syncVisibility);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = AppMotion.reduce(context);
    _quickDuration = AppMotion.of(context, AppMotion.quick);
    if (_reduceMotion && _anim.isAnimating) {
      _anim.value = _visible ? 1 : 0;
    }
  }

  @override
  void didUpdateWidget(covariant AppScrollToTop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller ||
        oldWidget.enabled != widget.enabled) {
      if (oldWidget.enabled) {
        oldWidget.controller.removeListener(_syncVisibility);
      }
      if (widget.enabled) {
        widget.controller.addListener(_syncVisibility);
      }
      _applyVisibility(_computeVisible(), notify: false);
    } else if (oldWidget.threshold != widget.threshold) {
      _applyVisibility(_computeVisible(), notify: false);
    }
  }

  @override
  void dispose() {
    if (widget.enabled) {
      widget.controller.removeListener(_syncVisibility);
    }
    _curved.dispose();
    _anim.dispose();
    super.dispose();
  }

  ScrollPosition? _verticalPosition() {
    final c = widget.controller;
    if (!c.hasClients) return null;
    for (final pos in c.positions) {
      if (pos.axis == Axis.vertical && pos.hasPixels) {
        return pos;
      }
    }
    return null;
  }

  bool _computeVisible() {
    if (!widget.enabled) return false;
    final pos = _verticalPosition();
    return pos != null && pos.pixels > widget.threshold;
  }

  void _syncVisibility() {
    if (!mounted) return;
    // ScrollMetricsNotification / ScrollController 通知可能在布局阶段同步触发，
    // 此时直接调用 setState 会触发框架断言，延后到帧尾即可安全更新。
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_postFramePending) return;
      _postFramePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _postFramePending = false;
        _syncVisibility();
      });
      return;
    }
    _applyVisibility(_computeVisible(), notify: true);
  }

  void _applyVisibility(bool next, {required bool notify}) {
    if (next == _visible) return;
    if (notify) {
      setState(() => _visible = next);
    } else {
      _visible = next;
    }
    if (_reduceMotion) {
      _anim.value = next ? 1 : 0;
      return;
    }
    _anim.duration = _quickDuration;
    if (next) {
      unawaited(_anim.forward());
    } else {
      unawaited(_anim.reverse());
    }
  }

  void _scrollToTop() {
    final pos = _verticalPosition();
    if (pos == null || pos.pixels <= 0) return;
    unawaited(HapticFeedback.selectionClick());
    if (AppMotion.reduce(context)) {
      pos.jumpTo(0);
      return;
    }
    if (pos.pixels > _deepThreshold && pos.hasContentDimensions) {
      final buffer = _jumpBuffer.clamp(0.0, pos.maxScrollExtent);
      if (buffer > 0 && buffer < pos.pixels) {
        pos.jumpTo(buffer);
      }
    }
    unawaited(
      pos.animateTo(0, duration: AppMotion.base, curve: AppMotion.standard),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (widget.enabled &&
                notification.depth == 0 &&
                notification.metrics.axis == Axis.vertical) {
              _syncVisibility();
            }
            return false;
          },
          child: widget.child,
        ),
        AnimatedBuilder(
          animation: _anim,
          builder: (context, _) {
            if (_anim.isDismissed && !_visible) {
              return const SizedBox.shrink();
            }
            final extraBottom = AppRefreshView.hasDesktopRefreshButton(context)
                ? 44.0 + AppSpace.sm
                : 0.0;
            return Positioned(
              right: AppSpace.lg,
              bottom: widget.bottomPadding + extraBottom,
              child: SafeArea(
                top: false,
                left: false,
                child: ExcludeSemantics(
                  excluding: !_visible,
                  child: IgnorePointer(
                    ignoring: !_visible,
                    child: FadeTransition(
                      opacity: _curved,
                      child: ScaleTransition(
                        scale: _scale,
                        child: _ScrollToTopButton(onTap: _scrollToTop),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _ScrollToTopButton extends StatelessWidget {
  const _ScrollToTopButton({required this.onTap});

  final VoidCallback onTap;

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
          borderRadius: BorderRadius.circular(AppRadius.pill),
          tooltip: '返回顶部',
          onTap: onTap,
          builder: (context, pressed) => PressScaleContent(
            pressed: pressed,
            child: Center(
              child: Icon(
                PhosphorIconsRegular.arrowLineUp,
                size: 20,
                color: p.usstRedText,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
