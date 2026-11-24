import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/forum/forum_models.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_search_field.dart';
import '../../../widgets/app_segmented_control.dart';

/// 理评列表顶部的控制区：板块分段切换 + 重置 + 搜索 + 快捷排序/筛选（不含评价标签）。
class ForumFilterBar extends StatelessWidget {
  const ForumFilterBar({
    super.key,
    required this.category,
    required this.sort,
    required this.highRatedOnly,
    required this.favoritesOnly,
    required this.canteenFilter,
    required this.hasActiveFilters,
    required this.openMenu,
    required this.sortAnchorKey,
    required this.canteenAnchorKey,
    required this.searchController,
    this.searchFocusNode,
    required this.onCategoryChanged,
    required this.onQueryChanged,
    required this.onOpenSortMenu,
    required this.onToggleHighRated,
    required this.onToggleFavorites,
    required this.onOpenCanteenMenu,
    required this.onResetFilters,
  });

  final ForumCategory category;
  final ForumSort sort;
  final bool highRatedOnly;
  final bool favoritesOnly;
  final String canteenFilter;
  final bool hasActiveFilters;
  final String? openMenu;
  final GlobalKey sortAnchorKey;
  final GlobalKey canteenAnchorKey;
  final TextEditingController searchController;
  final FocusNode? searchFocusNode;
  final ValueChanged<ForumCategory> onCategoryChanged;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onOpenSortMenu;
  final VoidCallback onToggleHighRated;
  final VoidCallback onToggleFavorites;
  final VoidCallback onOpenCanteenMenu;
  final VoidCallback onResetFilters;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final quick = AppMotion.of(context, AppMotion.quick);
    final (sortIcon, sortLabel) = switch (sort) {
      ForumSort.rating => (Icons.star_outline_rounded, '按评分'),
      ForumSort.count => (Icons.forum_outlined, '按评价数'),
      ForumSort.latest => (Icons.schedule_rounded, '最近更新'),
    };

    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.pageH,
        right: AppSpace.pageH,
        bottom: AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(
                child: AppSegmentedControl<ForumCategory>(
                  segments: const <({ForumCategory value, String label})>[
                    (value: ForumCategory.course, label: '课程点评'),
                    (value: ForumCategory.canteen, label: '食堂窗口'),
                  ],
                  selected: category,
                  onChanged: onCategoryChanged,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AnimatedSwitcher(
                duration: quick,
                switchInCurve: AppMotion.standard,
                switchOutCurve: AppMotion.exit,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: ScaleTransition(
                    scale: Tween<double>(begin: 0.92, end: 1).animate(anim),
                    child: child,
                  ),
                ),
                child: hasActiveFilters
                    ? AppPressable(
                        key: const ValueKey<String>('forum-reset'),
                        borderRadius: BorderRadius.circular(AppRadius.pill),
                        onTap: onResetFilters,
                        builder: (context, pressed) => PressScaleContent(
                          pressed: pressed,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.sm,
                              vertical: AppSpace.tight,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Icon(
                                  Icons.restart_alt_rounded,
                                  size: 15,
                                  color: p.usstRedText,
                                ),
                                const SizedBox(width: AppSpace.xs),
                                Text(
                                  '重置',
                                  style: TextStyle(
                                    fontSize: AppType.footnote,
                                    fontWeight: FontWeight.w600,
                                    color: p.usstRedText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : const SizedBox.shrink(
                        key: ValueKey<String>('forum-no-reset'),
                      ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.snug),
          AppSearchField(
            controller: searchController,
            focusNode: searchFocusNode,
            hintText: '搜索',
            onChanged: onQueryChanged,
          ),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: <Widget>[
              AppFilterPill(
                key: sortAnchorKey,
                icon: sortIcon,
                label: sortLabel,
                isFiltered: sort != ForumSort.rating,
                open: openMenu == 'sort',
                onTap: onOpenSortMenu,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: AppChoiceChip(
                  label: '4分以上',
                  icon: highRatedOnly
                      ? Icons.star_rounded
                      : Icons.star_outline_rounded,
                  selected: highRatedOnly,
                  tone: AppChoiceTone.brand,
                  dense: true,
                  radius: AppRadius.md,
                  minHeight: 34,
                  centered: true,
                  fitLabel: true,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  onTap: onToggleHighRated,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: AppChoiceChip(
                  label: '我的收藏',
                  icon: favoritesOnly
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  selected: favoritesOnly,
                  tone: AppChoiceTone.brand,
                  dense: true,
                  radius: AppRadius.md,
                  minHeight: 34,
                  centered: true,
                  fitLabel: true,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  onTap: onToggleFavorites,
                ),
              ),
            ],
          ),
          MotionSwitcher(
            duration: AppMotion.quick,
            child: category == ForumCategory.canteen
                ? Padding(
                    key: const ValueKey<String>('canteen-bar'),
                    padding: const EdgeInsets.only(top: AppSpace.sm),
                    child: Row(
                      children: <Widget>[
                        AppFilterPill(
                          key: canteenAnchorKey,
                          icon: Icons.storefront_outlined,
                          label: canteenFilter.isEmpty ? '全部食堂' : canteenFilter,
                          isFiltered: canteenFilter.isNotEmpty,
                          open: openMenu == 'canteen',
                          onTap: onOpenCanteenMenu,
                        ),
                      ],
                    ),
                  )
                : const SizedBox.shrink(
                    key: ValueKey<String>('no-canteen-bar'),
                  ),
          ),
        ],
      ),
    );
  }
}
