import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_tokens.dart';
import 'app_motion.dart';

/// 零嵌套滚动的受控纵向折叠列表：默认展示前 [collapsedCount] 条，
/// 超出部分由外部传入的 [expanded] 控制平滑展开/收起，手势直接交由外层页面滚动。
class AppExpandableList extends StatefulWidget {
  const AppExpandableList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.expanded,
    this.collapsedCount = 3,
    this.spacing = AppSpace.sm,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool expanded;
  final int collapsedCount;
  final double spacing;

  @override
  State<AppExpandableList> createState() => _AppExpandableListState();
}

class _AppExpandableListState extends State<AppExpandableList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _expand = AnimationController(
    vsync: this,
    value: _shouldExpand(widget) ? 1.0 : 0.0,
    duration: AppMotion.arrowFlip,
    reverseDuration: AppMotion.arrowFlip,
  );

  late final CurvedAnimation _expandCurve = CurvedAnimation(
    parent: _expand,
    curve: AppMotion.arrowFlipCurve,
    reverseCurve: AppMotion.arrowFlipCurve,
  );

  static bool _shouldExpand(AppExpandableList w) =>
      w.expanded && w.itemCount > w.collapsedCount;

  void _syncDuration() {
    final style = AppMotion.disclosure(context);
    final duration = style.duration ?? AppMotion.arrowFlip;
    final reverseDuration = style.reverseDuration ?? duration;
    if (_expand.duration != duration ||
        _expand.reverseDuration != reverseDuration) {
      _expand.duration = duration;
      _expand.reverseDuration = reverseDuration;
    }
  }

  @override
  void didUpdateWidget(covariant AppExpandableList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncDuration();
    final nextOpen = _shouldExpand(widget);
    if (nextOpen != _shouldExpand(oldWidget)) {
      if (AppMotion.reduce(context)) {
        _expand.value = nextOpen ? 1.0 : 0.0;
      } else if (nextOpen) {
        _expand.forward();
      } else {
        _expand.reverse();
      }
    }
  }

  @override
  void dispose() {
    _expandCurve.dispose();
    _expand.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _syncDuration();
    final total = widget.itemCount;
    final collapsible = total > widget.collapsedCount;
    final previewCount = math.min(total, widget.collapsedCount);
    final open = _shouldExpand(widget);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        for (var i = 0; i < previewCount; i++) ...<Widget>[
          if (i > 0) SizedBox(height: widget.spacing),
          widget.itemBuilder(context, i),
        ],
        if (collapsible)
          AnimatedBuilder(
            animation: _expandCurve,
            builder: (context, _) {
              if (_expand.isDismissed && !open) {
                return const SizedBox.shrink();
              }
              return ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: _expandCurve.value.clamp(0.0, 1.0),
                  child: IgnorePointer(
                    ignoring: !open,
                    child: Padding(
                      padding: EdgeInsets.only(top: widget.spacing),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (
                            var i = previewCount;
                            i < total;
                            i++
                          ) ...<Widget>[
                            if (i > previewCount)
                              SizedBox(height: widget.spacing),
                            widget.itemBuilder(context, i),
                          ],
                        ],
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
