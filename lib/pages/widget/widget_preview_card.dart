import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/widget_appearance.dart';

/// 小组件风格色块：用和桌面一致的思路（半透明 + 渐变）画一个 40×40 的近似。
class WidgetStyleSwatch extends StatelessWidget {
  const WidgetStyleSwatch({super.key, required this.appearance});

  final WidgetAppearance appearance;

  @override
  Widget build(BuildContext context) {
    final alpha = appearance.effectiveAlpha / 100;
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
          border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
          color: switch (appearance.style) {
            WidgetStyle.solid => Colors.white,
            WidgetStyle.clear => Colors.white.withValues(alpha: 0.12),
            WidgetStyle.glass => Colors.white.withValues(alpha: alpha),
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
    final p = context.palette;
    final alpha = appearance.effectiveAlpha / 100;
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
      padding: const EdgeInsets.all(12),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppRadius.xl),
          border: Border.all(
            color: Colors.white.withValues(alpha: 0.5),
            width: 1,
          ),
          gradient: switch (appearance.style) {
            WidgetStyle.solid => null,
            WidgetStyle.clear => null,
            WidgetStyle.glass => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Colors.white.withValues(alpha: alpha),
                Colors.white.withValues(alpha: alpha * 0.82),
              ],
            ),
          },
          color: switch (appearance.style) {
            WidgetStyle.solid => Colors.white,
            WidgetStyle.clear => Colors.white.withValues(alpha: 0.10),
            WidgetStyle.glass => null,
          },
        ),
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.usstRed.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: Text(
                    '第 9 周',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      fontWeight: FontWeight.w600,
                      color: p.usstRedText,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '11月14日 周五',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w600,
                      color: _WidgetPreview.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
            const Spacer(),
            const Text(
              '高等数学 (下)   08:00-09:25',
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color: _WidgetPreview.textPrimary,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              '卓越楼 405 · 张老师',
              style: TextStyle(
                fontSize: AppType.caption2,
                color: _WidgetPreview.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 桌面小组件预览用的色板（对齐原生侧 `app_widget` 布局，不跟随 App 主题）。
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

  static const Color textPrimary = Color(0xFF1A202C);
  static const Color textSecondary = Color(0xFF4A5568);
}
