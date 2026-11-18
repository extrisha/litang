import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/widget_appearance.dart';

bool _resolveDark(BuildContext context, WidgetTheme theme) => switch (theme) {
  WidgetTheme.dark => true,
  WidgetTheme.light => false,
  WidgetTheme.system => Theme.of(context).brightness == Brightness.dark,
};

/// 小组件风格色块：用和桌面一致的思路（半透明 + 渐变）画一个 40×40 的近似。
class WidgetStyleSwatch extends StatelessWidget {
  const WidgetStyleSwatch({super.key, required this.appearance});

  final WidgetAppearance appearance;

  @override
  Widget build(BuildContext context) {
    final alpha = appearance.effectiveAlpha / 100;
    final wp = _resolveDark(context, appearance.theme)
        ? AppPalette.dark
        : AppPalette.light;
    final base = wp.card;
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.md),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _WidgetPreview.swatchGradient,
        ),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: wp.borderStrong),
          color: switch (appearance.style) {
            WidgetStyle.solid => base,
            WidgetStyle.clear => base.withValues(alpha: 0.14),
            WidgetStyle.glass => base.withValues(alpha: alpha),
          },
        ),
      ),
    );
  }
}

/// 桌面小组件实时预览卡片。
class WidgetPreviewCard extends StatelessWidget {
  const WidgetPreviewCard({super.key, required this.appearance});

  final WidgetAppearance appearance;

  @override
  Widget build(BuildContext context) {
    final isDark = _resolveDark(context, appearance.theme);
    final wp = isDark ? AppPalette.dark : AppPalette.light;
    final base = wp.card;
    final alpha = appearance.effectiveAlpha / 100;
    final isTodo = appearance.viewMode == WidgetViewMode.todo;
    // 预览是个"假的小组件"：原生那边是固定尺寸，这里跟着字号放大才不会把
    // 两行日程挤出去（2x 下内容要 203，132 的框直接溢出 117）。
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Container(
      height: 132 * scale,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _WidgetPreview.wallpaper,
        ),
      ),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: appearance.style == WidgetStyle.solid && !isDark
                ? wp.border
                : wp.borderStrong,
            width: 1,
          ),
          gradient: switch (appearance.style) {
            WidgetStyle.solid => null,
            WidgetStyle.clear => null,
            WidgetStyle.glass => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                base.withValues(alpha: alpha),
                base.withValues(alpha: alpha * 0.82),
              ],
            ),
          },
          color: switch (appearance.style) {
            WidgetStyle.solid => base,
            WidgetStyle.clear => base.withValues(alpha: 0.12),
            WidgetStyle.glass => null,
          },
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.snug,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.tight,
                    vertical: AppSpace.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: wp.redTintBg,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Text(
                    '第 9 周',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      fontWeight: FontWeight.w600,
                      color: wp.usstRedText,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Expanded(
                  child: Text(
                    '11月14日 周五',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w600,
                      color: wp.textPrimary,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.sm,
                    vertical: AppSpace.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: wp.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    border: Border.all(color: wp.border, width: 0.8),
                  ),
                  child: Text(
                    isTodo ? '查课表' : '查待办',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      fontWeight: FontWeight.w600,
                      color: wp.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            Text(
              isTodo ? '高数第四章习题   剩 5 小时' : '高等数学 (下)   08:00-09:25',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color: wp.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpace.xxs),
            Text(
              isTodo ? '高等数学 (下) · 作业' : '卓越楼 405 · 张老师',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption2,
                color: wp.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 桌面小组件预览用的壁纸与色块渐变（文本与卡片底色统一走 [AppPalette]）。
abstract final class _WidgetPreview {
  static const List<Color> swatchGradient = <Color>[
    Color(0xFF7FA8D9),
    Color(0xFF3C5A99),
  ];

  static const List<Color> wallpaper = <Color>[
    Color(0xFFF6D365),
    Color(0xFFFDA085),
    Color(0xFF6A85B6),
  ];
}
