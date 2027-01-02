import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../data/map_trace.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_tile.dart';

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

/// 已有未保存轨迹草稿时的恢复抽屉。
Future<TraceDraftAction?> showTraceDraftDialog(
  BuildContext context, {
  required int pointCount,
}) {
  return _showPickerSheet<TraceDraftAction>(
    context,
    title: '恢复未完成记录（$pointCount 个点）',
    buildRows: (ctx) => <Widget>[
      AppTile(
        title: '继续记录',
        icon: PhosphorIconsFill.play,
        onTap: () => Navigator.of(ctx).pop(TraceDraftAction.resume),
      ),
      const AppInsetDivider(),
      AppTile(
        title: '保存这一段',
        icon: PhosphorIconsRegular.checkCircle,
        onTap: () => Navigator.of(ctx).pop(TraceDraftAction.save),
      ),
      const AppInsetDivider(),
      AppTile(
        title: '丢弃草稿',
        icon: PhosphorIconsRegular.trash,
        destructive: true,
        onTap: () => Navigator.of(ctx).pop(TraceDraftAction.discard),
      ),
    ],
  );
}

/// 开始记录新路线前选择步行或骑行模式。
Future<TraceMode?> showTraceModeDialog(BuildContext context) {
  return _showPickerSheet<TraceMode>(
    context,
    title: '这次怎么走？',
    buildRows: (ctx) => <Widget>[
      AppTile(
        title: '步行',
        icon: PhosphorIconsRegular.personSimpleWalk,
        onTap: () => Navigator.of(ctx).pop(TraceMode.walk),
      ),
      const AppInsetDivider(),
      AppTile(
        title: '骑行',
        icon: PhosphorIconsRegular.bicycle,
        onTap: () => Navigator.of(ctx).pop(TraceMode.bike),
      ),
    ],
  );
}

/// 轨迹端点吸附：列出最近的若干栋楼供用户确认起点或终点。
Future<CampusLabel?> showBuildingPickerDialog(
  BuildContext context, {
  required String title,
  required List<({CampusLabel label, int meters})> candidates,
}) {
  if (candidates.isEmpty) return Future<CampusLabel?>.value();

  return _showPickerSheet<CampusLabel>(
    context,
    title: title,
    scrollable: true,
    buildRows: (ctx) => <Widget>[
      for (var i = 0; i < candidates.length; i++) ...<Widget>[
        if (i > 0) const AppInsetDivider(indent: AppSpace.lg),
        AppTile(
          title: candidates[i].label.name,
          trailing: Text(
            '${candidates[i].meters} m',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: ctx.palette.textSecondary,
            ),
          ),
          onTap: () => Navigator.of(ctx).pop(candidates[i].label),
        ),
      ],
    ],
  );
}

Future<T?> _showPickerSheet<T>(
  BuildContext context, {
  required String title,
  required List<Widget> Function(BuildContext sheetContext) buildRows,
  bool scrollable = false,
}) {
  return showAppSheet<T>(
    context: context,
    builder: (sheetContext) {
      final rows = buildRows(sheetContext);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.lg,
                top: AppSpace.xs,
                right: AppSpace.lg,
                bottom: AppSpace.sm,
              ),
              child: Text(
                title,
                style: TextStyle(
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w600,
                  color: sheetContext.palette.textPrimary,
                ),
              ),
            ),
            if (scrollable)
              Flexible(
                child: AppScrollList.children(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: AppSpace.sm),
                  children: rows,
                ),
              )
            else ...<Widget>[...rows, const SizedBox(height: AppSpace.sm)],
          ],
        ),
      );
    },
  );
}
