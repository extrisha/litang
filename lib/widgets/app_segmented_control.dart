import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';

/// iOS 风格的滑动分段控件：选中滑块在轨道内平滑左右滑动，而不是两块各自淡入淡出。
class AppSegmentedControl<T> extends StatelessWidget {
  const AppSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
    this.itemWidth,
  });

  final List<({T value, String label})> segments;
  final T selected;
  final ValueChanged<T> onChanged;

  /// 单格固定宽度；不传则按内容自然等宽。
  final double? itemWidth;

  @override
  Widget build(BuildContext context) {
    assert(segments.length >= 2, '分段控件至少需要 2 项');
    if (segments.isEmpty) return const SizedBox.shrink();
    final p = context.palette;
    final quick = AppMotion.of(context, AppMotion.quick);
    final baseStyle = DefaultTextStyle.of(context).style;
    var selectedIndex = segments.indexWhere((s) => s.value == selected);
    if (selectedIndex < 0) selectedIndex = 0;

    final alignmentX = segments.length <= 1
        ? 0.0
        : -1.0 + (2.0 * selectedIndex / (segments.length - 1));

    return Container(
      padding: const EdgeInsets.all(AppSpace.xxs),
      decoration: BoxDecoration(
        color: p.fill.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: IntrinsicWidth(
        child: IntrinsicHeight(
          child: Stack(
            children: <Widget>[
              Positioned.fill(
                child: AnimatedAlign(
                  alignment: Alignment(alignmentX, 0),
                  duration: quick,
                  curve: AppMotion.standard,
                  child: FractionallySizedBox(
                    widthFactor: 1 / segments.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: p.segmentSelected,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: p.shadow,
                            blurRadius: 4,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final seg in segments)
                    Expanded(
                      child: SizedBox(
                        width: itemWidth,
                        child: Semantics(
                          selected: seg.value == selected,
                          child: AppPressable(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            highlight: false,
                            onTap: () {
                              if (seg.value != selected) {
                                onChanged(seg.value);
                              }
                            },
                            builder: (context, pressed) => PressScaleContent(
                              pressed: pressed,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.md,
                                  vertical: AppSpace.tight,
                                ),
                                child: Center(
                                  child: AnimatedDefaultTextStyle(
                                    duration: quick,
                                    curve: AppMotion.standard,
                                    style: baseStyle.merge(
                                      TextStyle(
                                        fontSize: AppType.footnote,
                                        fontWeight: seg.value == selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: seg.value == selected
                                            ? p.textPrimary
                                            : p.textSecondary,
                                      ),
                                    ),
                                    child: Text(
                                      seg.label,
                                      maxLines: 1,
                                      softWrap: false,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
