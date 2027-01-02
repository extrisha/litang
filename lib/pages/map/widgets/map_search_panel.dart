import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_labels.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_search_field.dart';

/// 地图搜索框（复用全站统一的 [AppSearchField]，补充浮层投影）。
///
/// 从 `map_page._buildSearchBar` 抽出：它只依赖 controller / focusNode 和
/// 「当前查询词」，不持有状态。
class MapSearchBar extends StatelessWidget {
  const MapSearchBar({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return AppSearchField(
      controller: controller,
      focusNode: focusNode,
      hintText: '搜索',
      boxShadow: AppShadow.overlay,
      onChanged: onChanged,
      onClear: onClear,
    );
  }
}

/// 搜索结果面板：命中地点列表 / 空态。
class MapSearchResultsPanel extends StatelessWidget {
  const MapSearchResultsPanel({
    super.key,
    required this.results,
    required this.onTapLabel,
    this.maxHeight = 320,
  });

  final List<CampusLabel> results;
  final ValueChanged<CampusLabel> onTapLabel;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (results.isEmpty) {
      return _Panel(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 18),
          child: Center(
            child: Text(
              '没有找到相关地点',
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textSecondary,
              ),
            ),
          ),
        ),
      );
    }
    return _Panel(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: AppScrollList.children(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          barInset: AppScrollbar.cardInset,
          children: <Widget>[
            for (final label in results)
              ListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                leading: Icon(
                  PhosphorIconsRegular.mapPin,
                  size: 18,
                  color: p.usstRedText,
                ),
                title: Text(
                  label.name,
                  style: const TextStyle(fontSize: AppType.subhead),
                ),
                subtitle: Text(
                  mapCategoryOf(label.name),
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
                onTap: () => onTapLabel(label),
              ),
          ],
        ),
      ),
    );
  }
}

/// 地图上的浮层面板外壳（白底 + 圆角 + 投影）
class _Panel extends StatelessWidget {
  const _Panel({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(AppRadius.card),
      elevation: 4,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: child,
      ),
    );
  }
}

/// 地点分类文案（搜索结果副标题、详情卡副标题共用）。
///
/// 从 `map_page._categoryOf` 提出来：它被两处用到，且是**纯字符串判定**，
/// 放在组件层比留在 1800 行的 State 里更好找。
String mapCategoryOf(String name) {
  if (name.contains('食堂') || name.contains('餐厅')) return '食堂餐饮';
  if (name.contains('宿舍') || name.contains('公寓')) return '宿舍公寓';
  if (name.contains('图文') || name.contains('图书') || name.contains('档案馆')) {
    return '图书自习';
  }
  if (name.contains('运动场') || name.contains('体育') || name.contains('球场')) {
    return '运动场馆';
  }
  if (name.contains('校门') || name.contains('门）') || name.contains('大门')) {
    return '校门';
  }
  if (name.contains('教学楼') || name.contains('学院') || name.contains('实验')) {
    return '教学楼';
  }
  return '校园地点';
}
