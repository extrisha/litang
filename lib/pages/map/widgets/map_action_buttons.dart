import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_spinner.dart';

/// 地图右下角的两个动作键：记录/停止路线、定位到自己。
///
/// 从 `map_page._buildActionButtons` 抽出。记录键的四段状态（记录中 / 忙 /
/// 草稿恢复中 / 空闲）和定位键的三段状态（定位中 / 已有位置 / 未知）原本混在
/// 页面里，现在由参数表达，组件本身无状态。
class MapActionButtons extends StatelessWidget {
  const MapActionButtons({
    super.key,
    required this.showSurveyTools,
    required this.recording,
    required this.traceBusy,
    required this.draftLoading,
    required this.locating,
    required this.hasUserLocation,
    required this.onAddSurveyPoint,
    required this.onRecord,
    required this.onLocate,
    required this.onLocateLongPress,
  });

  /// 是否显示内部采样工具（标注采样点 + 录制路线）
  final bool showSurveyTools;

  /// 正在记录路线（键变红、图标变停止）
  final bool recording;

  /// 路线读写进行中（此时禁用记录键）
  final bool traceBusy;

  /// 草稿仍在恢复（禁用记录键）
  final bool draftLoading;

  /// 正在定位（定位键换成菊花）
  final bool locating;

  /// 已经拿到过用户位置（定位键变红）
  final bool hasUserLocation;

  final VoidCallback onAddSurveyPoint;
  final VoidCallback onRecord;
  final VoidCallback onLocate;
  final VoidCallback onLocateLongPress;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (showSurveyTools) ...<Widget>[
          FloatingActionButton.small(
            heroTag: 'map-survey-point',
            shape: const CircleBorder(),
            backgroundColor: p.card,
            foregroundColor: p.textPrimary,
            elevation: 3,
            tooltip: '标注采样点',
            onPressed: onAddSurveyPoint,
            child: const Icon(PhosphorIconsRegular.mapPinPlus, size: 20),
          ),
          const SizedBox(height: AppSpace.snug),
          FloatingActionButton.small(
            heroTag: 'map-record',
            shape: const CircleBorder(),
            backgroundColor: recording ? p.usstRed : p.card,
            foregroundColor: recording ? Colors.white : p.textPrimary,
            elevation: 3,
            tooltip: recording ? '停止并保存路线' : '记录或恢复路线',
            onPressed: traceBusy || draftLoading ? null : onRecord,
            child: Icon(
              recording ? PhosphorIconsFill.stop : PhosphorIconsFill.record,
              size: 20,
            ),
          ),
          const SizedBox(height: AppSpace.snug),
        ],
        Tooltip(
          message: '定位到当前位置',
          triggerMode: TooltipTriggerMode.manual,
          child: GestureDetector(
            // 长按定位键进入定位诊断（隐藏入口，不打扰日常使用）。
            // 必须由外层 manual Tooltip 提供提示/读屏文案：FAB 自带的 Tooltip
            // 默认 triggerMode 是 longPress，会在手势竞技场里先赢下长按、把这里吞掉。
            onLongPress: onLocateLongPress,
            child: FloatingActionButton.small(
              heroTag: 'map-locate',
              shape: const CircleBorder(),
              backgroundColor: p.card,
              foregroundColor: hasUserLocation ? p.usstRedText : p.textPrimary,
              elevation: 3,
              onPressed: onLocate,
              child: locating
                  ? AppSpinner.inline(color: p.usstRedText)
                  : const Icon(PhosphorIconsRegular.crosshair, size: 20),
            ),
          ),
        ),
      ],
    );
  }
}
