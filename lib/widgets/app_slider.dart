import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';

/// 统一的滑杆行：可选左侧标题 + 连续滑杆 + 可选右侧等宽数值。
///
/// 视觉皮肤由 `ThemeData.sliderTheme`（3px 细轨道 + 9px 圆点）统一提供；
/// 默认不传 `divisions`，避免拖动时一格一格吸附发黏——需要整数结果时
/// 由调用方在展示文案或 `onChangeEnd` 里取整即可。
class AppSliderRow extends StatelessWidget {
  const AppSliderRow({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.divisions,
    this.label,
    this.labelWidth = 34,
    this.valueText,
    this.valueWidth = 44,
    this.activeColor,
    this.semanticFormatterCallback,
  });

  final double value;
  final double min;
  final double max;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final int? divisions;

  /// 左侧短标签（例如「色相」「饱和」）；不传则滑杆从左边起。
  final String? label;
  final double labelWidth;

  /// 右侧数值文本（例如 `65%`）；不传则不占右侧空间。
  final String? valueText;
  final double valueWidth;

  final Color? activeColor;
  final SemanticFormatterCallback? semanticFormatterCallback;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      children: <Widget>[
        if (label != null)
          SizedBox(
            width: labelWidth,
            child: Text(
              label!,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            activeColor: activeColor,
            semanticFormatterCallback: semanticFormatterCallback,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
        if (valueText != null)
          ConstrainedBox(
            constraints: BoxConstraints(minWidth: valueWidth),
            child: Text(
              valueText!,
              textAlign: TextAlign.right,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textSecondary,
                fontFeatures: AppType.numeric,
              ),
            ),
          ),
      ],
    );
  }
}
