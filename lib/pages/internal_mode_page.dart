import 'package:flutter/material.dart';

import '../widgets/app_motion.dart';
import '../widgets/app_tile.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/date_format.dart';
import '../data/internal/internal_settings.dart';
import '../data/internal/rollcall_watch_store.dart';
import '../data/lms/radar_target.dart';
import '../services/rollcall_monitor.dart';
import 'map_diagnostics_page.dart';
import 'internal/radar_baseline_sheet.dart';
import 'internal/qr_diagnostic_page.dart';
import 'internal/widgets/monitor_log_card.dart';
import 'internal/widgets/section_card.dart';
import '../widgets/app_scroll_list.dart';

/// 内部模式：签到监控 + 自动雷达签到 + 选定基准点。
///
/// 入口在「我的 → 设置 → 长按检查更新」，普通用户看不到。
class InternalModePage extends StatefulWidget {
  const InternalModePage({super.key});

  @override
  State<InternalModePage> createState() => _InternalModePageState();
}

class _InternalModePageState extends State<InternalModePage> {
  @override
  void initState() {
    super.initState();
    // 进页面时按当前配置对齐一次监控状态
    WidgetsBinding.instance.addPostFrameCallback((_) {
      RollcallMonitor.instance.syncWithSettings();
    });
  }

  InternalMode get _mode => InternalMode.instance;

  Future<void> _save(InternalSettings next) => _mode.save(next);

  String _modeLabel(InternalSettings settings) {
    switch (settings.radarMode) {
      case RadarLocationMode.auto:
        return '自动（教师点 → 教学楼 → 定位）';
      case RadarLocationMode.teacher:
        return '教师基准点';
      case RadarLocationMode.building:
        final building = settings.building;
        return building == null
            ? '教学楼（未选，按教室名匹配）'
            : '${building.name}（${building.campus}）';
      case RadarLocationMode.device:
        return '本机定位（室内 GPS）';
    }
  }

