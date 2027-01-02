import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../data/map_survey_point.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import 'map_search_panel.dart';

/// 校园地图顶部栏：可选返回键、标题、路网预览开关（采样模式）、地标显隐开关与搜索框。
class MapTopBar extends StatelessWidget {
  const MapTopBar({
    super.key,
    required this.showLabels,
    required this.onToggleLabels,
    required this.searchController,
    required this.searchFocus,
    required this.onQueryChanged,
    required this.onClearQuery,
    this.showWalkGraphToggle = false,
    this.showWalkGraph = false,
    this.onToggleWalkGraph,
  });

  final bool showLabels;
  final VoidCallback onToggleLabels;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;
  final bool showWalkGraphToggle;
  final bool showWalkGraph;
  final VoidCallback? onToggleWalkGraph;

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Container(
      padding: const EdgeInsets.only(
        left: 14,
        top: AppSpace.sm,
        right: AppSpace.snug,
        bottom: AppSpace.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (canPop) ...<Widget>[
                _roundButton(
                  context,
                  icon: PhosphorIconsRegular.arrowLeft,
                  tooltip: '返回',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const SizedBox(width: AppSpace.sm),
              ],
              const Text(
                '校园地图',
                style: TextStyle(
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (showWalkGraphToggle && onToggleWalkGraph != null) ...<Widget>[
                _roundButton(
                  context,
                  icon: showWalkGraph
                      ? PhosphorIconsRegular.path
                      : PhosphorIconsRegular.path,
                  tooltip: showWalkGraph ? '隐藏路网预览' : '显示路网预览',
                  onTap: onToggleWalkGraph!,
                ),
                const SizedBox(width: AppSpace.sm),
              ],
              _roundButton(
                context,
                icon: showLabels
                    ? PhosphorIconsFill.tag
                    : PhosphorIconsRegular.tag,
                tooltip: showLabels ? '隐藏地点标签' : '显示地点标签',
                onTap: onToggleLabels,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          MapSearchBar(
            controller: searchController,
            focusNode: searchFocus,
            onChanged: onQueryChanged,
            onClear: onClearQuery,
          ),
        ],
      ),
    );
  }

  Widget _roundButton(
    BuildContext context, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    // 用 IconButton 补齐读屏文案，tapTargetSize: padded 保证 48pt 点击热区
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: 18),
      style: IconButton.styleFrom(
        backgroundColor: p.card,
        foregroundColor: p.textPrimary,
        fixedSize: const Size(34, 34),
        padding: EdgeInsets.zero,
        elevation: 2,
        shape: const CircleBorder(),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
    );
  }
}

/// 轨迹采集进行中 / 暂停态的顶部悬浮提示胶囊。
class MapTraceStatusBanner extends StatelessWidget {
  const MapTraceStatusBanner({
    super.key,
    required this.recording,
    required this.modeLabel,
    required this.pointCount,
  });

