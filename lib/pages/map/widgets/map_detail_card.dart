import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import 'map_search_panel.dart';

/// 地点详情卡：名称 / 分类（+ 距离）/ 路线摘要 / 两个主操作。
///
/// 从 `map_page._buildDetailCard` 抽出（约 145 行）。页面只负责算距离和路线、
/// 提供四个回调；卡片的排版（图标块、关闭键的热区、两个等宽按钮）都在这里。
class MapDetailCard extends StatelessWidget {
  const MapDetailCard({
    super.key,
    required this.label,
    required this.distanceText,
    required this.routeText,
    required this.isOrigin,
    required this.onClose,
    required this.onClearRoute,
    required this.onWalkRoute,
    required this.onSetOrigin,
    required this.onNavigateExternal,
  });

  final CampusLabel label;

  /// 「距您约 120 米」或「距起点约 120 米」，没有参考点时为 null
  final String? distanceText;

  /// 「步行 320 米 · 4 分钟」，没有路线时为 null
  final String? routeText;

  /// 当前地标是否已设为自定义起点
  final bool isOrigin;

  final VoidCallback onClose;
  final VoidCallback onClearRoute;
  final VoidCallback? onWalkRoute;
  final VoidCallback onSetOrigin;
  final VoidCallback onNavigateExternal;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: p.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: p.shadow,
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppIconBadge(icon: PhosphorIconsRegular.mapPin),
              const SizedBox(width: AppSpace.snug),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label.name,
                      style: const TextStyle(
                        fontSize: AppType.headline,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      distanceText == null
                          ? mapCategoryOf(label.name)
                          : '${mapCategoryOf(label.name)} · $distanceText',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '关闭',
                icon: Icon(
                  PhosphorIconsRegular.x,
                  size: 18,
                  color: p.textSecondary,
                ),
                padding: EdgeInsets.zero,
                // 原来的 BoxConstraints() 把热区压到图标本身（约 18dp），
                // 远低于 44dp 的最小点击目标；视觉仍是小叉，热区给足。
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                onPressed: onClose,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.snug),
          if (routeText != null) ...<Widget>[
            Row(
              children: <Widget>[
                Icon(
                  PhosphorIconsRegular.personSimpleWalk,
                  size: 15,
                  color: p.usstRedText,
                ),
                const SizedBox(width: AppSpace.tight),
                Expanded(
                  child: Text(
                    routeText!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      fontWeight: FontWeight.w600,
                      color: p.usstRedText,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                AppPressable(
                  onTap: onClearRoute,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.xs,
                      vertical: AppSpace.xxs,
                    ),
                    child: Text(
                      '清除',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: onWalkRoute,
                  icon: const Icon(
                    PhosphorIconsRegular.personSimpleWalk,
                    size: 16,
                  ),
                  label: const Text(
                    '走过去',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.usstRed,
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpace.snug,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: onSetOrigin,
                  icon: Icon(
                    isOrigin
                        ? PhosphorIconsRegular.x
                        : PhosphorIconsRegular.target,
                    size: 16,
                  ),
                  label: Text(
                    isOrigin ? '取消起点' : '从这里出发',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: AppType.footnote),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.usstRedText,
                    side: BorderSide(color: p.usstRed, width: 1),
                    padding: const EdgeInsets.symmetric(
                      vertical: AppSpace.snug,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              IconButton(
                tooltip: '外部地图导航',
                onPressed: onNavigateExternal,
                icon: const Icon(PhosphorIconsRegular.signpost, size: 18),
                style: IconButton.styleFrom(
                  foregroundColor: p.textPrimary,
                  backgroundColor: p.surfaceSubtle,
                  fixedSize: const Size(44, 44),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
