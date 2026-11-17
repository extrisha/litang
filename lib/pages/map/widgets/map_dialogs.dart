import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../data/map_trace.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_overlays.dart';

/// 未完成路线草稿的恢复选择。
enum TraceDraftAction { resume, save, discard }

/// 长按地图标定偏移时的确认弹窗。
Future<bool> showCalibrationConfirmDialog(
  BuildContext context, {
  required double snapMeters,
  required double offsetMeters,
}) async {
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (_) => AppAlertDialog<bool>(
      title: '校准定位偏移',
      message:
          '把这里设为你现在的真实位置？\n\n'
          '${snapMeters >= 0.5 ? '已吸附到最近的建筑角点（偏离你点的位置约 ${snapMeters.round()} 米）。\n\n' : ''}'
          '系统定位与这个点相差约 ${offsetMeters.round()} 米，'
          '校准后所有定位点都会按这个偏差修正。',
      actions: const <AppAlertAction<bool>>[
        AppAlertAction<bool>(label: '取消', result: false),
        AppAlertAction<bool>(label: '校准', result: true),
      ],
    ),
  );
  return confirmed == true;
}

/// 已有未保存轨迹草稿时的恢复弹窗。
Future<TraceDraftAction?> showTraceDraftDialog(
  BuildContext context, {
  required int pointCount,
}) {
  return showAppDialog<TraceDraftAction>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: Text('恢复未完成记录（$pointCount 个点）'),
      children: <Widget>[
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, TraceDraftAction.resume),
          child: const Text('继续记录'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, TraceDraftAction.save),
          child: const Text('保存这一段'),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.pop(ctx, TraceDraftAction.discard),
          child: const Text('丢弃草稿'),
        ),
      ],
    ),
  );
}

/// 开始记录新路线前选择步行或骑行模式。
Future<TraceMode?> showTraceModeDialog(BuildContext context) {
  return showAppDialog<TraceMode>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('这次怎么走？', style: TextStyle(fontSize: AppType.callout)),
      children: <Widget>[
        SimpleDialogOption(
          onPressed: () => Navigator.of(dialogContext).pop(TraceMode.walk),
          child: const Row(
            children: <Widget>[
              Icon(Icons.directions_walk, size: 18),
              SizedBox(width: AppSpace.sm + 2),
              Text('步行', style: TextStyle(fontSize: AppType.body)),
            ],
          ),
        ),
        SimpleDialogOption(
          onPressed: () => Navigator.of(dialogContext).pop(TraceMode.bike),
          child: const Row(
            children: <Widget>[
              Icon(Icons.directions_bike, size: 18),
              SizedBox(width: AppSpace.sm + 2),
              Text('骑行', style: TextStyle(fontSize: AppType.body)),
            ],
          ),
        ),
      ],
    ),
  );
}

/// 轨迹端点吸附：列出最近的若干栋楼供用户确认起点或终点。
Future<CampusLabel?> showBuildingPickerDialog(
  BuildContext context, {
  required String title,
  required List<({CampusLabel label, int meters})> candidates,
}) {
  if (candidates.isEmpty) return Future<CampusLabel?>.value();

  return showAppDialog<CampusLabel>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: Text(title, style: const TextStyle(fontSize: AppType.callout)),
      children: <Widget>[
        for (final candidate in candidates)
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(candidate.label),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    candidate.label.name,
                    style: const TextStyle(fontSize: AppType.subhead),
                  ),
                ),
                Text(
                  '${candidate.meters} m',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: context.palette.textSecondary,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}