  final bool recording;
  final String modeLabel;
  final int pointCount;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return IgnorePointer(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.tight,
            ),
            decoration: BoxDecoration(
              color: p.usstRed.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Text(
              recording
                  ? '记录中（$modeLabel）· $pointCount 个点 · 再点一次停止'
                  : '已暂停 · $pointCount 个点 · 点录制按钮继续或保存',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 屏幕空间地标标签：白底红边小圆角，选中时反色并平滑过渡。
class MapLabelChip extends StatelessWidget {
  const MapLabelChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final CampusLabel label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      tooltip: label.name,
      borderRadius: BorderRadius.circular(AppRadius.micro),
      onTap: onTap,
      child: AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.standard,
        constraints: const BoxConstraints(minHeight: 20),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
        decoration: BoxDecoration(
          color: selected ? p.usstRed : p.card.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(AppRadius.micro),
          border: Border.all(
            color: selected ? Colors.white : p.usstRed.withValues(alpha: 0.45),
            width: selected ? 1.2 : 0.8,
          ),
          boxShadow: AppShadow.tile,
        ),
        child: AnimatedDefaultTextStyle(
          duration: AppMotion.of(context, AppMotion.quick),
          curve: AppMotion.standard,
          style: DefaultTextStyle.of(context).style.merge(
            TextStyle(
              fontSize: AppType.micro,
              height: AppType.lineTight,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : p.textPrimary,
            ),
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label.name,
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

/// 自定义起点悬浮提示胶囊：显示当前起点名并提供一键取消。
class MapOriginBanner extends StatelessWidget {
  const MapOriginBanner({
    super.key,
    required this.originName,
    required this.onClear,
  });

  final String originName;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          padding: const EdgeInsets.only(
            left: AppSpace.md,
            right: AppSpace.xxs,
          ),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: p.border),
            boxShadow: AppShadow.tile,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(PhosphorIconsRegular.target, size: 15, color: p.success),
              const SizedBox(width: AppSpace.tight),
              Flexible(
                child: Text(
                  '起点：$originName',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              AppPressable(
                tooltip: '取消起点',
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: onClear,
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(child: Icon(PhosphorIconsRegular.x, size: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 构造地图上的自定义起点 Marker（绿色圆底白字「起」）。
Marker buildMapOriginMarker(BuildContext context, {required LatLng point}) {
  final p = context.palette;
  return Marker(
    point: point,
    width: 26,
    height: 26,
    alignment: Alignment.center,
    child: Container(
      decoration: BoxDecoration(
        color: p.success,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: <BoxShadow>[BoxShadow(color: p.scrim, blurRadius: 4)],
      ),
      alignment: Alignment.center,
      child: const Padding(
        padding: EdgeInsets.all(AppSpace.xxs),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '起',
            style: TextStyle(
              fontSize: AppType.micro,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: AppType.lineSingle,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 构造地图上的实地采样点 Marker（仅内部采样模式显示）。
Marker buildMapSurveyMarker(
  BuildContext context, {
  required MapSurveyPoint point,
  required LatLng displayPoint,
}) {
  final p = context.palette;
  final color = switch (point.kind) {
    SurveyPointKind.entrance => p.success,
    SurveyPointKind.stairs => p.warning,
    SurveyPointKind.ramp => p.info,
    SurveyPointKind.barrier => p.danger,
    SurveyPointKind.shortcut => p.usstRed,
    SurveyPointKind.gcp => p.mapAccent,
  };
  final badge = point.kind.label.substring(0, 1);
  return Marker(
    point: displayPoint,
    width: 22,
    height: 22,
    alignment: Alignment.center,
    child: Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.5),
        boxShadow: <BoxShadow>[BoxShadow(color: p.scrim, blurRadius: 3)],
      ),
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxs),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            badge,
            style: const TextStyle(
              fontSize: AppType.micro,
              fontWeight: FontWeight.w700,
              color: Colors.white,
              height: AppType.lineSingle,
            ),
          ),
        ),
      ),
    ),
  );
}

/// 构造地图上的当前位置蓝点 Marker（含外圈光晕与可选朝向箭头）。
Marker buildMapUserMarker(
  BuildContext context, {
  required LatLng point,
  required double? heading,
}) {
  final p = context.palette;
  return Marker(
    point: point,
    width: 34,
    height: 34,
    alignment: Alignment.center,
    child: Stack(
      alignment: Alignment.center,
      children: <Widget>[
        Container(
          width: 30,
          height: 30,
          decoration: BoxDecoration(
            color: p.mapAccent.withValues(alpha: 0.20),
            shape: BoxShape.circle,
          ),
        ),
        if (heading != null)
          Transform.rotate(
            angle: heading * math.pi / 180,
            child: Icon(
              PhosphorIconsFill.navigationArrow,
              size: 16,
              color: p.mapAccent,
            ),
          ),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: p.mapAccent,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: <BoxShadow>[BoxShadow(color: p.scrim, blurRadius: 4)],
          ),
        ),
      ],
    ),
  );
}

/// 地图左下角底图来源与侵权联系角标（点击查看完整版权说明）。
class MapAttributionBadge extends StatelessWidget {
  const MapAttributionBadge({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      tooltip: '查看地图数据与版权说明',
      borderRadius: BorderRadius.circular(AppRadius.sm),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: p.card.withValues(alpha: 0.90),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: p.border, width: 0.6),
          boxShadow: AppShadow.tile,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(PhosphorIconsRegular.info, size: 13, color: p.textSecondary),
            const SizedBox(width: AppSpace.xs),
            Flexible(
              child: Text(
                '底图来源：上海理工大学官方资料 · 侵删',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.micro,
                  height: AppType.lineTight,
                  color: p.textSecondary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
