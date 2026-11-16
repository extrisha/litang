import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../data/cache_store.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_choice_chip.dart';
import '../data/widget_appearance.dart';
import '../services/widget_sync_service.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_scroll_list.dart';

/// 桌面小组件外观设置：三种风格 + 不透明度。
///
/// 只写 SharedPreferences 并触发一次 `updateWidget`，真正的绘制在 Android 侧
/// （`WidgetBackground.kt`），这里不碰任何布局像素。
class WidgetSettingsPage extends StatefulWidget {
  const WidgetSettingsPage({super.key});

  @override
  State<WidgetSettingsPage> createState() => _WidgetSettingsPageState();
}

class _WidgetSettingsPageState extends State<WidgetSettingsPage> {
  WidgetAppearance _appearance = WidgetAppearance.defaults;
  bool _loading = true;

  /// 上次天气抓取成功的时间戳（毫秒）与最近一次失败原因。
  int? _weatherSyncedAt;
  String? _weatherError;
  String? _weatherSource;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 本地缓存键：小组件设置自己再存一份。
  ///
  /// 只依赖 `HomeWidget.saveWidgetData` 时踩过坑——它写的是 home_widget 自己的
  /// SharedPreferences，一旦某次写入抛异常（被 `catch` 吞掉），下次进页面读到的
  /// 全是 null，于是外观「每次都被重置成默认」。现在本地优先，小组件那边尽力同步。
  static const String _cacheKey = 'widget_appearance_v1';

  String _encode(WidgetAppearance a) => <String>[
    a.style.name,
    '${a.effectiveAlpha}',
    a.viewMode.name,
    '${a.effectiveUpcoming}',
    a.theme.name,
  ].join('|');

  WidgetAppearance? _decode(Object? raw) {
    if (raw is! String || raw.isEmpty) return null;
    final parts = raw.split('|');
    if (parts.length < 5) return null;
    return WidgetAppearance.fromPrefs(
      parts[0],
      parts[1],
      rawViewMode: parts[2],
      rawUpcoming: parts[3],
      rawTheme: parts[4],
    );
  }

