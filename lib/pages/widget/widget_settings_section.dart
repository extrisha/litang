import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/widget_appearance.dart';
import '../../services/widget_settings_store.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_slider.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/filter_panel.dart';
import 'widget_preview_card.dart';

/// 嵌入设置页「小组件」分组的桌面小组件配置区：
/// 预览卡片 + 风格 / 主题（胶囊下拉）+ 不透明度（仅磨砂玻璃）+ 默认显示（分段）+ 到点提示（滑杆）。
class WidgetSettingsSection extends StatefulWidget {
  const WidgetSettingsSection({super.key});

  @override
  State<WidgetSettingsSection> createState() => _WidgetSettingsSectionState();
}

class _WidgetSettingsSectionState extends State<WidgetSettingsSection> {
  WidgetAppearance _appearance = WidgetAppearance.defaults;

  final GlobalKey _stylePillKey = GlobalKey();
  final GlobalKey _themePillKey = GlobalKey();
  bool _pickingStyle = false;
  bool _pickingTheme = false;

  /// 拖动中的实时值（局部刷新预览与滑杆，不触发整页 rebuild 也不写盘）。
  final ValueNotifier<double?> _draggingAlpha = ValueNotifier<double?>(null);
  final ValueNotifier<double?> _draggingUpcoming = ValueNotifier<double?>(null);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _draggingAlpha.dispose();
    _draggingUpcoming.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final snapshot = await WidgetSettingsStore.load();
    if (!mounted) return;
    setState(() {
      _appearance = snapshot.appearance;
    });
  }

  Future<void> _apply(WidgetAppearance next) async {
    final previous = _appearance;
    setState(() => _appearance = next);
    await WidgetSettingsStore.save(next, previous: previous);
  }

  static String _styleLabel(WidgetStyle style) => switch (style) {
    WidgetStyle.glass => '磨砂玻璃',
    WidgetStyle.clear => '纯透明',
    WidgetStyle.solid => '实心卡片',
  };

  static String _themeLabel(WidgetTheme theme) => switch (theme) {
    WidgetTheme.system => '跟随系统',
    WidgetTheme.light => '浅色',
    WidgetTheme.dark => '深色',
  };

  static String _viewModeLabel(WidgetViewMode mode) => switch (mode) {
    WidgetViewMode.schedule => '课表',
    WidgetViewMode.todo => '作业',
  };

  Future<void> _pickStyle() async {
    if (_pickingStyle) return;
    final current = _appearance.style;
    setState(() => _pickingStyle = true);
    final pickedName = await showFilterPanel(
      context: context,
      anchorKey: _stylePillKey,
      dense: true,
      minWidth: 136,
      items: <FilterOption>[
        for (final style in WidgetStyle.values)
          FilterOption(
            value: style.name,
            label: _styleLabel(style),
            selected: style == current,
          ),
      ],
    );
    if (mounted) setState(() => _pickingStyle = false);
    if (pickedName == null) return;
    final picked = WidgetStyle.values.firstWhere(
      (s) => s.name == pickedName,
      orElse: () => current,
    );
    if (picked == current) return;
    await _apply(_appearance.copyWith(style: picked));
  }

  Future<void> _pickTheme() async {
    if (_pickingTheme) return;
    final current = _appearance.theme;
    setState(() => _pickingTheme = true);
    final pickedName = await showFilterPanel(
      context: context,
      anchorKey: _themePillKey,
      dense: true,
      minWidth: 136,
      items: <FilterOption>[
        for (final theme in WidgetTheme.values)
          FilterOption(
            value: theme.name,
            label: _themeLabel(theme),
            selected: theme == current,
          ),
      ],
    );
    if (mounted) setState(() => _pickingTheme = false);
    if (pickedName == null) return;
    final picked = WidgetTheme.values.firstWhere(
      (t) => t.name == pickedName,
      orElse: () => current,
    );
    if (picked == current) return;
    await _apply(_appearance.copyWith(theme: picked));
  }

  @override
  Widget build(BuildContext context) {
    final isGlass = _appearance.style == WidgetStyle.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ValueListenableBuilder<double?>(
          valueListenable: _draggingAlpha,
          builder: (context, dragging, _) {
            final preview = dragging == null
                ? _appearance
                : _appearance.copyWith(alpha: dragging.round());
            return WidgetPreviewCard(appearance: preview);
          },
        ),
        const SizedBox(height: AppSpace.md),
        AppListGroup(
          children: <Widget>[
            _dropdownTile(
              icon: Icons.layers_outlined,
              title: '风格',
              pillKey: _stylePillKey,
              label: _styleLabel(_appearance.style),
              open: _pickingStyle,
              onTap: _pickStyle,
            ),
            _dropdownTile(
              icon: Icons.contrast_outlined,
              title: '主题',
              pillKey: _themePillKey,
              label: _themeLabel(_appearance.theme),
              open: _pickingTheme,
              onTap: _pickTheme,
            ),
            if (isGlass) _alphaRow(),
            _viewModeRow(),
            _upcomingRow(),
          ],
        ),
      ],
    );
  }

  Widget _dropdownTile({
    required IconData icon,
    required String title,
    required GlobalKey pillKey,
    required String label,
    required bool open,
    required VoidCallback onTap,
  }) {
    return AppTile(
      icon: icon,
      title: title,
      onTap: onTap,
      trailing: KeyedSubtree(
        key: pillKey,
        child: AppChoiceChip(
          label: label,
          selected: false,
          pill: true,
          dense: true,
          open: open,
          trailingIcon: Icons.keyboard_arrow_down_rounded,
          onTap: onTap,
        ),
      ),
    );
  }

  Widget _alphaRow() {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
      ),
      child: ValueListenableBuilder<double?>(
        valueListenable: _draggingAlpha,
        builder: (context, dragging, _) {
          final current = dragging ?? _appearance.effectiveAlpha.toDouble();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '不透明度',
                style: TextStyle(
                  fontSize: AppType.subhead,
                  color: p.textPrimary,
                ),
              ),
              AppSliderRow(
                value: current,
                min: WidgetAppearance.minAlpha.toDouble(),
                max: WidgetAppearance.maxAlpha.toDouble(),
                divisions:
                    WidgetAppearance.maxAlpha - WidgetAppearance.minAlpha,
                valueText: '${current.round()}%',
                semanticFormatterCallback: (v) => '${v.round()}%',
                onChanged: (v) => _draggingAlpha.value = v,
                onChangeEnd: (v) async {
                  _draggingAlpha.value = null;
                  await _apply(_appearance.copyWith(alpha: v.round()));
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _viewModeRow() {
    final p = context.palette;
    return AppTile(
      icon: Icons.view_carousel_outlined,
      title: '默认显示',
      trailing: Container(
        padding: const EdgeInsets.all(AppSpace.xxs),
        decoration: BoxDecoration(
          color: p.fill.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            for (final mode in WidgetViewMode.values)
              AppChoiceChip(
                label: _viewModeLabel(mode),
                selected: _appearance.viewMode == mode,
                tone: AppChoiceTone.segment,
                dense: true,
                radius: AppRadius.sm,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: AppSpace.xs,
                ),
                onTap: () {
                  if (_appearance.viewMode != mode) {
                    _apply(_appearance.copyWith(viewMode: mode));
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _upcomingRow() {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
      ),
      child: ValueListenableBuilder<double?>(
        valueListenable: _draggingUpcoming,
        builder: (context, dragging, _) {
          final current = (dragging ?? _appearance.effectiveUpcoming.toDouble())
              .clamp(0.0, 60.0);
          final mins = current.round();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '到点提示',
                style: TextStyle(
                  fontSize: AppType.subhead,
                  color: p.textPrimary,
                ),
              ),
              AppSliderRow(
                value: current,
                min: 0,
                max: 60,
                valueText: mins == 0 ? '关闭' : '$mins分',
                semanticFormatterCallback: (v) =>
                    v.round() == 0 ? '关闭' : '提前 ${v.round()} 分钟',
                onChanged: (v) => _draggingUpcoming.value = v,
                onChangeEnd: (v) async {
                  _draggingUpcoming.value = null;
                  await _apply(
                    _appearance.copyWith(upcomingMinutes: v.round()),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}
