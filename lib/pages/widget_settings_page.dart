import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/date_format.dart';
import '../data/widget_appearance.dart';
import '../services/widget_settings_store.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_surfaces.dart';
import 'widget/widget_preview_card.dart';

/// 桌面小组件外观设置：三种风格 + 不透明度 + 默认视图 + 提前提示 + 天气。
class WidgetSettingsPage extends StatefulWidget {
  const WidgetSettingsPage({super.key});

  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage> {
  WidgetAppearance _appearance = WidgetAppearance.defaults;
  bool _loading = true;
  int? _weatherSyncedAt;
  String? _weatherError;
  String? _weatherSource;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final snapshot = await WidgetSettingsStore.load();
    if (!mounted) return;
    setState(() {
      _appearance = snapshot.appearance;
      _weatherSyncedAt = snapshot.weatherSyncedAt;
      _weatherError = snapshot.weatherError;
      _weatherSource = snapshot.weatherSource;
      _loading = false;
    });
  }

  Future<void> _refreshWeatherNow() async {
    setState(() => _refreshing = true);
    try {
      final status = await WidgetSettingsStore.refreshWeatherStatus();
      if (!mounted) return;
      setState(() {
        _weatherSyncedAt = status.syncedAt;
        _weatherError = status.error;
        _weatherSource = status.source;
      });
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<void> _apply(WidgetAppearance next) async {
    final previous = _appearance;
    setState(() => _appearance = next);
    await WidgetSettingsStore.save(next, previous: previous);
  }

  /// 拖动中只更新预览，不写盘（每次 write 都会触发原生重绘，拖动会黏住）。
  void _previewAlpha(double value) {
    final alpha = value.round();
    if (alpha == _appearance.effectiveAlpha) return;
    setState(() => _appearance = _appearance.copyWith(alpha: alpha));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('桌面小组件')),
      body: _loading
          ? const Center(child: AppSpinner())
          : AppScrollList.children(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: <Widget>[
                WidgetPreviewCard(appearance: _appearance),
                const SizedBox(height: AppSpace.lg),
                _section(
                  title: '风格',
                  children: <Widget>[
                    for (final style in WidgetStyle.values) _styleTile(style),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                _section(
                  title: '主题',
                  note: '仅作用于桌面小组件，不影响 App 自身深浅色。',
                  children: <Widget>[
                    for (final theme in WidgetTheme.values) _themeTile(theme),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                _section(
                  title: '不透明度',
                  note: _appearance.style == WidgetStyle.glass
                      ? '越低越透，壁纸越花越难读；纯透明与实心风格不受这个值影响。'
                      : '仅磨砂玻璃风格可调不透明度。',
                  children: <Widget>[_alphaSlider(p)],
                ),
                const SizedBox(height: AppSpace.md),
                _section(
                  title: '默认显示',
                  note: '小组件右上角的按钮仍可临时切换，切完会记住；这里决定的是打开时的默认值。',
                  children: <Widget>[
                    for (final mode in WidgetViewMode.values) _modeTile(mode),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                _section(
                  title: '到点提示',
                  note:
                      '上课/下课/跨天的那一刻小组件会自动刷新一次，状态不会停在上一节。'
                      '「距上课」提前量只影响文案，不影响刷新。',
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Wrap(
                        spacing: 8,
                        children: <Widget>[
                          for (final minutes
                              in WidgetAppearance.upcomingOptions)
                            AppChoiceChip(
                              label: minutes == 0 ? '不提示' : '$minutes 分钟',
                              selected:
                                  _appearance.effectiveUpcoming == minutes,
                              dense: true,
                              onTap: () => _apply(
                                _appearance.copyWith(upcomingMinutes: minutes),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.md),
                _section(
                  title: '天气',
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                      child: Text(
                        _weatherStatusText(),
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          height: AppType.lineNormal,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: _refreshing ? null : _refreshWeatherNow,
                          icon: _refreshing
                              ? const AppSpinner.inline()
                              : const Icon(Icons.refresh, size: 18),
                          label: Text(_refreshing ? '正在抓取…' : '立即抓取天气'),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _section({
    required String title,
    required List<Widget> children,
    String? note,
  }) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.tight),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppSectionTitle(
            title,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          ),
          ...children,
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Text(
                note,
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _alphaSlider(AppPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Slider(
              value: _appearance.effectiveAlpha.toDouble(),
              min: WidgetAppearance.minAlpha.toDouble(),
              max: WidgetAppearance.maxAlpha.toDouble(),
              divisions: WidgetAppearance.maxAlpha - WidgetAppearance.minAlpha,
              label: '${_appearance.effectiveAlpha}%',
              semanticFormatterCallback: (value) => '${value.round()}%',
              onChanged: _appearance.style == WidgetStyle.glass
                  ? _previewAlpha
                  : null,
              onChangeEnd: _appearance.style == WidgetStyle.glass
                  ? (value) =>
                        _apply(_appearance.copyWith(alpha: value.round()))
                  : null,
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(
              '${_appearance.effectiveAlpha}%',
              textAlign: TextAlign.right,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _weatherStatusText() {
    final syncedAt = _weatherSyncedAt;
    final buffer = StringBuffer();
    if (syncedAt == null || syncedAt == 0) {
      buffer.write('还没有成功抓取过天气。');
    } else {
      final at = DateTime.fromMillisecondsSinceEpoch(syncedAt);
      buffer.write('上次成功：${DateFmt.mdHm(at)}');
    }
    final source = _weatherSource;
    if (source != null &&
        source.isNotEmpty &&
        syncedAt != null &&
        syncedAt > 0) {
      buffer.write(' · 来源：$source');
    }
    final error = _weatherError;
    if (error != null && error.isNotEmpty) {
      buffer.write('\n最近一次失败：$error');
    }
    return buffer.toString();
  }

  Widget _radioTile({
    required Widget leading,
    required String title,
    required String subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    return ListTile(
      dense: true,
      leading: leading,
      title: Text(
        title,
        style: TextStyle(
          fontSize: AppType.body,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? p.usstRedText : p.textPrimary,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
      ),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        size: 20,
        color: selected ? p.usstRedText : p.textMuted,
      ),
      onTap: onTap,
    );
  }

  Widget _modeTile(WidgetViewMode mode) {
    final p = context.palette;
    final selected = _appearance.viewMode == mode;
    return _radioTile(
      leading: Icon(
        mode == WidgetViewMode.todo
            ? Icons.checklist_rounded
            : Icons.calendar_today_rounded,
        size: 20,
        color: selected ? p.usstRedText : p.textSecondary,
      ),
      title: mode == WidgetViewMode.todo ? '待办作业' : '今日课表',
      subtitle: mode == WidgetViewMode.todo
          ? '打开就看到未交作业与截止时间'
          : '打开就看到今天的课与「进行中」状态',
      selected: selected,
      onTap: () => _apply(_appearance.copyWith(viewMode: mode)),
    );
  }

  Widget _themeTile(WidgetTheme theme) {
    final p = context.palette;
    final selected = _appearance.theme == theme;
    final (label, hint, icon) = switch (theme) {
      WidgetTheme.system => (
        '跟随系统',
        '系统切深色时小组件一起变',
        Icons.brightness_auto_outlined,
      ),
      WidgetTheme.light => ('浅色', '始终浅色玻璃，白底深字', Icons.light_mode_outlined),
      WidgetTheme.dark => ('深色', '始终深色玻璃，深底浅字', Icons.dark_mode_outlined),
    };
    return _radioTile(
      leading: Icon(
        icon,
        size: 20,
        color: selected ? p.usstRedText : p.textSecondary,
      ),
      title: label,
      subtitle: hint,
      selected: selected,
      onTap: () => _apply(_appearance.copyWith(theme: theme)),
    );
  }

  Widget _styleTile(WidgetStyle style) {
    final selected = _appearance.style == style;
    final sample = WidgetAppearance(
      style: style,
      alpha: _appearance.alpha,
      theme: _appearance.theme,
    );
    return _radioTile(
      leading: WidgetStyleSwatch(appearance: sample),
      title: sample.label,
      subtitle: sample.description,
      selected: selected,
      onTap: () => _apply(_appearance.copyWith(style: style)),
    );
  }
}
