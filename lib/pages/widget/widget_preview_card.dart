import 'package:flutter/foundation.dart';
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

/// 桌面小组件实时预览卡片：按原生 4×2 主组件与 4×1 紧凑组件真实结构同框展示。
class WidgetPreviewCard extends StatelessWidget {
  const WidgetPreviewCard({
    super.key,
    required this.appearance,
    this.liveAlpha,
  });

  final WidgetAppearance appearance;

  /// 拖动不透明度滑杆时的实时值：只重绘两张卡的背景 `DecoratedBox`，
  /// 卡片内部的 `IntrinsicHeight`、文字与排版通过 `child` 复用，不做整卡重建与重排。
  final ValueListenable<double?>? liveAlpha;

  @override
  Widget build(BuildContext context) {
    final isDark = _resolveDark(context, appearance.theme);
    final wp = isDark ? AppPalette.dark : AppPalette.light;
    final base = wp.card;
    final isTodo = appearance.viewMode == WidgetViewMode.todo;

    BoxDecoration cardDecoration(double alpha) => BoxDecoration(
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
    );

    Widget wrapGlassSurface({required Widget child}) {
      final listenable = liveAlpha;
      if (listenable == null) {
        return DecoratedBox(
          decoration: cardDecoration(appearance.effectiveAlpha / 100),
          child: child,
        );
      }
      return ValueListenableBuilder<double?>(
        valueListenable: listenable,
        child: child,
        builder: (context, dragging, stableChild) {
          final effective =
              (dragging ?? appearance.effectiveAlpha.toDouble()).clamp(
                WidgetAppearance.minAlpha.toDouble(),
                WidgetAppearance.maxAlpha.toDouble(),
              ) /
              100;
          return DecoratedBox(
            decoration: cardDecoration(effective),
            child: stableChild,
          );
        },
      );
    }

    return MediaQuery.withClampedTextScaling(
      minScaleFactor: 0.95,
      maxScaleFactor: 1.15,
      child: RepaintBoundary(
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadius.xxl),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: _WidgetPreview.wallpaper,
            ),
          ),
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              // 4×2 主小组件（对应 widget_today_schedule.xml：左栏日期天气 + 右栏列表）
              wrapGlassSurface(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.snug),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Expanded(
                          flex: 36,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              _switchPill(wp, '消费码'),
                              const Spacer(),
                              _weekPill(wp),
                              const SizedBox(height: AppSpace.xs),
                              Row(
                                children: <Widget>[
                                  Flexible(
                                    child: Text(
                                      '11月14日',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: AppType.body,
                                        fontWeight: FontWeight.w700,
                                        color: wp.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: AppSpace.xs),
                                  Text(
                                    '周五',
                                    style: TextStyle(
                                      fontSize: AppType.caption2,
                                      color: wp.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: AppSpace.xs),
                              Text(
                                '18°  晴',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.caption1,
                                  fontWeight: FontWeight.w600,
                                  color: wp.textSecondary,
                                ),
                              ),
                              if (!isTodo) ...<Widget>[
                                const SizedBox(height: AppSpace.xxs),
                                Text(
                                  '今日 3 节',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: AppType.caption2,
                                    color: wp.textMuted,
                                  ),
                                ),
                              ],
                              const Spacer(),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          flex: 64,
                          child: Container(
                            decoration: BoxDecoration(
                              color: wp.surfaceSubtle.withValues(
                                alpha: appearance.style == WidgetStyle.clear
                                    ? 0.25
                                    : 0.72,
                              ),
                              borderRadius: BorderRadius.circular(AppRadius.lg),
                              border: Border.all(
                                color: wp.border.withValues(alpha: 0.6),
                                width: 0.6,
                              ),
                            ),
                            padding: const EdgeInsets.all(AppSpace.sm),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        '今日全天无雨',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: AppType.caption2,
                                          color: wp.textSecondary,
                                        ),
                                      ),
                                    ),
                                    _switchPill(wp, isTodo ? '查课表' : '查待办'),
                                  ],
                                ),
                                const SizedBox(height: AppSpace.tight),
                                _scheduleItem(
                                  wp,
                                  title: isTodo ? '高数第四章习题' : '高等数学 (下)',
                                  time: isTodo ? '剩 5 小时' : '08:00-09:25',
                                  sub: isTodo
                                      ? '高等数学 · 一网畅学 · 作业'
                                      : '卓越楼 405 · 张老师',
                                  accent: isTodo ? wp.info : wp.usstRedText,
                                ),
                                const SizedBox(height: AppSpace.xs),
                                _scheduleItem(
                                  wp,
                                  title: isTodo ? '大学物理实验报告' : '大学物理 B',
                                  time: isTodo ? '剩 2 天' : '10:00-11:35',
                                  sub: isTodo
                                      ? '大学物理 · 学习通 · 作业'
                                      : '一教 204 · 李老师',
                                  accent: isTodo ? wp.usstRedText : wp.info,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              // 4×1 紧凑小组件（对应 widget_today_schedule_compact.xml）
              wrapGlassSurface(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.snug,
                    vertical: AppSpace.sm,
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            _weekPill(wp),
                            const SizedBox(height: AppSpace.xxs),
                            Text(
                              '周五',
                              style: TextStyle(
                                fontSize: AppType.subhead,
                                fontWeight: FontWeight.w700,
                                color: wp.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        Container(
                          width: 1,
                          margin: const EdgeInsets.symmetric(
                            horizontal: AppSpace.snug,
                            vertical: AppSpace.xxs,
                          ),
                          color: wp.divider,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Text(
                                '08:00 高等数学 (下)',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.subhead,
                                  fontWeight: FontWeight.w700,
                                  color: wp.textPrimary,
                                ),
                              ),
                              const SizedBox(height: AppSpace.xxs),
                              Text(
                                '卓越楼 405 · 张老师',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.caption1,
                                  color: wp.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              '12°~19°',
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                fontWeight: FontWeight.w600,
                                color: wp.textPrimary,
                              ),
                            ),
                            Text(
                              '全天无雨',
                              style: TextStyle(
                                fontSize: AppType.caption2,
                                color: wp.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _weekPill(AppPalette wp) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.tight,
      vertical: 1,
    ),
    decoration: BoxDecoration(
      color: wp.redTintBg,
      borderRadius: BorderRadius.circular(AppRadius.xs),
    ),
    child: Text(
      '第 9 周',
      style: TextStyle(
        fontSize: AppType.caption2,
        fontWeight: FontWeight.w700,
        color: wp.usstRedText,
      ),
    ),
  );

  Widget _switchPill(AppPalette wp, String label) => Container(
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
      label,
      style: TextStyle(
        fontSize: AppType.caption2,
        fontWeight: FontWeight.w600,
        color: wp.textSecondary,
      ),
    ),
  );

  Widget _scheduleItem(
    AppPalette wp, {
    required String title,
    required String time,
    required String sub,
    required Color accent,
  }) => Row(
    children: <Widget>[
      Container(
        width: 3,
        height: 22,
        decoration: BoxDecoration(
          color: accent,
          borderRadius: BorderRadius.circular(AppRadius.hairline),
        ),
      ),
      const SizedBox(width: AppSpace.tight),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      fontWeight: FontWeight.w600,
                      color: wp.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
                Text(
                  time,
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: wp.textMuted,
                  ),
                ),
              ],
            ),
            Text(
              sub,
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
    ],
  );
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