  String _timeText(DateTime? time) {
    if (time == null) return '还没检查过';
    return DateFmt.hms(time);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      // 栏底色/去 tint 由 appBarTheme 统一给
      appBar: AppBar(title: const Text('内部模式')),
      body: ValueListenableBuilder<InternalSettings>(
        valueListenable: _mode.settings,
        builder: (context, settings, _) {
          return AppScrollList.children(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: <Widget>[
              _statusCard(settings),
              const SizedBox(height: AppSpace.md),
              _monitorCard(settings),
              const SizedBox(height: AppSpace.md),
              _autoSignCard(settings),
              const SizedBox(height: AppSpace.md),
              _qrCard(settings),
              const SizedBox(height: AppSpace.md),
              _baselineCard(settings),
              const SizedBox(height: AppSpace.md),
              _mapSurveyCard(settings),
              const SizedBox(height: AppSpace.md),
              MonitorLogCard(lines: RollcallMonitor.instance.log),
              const SizedBox(height: AppSpace.md),
              _dangerZone(),
            ],
          );
        },
      ),
    );
  }

  Widget _statusCard(InternalSettings settings) {
    final p = context.palette;
    return ValueListenableBuilder<RollcallMonitorState>(
      valueListenable: RollcallMonitor.instance.state,
      builder: (context, state, _) {
        final running = state.running && settings.monitor;
        final color = state.lastError != null
            ? p.danger
            : running
            ? p.successText
            : p.textSecondary;
        return SectionCard(
          title: '状态',
          children: <Widget>[
            // 状态文案随监控状态变（未在监控 / 监控中 / 正在检查…），
            // 用 MotionSwitcher 交叉淡化而不是"啪"地换字——这页是内部调试页，
            // 但也别和全站动效两套语言
            MotionSwitcher(
              child: ListTile(
                key: ValueKey<String>(
                  '${state.checking}|$running|${state.lastError}',
                ),
                dense: true,
                leading: Icon(
                  running ? Icons.sensors : Icons.sensors_off,
                  color: color,
                  size: 20,
                ),
                title: Text(
                  state.checking
                      ? '正在检查…'
                      : running
                      ? '监控中${settings.dryRun ? '（演练）' : ''}'
                      : '未在监控',
                  style: TextStyle(fontSize: AppType.body, color: color),
                ),
                subtitle: Text(
                  '上次检查：${_timeText(state.lastCheckAt)}'
                  '${state.lastMessage == null ? '' : ' · ${state.lastMessage}'}'
                  '${state.lastError == null ? '' : '\n${state.lastError}'}',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
                trailing: TextButton(
                  onPressed: settings.monitor && !state.checking
                      ? () => RollcallMonitor.instance.checkNow()
                      : null,
                  child: const Text(
                    '立即检查',
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _monitorCard(InternalSettings settings) {
    final p = context.palette;
    return SectionCard(
      title: '签到监控',
      children: <Widget>[
        SwitchListTile(
          dense: true,
          value: settings.monitor,
          title: const Text('开启监控', style: TextStyle(fontSize: AppType.body)),
          subtitle: Text(
            '只在 App 前台时轮询；锁屏或切后台会停。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
          onChanged: (value) => _save(settings.copyWith(monitor: value)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Wrap(
            spacing: 8,
            children: <Widget>[
              for (final seconds in InternalSettings.allowedIntervals)
                // 和全站一致：选中态是「浅红底 + 红字」（AppChoiceChip.brand），
                // 不是 M3 ChoiceChip 的「实心红 + 白字」。
                AppChoiceChip(
                  label: '$seconds 秒',
                  selected: settings.intervalSeconds == seconds,
                  dense: true,
                  onTap: () =>
                      _save(settings.copyWith(intervalSeconds: seconds)),
                ),
            ],
          ),
        ),
        SwitchListTile(
          dense: true,
          value: settings.notify,
          title: const Text('本地通知', style: TextStyle(fontSize: AppType.body)),
          subtitle: Text(
            '发现新签到时弹通知（需要通知权限）。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
          onChanged: (value) => _save(settings.copyWith(notify: value)),
        ),
      ],
    );
  }

  Widget _autoSignCard(InternalSettings settings) {
    final p = context.palette;
    return SectionCard(
      title: '自动签到',
      children: <Widget>[
        SwitchListTile(
          dense: true,
          value: settings.autoSign,
          title: const Text('自动提交签到', style: TextStyle(fontSize: AppType.body)),
          subtitle: Text(
            '总开关，控制雷达与自主签到；数字口令需单独打开。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
          onChanged: (value) => _save(settings.copyWith(autoSign: value)),
        ),
        SwitchListTile(
          dense: true,
          value: settings.autoNumber,
          title: const Text('自动数字口令', style: TextStyle(fontSize: AppType.body)),
          subtitle: Text(
            '从花名册读码，读不到则退回通知。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
          onChanged: settings.autoSign
              ? (value) => _save(settings.copyWith(autoNumber: value))
              : null,
        ),
        SwitchListTile(
          dense: true,
          value: settings.dryRun,
          title: const Text(
            '演练模式（只通知不提交）',
            style: TextStyle(fontSize: AppType.body),
          ),
          onChanged: settings.autoSign
              ? (value) => _save(settings.copyWith(dryRun: value))
              : null,
        ),
        SwitchListTile(
          dense: true,
          value: settings.waitForMajority,
          title: const Text(
            '等签到人数过半再提交',
            style: TextStyle(fontSize: AppType.body),
          ),
          onChanged: settings.autoSign
              ? (value) => _save(settings.copyWith(waitForMajority: value))
              : null,
        ),
      ],
    );
  }

  Widget _qrCard(InternalSettings settings) {
    final p = context.palette;
    return SectionCard(
      title: '二维码诊断',
      children: <Widget>[
        AppTile(
          icon: Icons.qr_code_scanner,
          iconColor: p.usstRedText,
          title: '打开诊断',
          subtitle: '只解析载荷，不发送请求。',
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () =>
              Navigator.of(context)
                  .push(appRoute<void>((_) => const QrDiagnosticPage())),
        ),
      ],
    );
  }

  Widget _baselineCard(InternalSettings settings) {
    final p = context.palette;
    return SectionCard(
      title: '雷达基准点',
      children: <Widget>[
        AppTile(
          icon: Icons.my_location,
          iconColor: p.usstRedText,
          title: '选定基准点',
          subtitle: _modeLabel(settings),
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () async {
            final choice = await showRadarBaselineSheet(
              context,
              mode: settings.radarMode,
              buildingId: settings.buildingId,
            );
            if (choice == null) return;
            await _save(
              settings.copyWith(
                radarMode: choice.mode,
                buildingId: choice.mode == RadarLocationMode.building
                    ? choice.buildingId
                    : null,
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _mapSurveyCard(InternalSettings settings) {
    final p = context.palette;
    return SectionCard(
      title: '地图采样',
      children: <Widget>[
        SwitchListTile(
          value: settings.mapSurvey,
          onChanged: (value) => _save(settings.copyWith(mapSurvey: value)),
          title: const Text(
            '开启地图采样工具',
            style: TextStyle(fontSize: AppType.body),
          ),
          subtitle: Text(
            '在校园地图显示录制轨迹、采集点标注与路网叠加，并允许长按校准',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ),
        AppTile(
          icon: Icons.explore_outlined,
          iconColor: p.mapAccent,
          title: '定位诊断与采样导出',
          subtitle: '双路 GPS 对比、标定点、采集点与路线导出',
          trailing: const Icon(Icons.chevron_right, size: 20),
          onTap: () =>
              Navigator.of(context)
                  .push(appRoute<void>((_) => const MapDiagnosticsPage())),
        ),
      ],
    );
  }

  Widget _dangerZone() {
    return SectionCard(
      title: '维护',
      children: <Widget>[
        AppTile(
          title: '清空已处理记录',
          subtitle: '清空后，进行中的点名会被当成新的再处理一次。',
          onTap: () async {
            await RollcallWatchStore.instance.clear();
            RollcallMonitor.instance.resetSigner();
            if (!mounted) return;
            AppToast.show(context, '已清空处理记录');
          },
        ),
        AppTile(
          destructive: true,
          title: '关闭内部模式',
          subtitle: '同时停止监控、关掉自动签到，入口会隐藏。',
          onTap: () async {
            await _mode.setEnabled(false);
            await RollcallMonitor.instance.stop();
            if (!mounted) return;
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
