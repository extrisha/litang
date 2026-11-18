import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import 'map_search_panel.dart';

/// 校园地图顶部栏：可选返回键、标题、地标显隐开关与搜索框。
class MapTopBar extends StatelessWidget {
  const MapTopBar({
    super.key,
    required this.showLabels,
    required this.onToggleLabels,
    required this.searchController,
    required this.searchFocus,
    required this.query,
    required this.onQueryChanged,
    required this.onClearQuery,
  });

  final bool showLabels;
  final VoidCallback onToggleLabels;
  final TextEditingController searchController;
  final FocusNode searchFocus;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onClearQuery;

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
                  icon: Icons.arrow_back,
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
              _roundButton(
                context,
                icon: showLabels ? Icons.label : Icons.label_off_outlined,
                tooltip: showLabels ? '隐藏地点标签' : '显示地点标签',
                onTap: onToggleLabels,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          MapSearchBar(
            controller: searchController,
            focusNode: searchFocus,
            query: query,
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
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.tight,
          ),
          decoration: BoxDecoration(
            color: p.usstRed.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(AppRadius.xxl),
          ),
          child: Text(
            recording
                ? '记录中（$modeLabel）· $pointCount 个点 · 再点一次停止'
                : '已暂停 · $pointCount 个点 · 点录制按钮继续或保存',
            style: const TextStyle(
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w600,
              color: Colors.white,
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
          style: TextStyle(
            fontSize: AppType.micro,
            height: AppType.lineTight,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? Colors.white : p.textPrimary,
          ),
          child: Text(
            label.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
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
            child: Icon(Icons.navigation, size: 16, color: p.info),
          ),
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: p.info,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2.5),
            boxShadow: <BoxShadow>[BoxShadow(color: p.scrim, blurRadius: 4)],
          ),
        ),
      ],
    ),
  );
}
