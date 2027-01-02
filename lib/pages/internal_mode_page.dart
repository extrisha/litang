import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/internal/internal_settings.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_tile.dart';
import 'internal/widgets/section_card.dart';
import 'map_diagnostics_page.dart';

/// 内部测试：地图实地采样与定位诊断。
///
/// 入口在「我的 → 设置 → 连按版本号 5 次」，普通用户看不到。
class InternalModePage extends StatefulWidget {
  const InternalModePage({super.key});

  @override
  State<InternalModePage> createState() => _InternalModePageState();
}

class _InternalModePageState extends State<InternalModePage> {
  InternalMode get _mode => InternalMode.instance;

  Future<void> _save(InternalSettings next) => _mode.save(next);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('内部测试')),
      body: ValueListenableBuilder<InternalSettings>(
        valueListenable: _mode.settings,
        builder: (context, settings, _) {
          return AppScrollList.children(
            maxContentWidth: AppContentWidth.standard,
            padding: const EdgeInsets.only(
              left: AppSpace.lg,
              top: AppSpace.sm,
              right: AppSpace.lg,
              bottom: AppSpace.xxxl,
            ),
            children: <Widget>[
              _mapSurveyCard(settings),
              const SizedBox(height: AppSpace.md),
              _dangerZone(),
            ],
          );
        },
      ),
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
          icon: PhosphorIconsRegular.compass,
          iconColor: p.mapAccent,
          title: '定位诊断与采样导出',
          subtitle: '双路 GPS 对比、标定点、采集点与路线导出',
          trailing: const Icon(PhosphorIconsRegular.caretRight, size: 20),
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
          destructive: true,
          title: '关闭内部测试',
          subtitle: '关闭地图采样工具并隐藏本入口。',
          onTap: () async {
            await _mode.setEnabled(false);
            if (!mounted) return;
            Navigator.of(context).pop();
          },
        ),
      ],
    );
  }
}