  Future<WidgetAppearance?> _loadLocal() async {
    try {
      final entry = await CacheStore.read(_cacheKey);
      return _decode(entry?.data);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveLocal(WidgetAppearance appearance) async {
    try {
      await CacheStore.write(_cacheKey, _encode(appearance));
    } catch (error) {
      debugPrint('[widget] 缓存外观失败: $error');
    }
  }

  Future<void> _load() async {
    // 本地缓存先兜底，再让小组件那边的数据覆盖它（两边都有时以小组件为准）
    var appearance = await _loadLocal() ?? WidgetAppearance.defaults;
    try {
      final rawStyle = await HomeWidget.getWidgetData<String>('widget_style');
      final rawAlpha = await HomeWidget.getWidgetData<int>('widget_alpha');
      // 默认值优先；老版本只有 `widget_view_mode`（默认值和当前值同一个 key），
      // 读不到新 key 时退回它，不至于把用户的选择丢掉
      final rawMode =
          await HomeWidget.getWidgetData<String>('widget_view_mode_default') ??
          await HomeWidget.getWidgetData<String>('widget_view_mode');
      final rawUpcoming = await HomeWidget.getWidgetData<int>(
        'widget_upcoming_minutes',
      );
      final rawTheme = await HomeWidget.getWidgetData<String>('widget_theme');
      _weatherSyncedAt = await HomeWidget.getWidgetData<int>(
        'weather_synced_at',
      );
      _weatherError = await HomeWidget.getWidgetData<String>(
        'weather_last_error',
      );
      _weatherSource = await HomeWidget.getWidgetData<String>('weather_source');

      final hasWidgetData =
          rawStyle != null ||
          rawAlpha != null ||
          rawMode != null ||
          rawUpcoming != null ||
          rawTheme != null;
      if (hasWidgetData) {
        appearance = WidgetAppearance.fromPrefs(
          rawStyle,
          rawAlpha,
          rawViewMode: rawMode,
          rawUpcoming: rawUpcoming,
          rawTheme: rawTheme,
        );
        await _saveLocal(appearance);
      }
    } catch (error) {
      // 读不到就用本地缓存（桌面端 / 测试环境没有插件实现）
      debugPrint('[widget] 读取小组件数据失败: $error');
    }
    if (!mounted) return;
    setState(() {
      _appearance = appearance;
      _loading = false;
    });
  }

  /// 触发一次原生抓取：把「上次成功时间」清零，Provider 的 onUpdate 就会去抓。
  Future<void> _refreshWeatherNow() async {
    setState(() => _refreshing = true);
    try {
      await HomeWidget.saveWidgetData<int>('weather_synced_at', 0);
      await HomeWidget.updateWidget(
        name: WidgetSyncService.androidWidgetProvider,
        androidName: WidgetSyncService.androidWidgetProvider,
      );
    } catch (_) {}
    await Future<void>.delayed(const Duration(seconds: 4));
    if (!mounted) return;
    final syncedAt = await HomeWidget.getWidgetData<int>('weather_synced_at');
    final error = await HomeWidget.getWidgetData<String>('weather_last_error');
    final source = await HomeWidget.getWidgetData<String>('weather_source');
    if (!mounted) return;
    setState(() {
      _weatherSyncedAt = syncedAt;
      _weatherError = error;
      _weatherSource = source;
      _refreshing = false;
    });
  }

  Future<void> _apply(WidgetAppearance next) async {
    final previous = _appearance;
    setState(() => _appearance = next);
    // 先落本地缓存：即使下面写小组件失败，设置也不会丢
    await _saveLocal(next);
    try {
      await HomeWidget.saveWidgetData<String>('widget_style', next.style.name);
      await HomeWidget.saveWidgetData<int>('widget_alpha', next.effectiveAlpha);
      final mode = next.viewMode == WidgetViewMode.todo ? 'todo' : 'schedule';
      // 「默认显示」和「当前显示」是两个 key：
      //   * 设置页只改默认值；
      //   * 桌面上的切换按钮改当前值（切完会记住）。
      // 以前共用一个 key —— 在桌面点一下切换，这里选的默认值就被悄悄改掉了；
      // 反过来，只调透明度也会把用户在桌面上切好的状态顶回去。
      await HomeWidget.saveWidgetData<String>('widget_view_mode_default', mode);
      if (next.viewMode != previous.viewMode) {
        await HomeWidget.saveWidgetData<String>('widget_view_mode', mode);
      }
      await HomeWidget.saveWidgetData<int>(
        'widget_upcoming_minutes',
        next.effectiveUpcoming,
      );
      await HomeWidget.saveWidgetData<String>('widget_theme', next.theme.name);
      await HomeWidget.updateWidget(
        name: WidgetSyncService.androidWidgetProvider,
        androidName: WidgetSyncService.androidWidgetProvider,
      );
    } catch (error) {
      // 写小组件失败不回滚 UI：本地缓存已经保住了，下次进页面会读回来
      debugPrint('[widget] 同步小组件失败: $error');
    }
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
      // 栏底色/去 tint 由 appBarTheme 统一给
      appBar: AppBar(title: const Text('桌面小组件')),
      body: _loading
          ? const Center(child: AppSpinner())
          : AppScrollList.children(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: <Widget>[
                _preview(),
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '风格',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
                      for (final style in WidgetStyle.values) _styleTile(style),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '主题',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
                      for (final theme in WidgetTheme.values) _themeTile(theme),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          '只影响桌面小组件。App 本身保持浅色。',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '不透明度',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                        child: Row(
                          children: <Widget>[
                            Expanded(
                              child: Slider(
                                value: _appearance.effectiveAlpha.toDouble(),
                                min: WidgetAppearance.minAlpha.toDouble(),
                                max: WidgetAppearance.maxAlpha.toDouble(),
                                divisions:
                                    WidgetAppearance.maxAlpha -
                                    WidgetAppearance.minAlpha,
                                label: '${_appearance.effectiveAlpha}%',
                                // 读屏念「85%」而不是光秃秃的「85」（40~100 是个
                                // 百分比，没单位会被念成一个莫名其妙的数）
                                semanticFormatterCallback: (value) =>
                                    '${value.round()}%',
                                // 拖动中只改预览，松手才落盘 + 刷新小组件
                                onChanged:
                                    _appearance.style == WidgetStyle.glass
                                    ? _previewAlpha
                                    : null,
                                onChangeEnd:
                                    _appearance.style == WidgetStyle.glass
                                    ? (value) => _apply(
                                        _appearance.copyWith(
                                          alpha: value.round(),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                            // 最小宽度而不是固定 44：2x 字号下「85%」有 ~60 宽，
                            // 钉死 44 会把它折成三行（8 / 5 / %），整行被撑到 114 高。
                            // 不换行、跟着字号长，右边那格才一直是"一行数字"。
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
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          _appearance.style == WidgetStyle.glass
                              ? '越低越透，壁纸越花越难读。实心风格不受这个值影响。'
                              : '当前风格不受不透明度影响。',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '默认显示',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
                      for (final mode in WidgetViewMode.values) _modeTile(mode),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          '小组件右上角的按钮仍可临时切换，切完会记住；这里决定的是打开时的默认值。',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '到点提示',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                        child: Wrap(
                          spacing: 8,
                          children: <Widget>[
                            for (final minutes
                                in WidgetAppearance.upcomingOptions)
                              // 手选的 chip 也走全站那一套（浅红底 + 红字），
                              // 不再吃 M3 ChoiceChip 的实心红皮肤。
                              AppChoiceChip(
                                label: minutes == 0 ? '不提示' : '$minutes 分钟',
                                selected:
                                    _appearance.effectiveUpcoming == minutes,
                                dense: true,
                                onTap: () => _apply(
                                  _appearance.copyWith(
                                    upcomingMinutes: minutes,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                        child: Text(
                          '上课/下课/跨天的那一刻小组件会自动刷新一次，状态不会停在上一节。'
                          '「距上课」提前量只影响文案，不影响刷新。',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppSectionTitle(
                        '天气',
                        padding: EdgeInsets.fromLTRB(16, 8, 16, 4),
                      ),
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
      String two(int v) => v.toString().padLeft(2, '0');
      buffer.write(
        '上次成功：${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}',
      );
    }
    final source = _weatherSource;
    if (source != null &&
        source.isNotEmpty &&
        syncedAt != null &&
        syncedAt > 0) {
      buffer.write(' · 来源：');
    }
    final error = _weatherError;
    if (error != null && error.isNotEmpty) {
      buffer.write('\n最近一次失败：$error');
    }
    return buffer.toString();
  }

  Widget _modeTile(WidgetViewMode mode) {
    final p = context.palette;
    final selected = _appearance.viewMode == mode;
    final label = mode == WidgetViewMode.todo ? '待办作业' : '今日课表';
    final hint = mode == WidgetViewMode.todo
        ? '打开就看到未交作业与截止时间'
        : '打开就看到今天的课与「进行中」状态';
    return ListTile(
      dense: true,
      leading: Icon(
        mode == WidgetViewMode.todo
            ? Icons.checklist_rounded
            : Icons.calendar_today_rounded,
        size: 20,
        color: selected ? p.usstRedText : p.textSecondary,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: AppType.body,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? p.usstRedText : p.textPrimary,
        ),
      ),
      subtitle: Text(
        hint,
        style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
      ),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        size: 20,
        color: selected ? p.usstRedText : p.textMuted,
      ),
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
    return ListTile(
      dense: true,
      leading: Icon(
        icon,
        size: 20,
        color: selected ? p.usstRedText : p.textSecondary,
      ),
      title: Text(
        label,
        style: TextStyle(
          fontSize: AppType.body,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? p.usstRedText : p.textPrimary,
        ),
      ),
      subtitle: Text(
        hint,
        style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
      ),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        size: 20,
        color: selected ? p.usstRedText : p.textMuted,
      ),
      onTap: () => _apply(_appearance.copyWith(theme: theme)),
    );
  }

  Widget _styleTile(WidgetStyle style) {
    final p = context.palette;
    final selected = _appearance.style == style;
    final sample = WidgetAppearance(style: style, alpha: _appearance.alpha);
    return ListTile(
      dense: true,
      leading: _swatch(sample),
      title: Text(
        sample.label,
        style: TextStyle(
          fontSize: AppType.body,
          fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
          color: selected ? p.usstRedText : p.textPrimary,
        ),
      ),
      subtitle: Text(
        sample.description,
        style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
      ),
      trailing: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_off,
        size: 20,
        color: selected ? p.usstRedText : p.textMuted,
      ),
      onTap: () => _apply(_appearance.copyWith(style: style)),
    );
  }

  /// 小色块：用和桌面一致的思路（半透明 + 渐变）画一个 40×40 的近似。
  Widget _swatch(WidgetAppearance appearance) {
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

  Widget _preview() {
    final p = context.palette;
    final alpha = _appearance.effectiveAlpha / 100;
    // 预览是个"假的小组件"：原生那边是固定尺寸，这里跟着字号放大才不会把
    // 两行日程挤出去（2x 下内容要 203，132 的框直接溢出 117）。
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return Container(
      height: 132 * scale,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xxl),
        // 假的「花壁纸」，用来看透明度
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
          gradient: switch (_appearance.style) {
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
          color: switch (_appearance.style) {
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
                // 大字号下这一行放不下「第 9 周 + 11月14日 周五」：给它可伸缩的
                // 宽度并省略，而不是让 Row 溢出（2x / 320dp 下原来溢出 120px）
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

/// 桌面小组件预览用的色板。
///
/// 这几档**不是 App 主题色**：小组件画在系统桌面上（白卡 + 固定深灰字），
/// 不跟随 App 的深浅色，所以不能从 `context.palette` 取。它们对应原生侧
/// `app_widget` 布局里的色值——改一处要记得两边同步，因此集中放在这里，
/// 而不是散在 `_swatch()` / `_preview()` 里当字面量（那里原先是 7 处硬编码）。
abstract final class _WidgetPreview {
  /// 色块预览的底色渐变：模拟壁纸透出来的颜色
  static const List<Color> swatchGradient = <Color>[
    Color(0xFF7FA8D9),
    Color(0xFF3C5A99),
  ];

  /// 假的「花壁纸」：让 glass / clear 的透明度看得见
  static const List<Color> wallpaper = <Color>[
    Color(0xFFF6D365),
    Color(0xFFFDA085),
    Color(0xFF6A85B6),
  ];

  /// 卡面主文字色（与原生小组件同一档）
  static const Color textPrimary = Color(0xFF1A202C);

  /// 卡面次要文字色
  static const Color textSecondary = Color(0xFF4A5568);
}
