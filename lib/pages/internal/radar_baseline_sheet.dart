import 'package:flutter/material.dart';

import '../../widgets/app_overlays.dart';
import '../../widgets/app_surfaces.dart';
import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/geo/campus_buildings.dart';
import '../../data/lms/radar_target.dart';

/// 「选定基准点」的结果。
class RadarBaselineChoice {
  const RadarBaselineChoice({required this.mode, this.buildingId});

  final RadarLocationMode mode;
  final String? buildingId;
}

/// 选定基准点弹层（移植参考项目 `RadarRollcallBottomSheetDialog` 的定位部分）。
///
/// 四种模式：自动 / 教师基准点 / 教学楼 / 本机定位；选教学楼时给出全部 22 个
/// 上理基准点。只在内部模式里能打开。
Future<RadarBaselineChoice?> showRadarBaselineSheet(
  BuildContext context, {
  required RadarLocationMode mode,
  String? buildingId,
}) {
  return showAppSheet<RadarBaselineChoice>(
    context: context,
    isScrollControlled: true,
    builder: (_) =>
        _RadarBaselineSheet(initialMode: mode, initialBuildingId: buildingId),
  );
}

class _RadarBaselineSheet extends StatefulWidget {
  const _RadarBaselineSheet({
    required this.initialMode,
    this.initialBuildingId,
  });

  final RadarLocationMode initialMode;
  final String? initialBuildingId;

  @override
  State<_RadarBaselineSheet> createState() => _RadarBaselineSheetState();
}

class _RadarBaselineSheetState extends State<_RadarBaselineSheet> {
  late RadarLocationMode _mode = widget.initialMode;
  late String? _buildingId = widget.initialBuildingId;

  static const Map<RadarLocationMode, (String, String)> _descriptions =
      <RadarLocationMode, (String, String)>{
        RadarLocationMode.auto: ('自动', '教师基准点 → 教室匹配教学楼 → 定位吸附最近教学楼 → 本机定位'),
        RadarLocationMode.teacher: ('教师基准点', '平台随点名下发的教师端坐标，误差最小'),
        RadarLocationMode.building: ('教学楼', '用固定的教学楼基准点，适合室内 GPS 飘的教室'),
        RadarLocationMode.device: ('本机定位', '只用手机室内 GPS（正常情况下就是这个）'),
      };

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '选定基准点',
                    style: TextStyle(
                      fontSize: AppType.headline,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close, size: 20),
                ),
              ],
            ),
            Text(
              '只影响雷达签到上报的坐标，不改变签到类型判断。',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  for (final mode in RadarLocationMode.values) _modeRow(mode),
                  if (_mode == RadarLocationMode.building) ...<Widget>[
                    const AppInsetDivider(indent: 0, height: 24),
                    Text(
                      '教学楼基准点',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                    for (final building in kUsstBuildings)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          building.name,
                          style: const TextStyle(fontSize: AppType.body),
                        ),
                        subtitle: Text(
                          building.campus,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                        trailing: _buildingId == building.id
                            ? Icon(
                                Icons.check_circle,
                                color: p.usstRedText,
                                size: 20,
                              )
                            : null,
                        onTap: () => setState(() => _buildingId = building.id),
                      ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.usstRed,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => Navigator.of(context).pop(
                  RadarBaselineChoice(mode: _mode, buildingId: _buildingId),
                ),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _modeRow(RadarLocationMode mode) {
    final p = context.palette;
    final (title, subtitle) = _descriptions[mode]!;
    final selected = _mode == mode;
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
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
      onTap: () => setState(() => _mode = mode),
    );
  }
}
