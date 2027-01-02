import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../data/jwc/space_filters.dart';
import '../../../widgets/app_refresh.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/async_state.dart';
import '../../../widgets/auth_gate.dart';
import '../../../widgets/filter_panel.dart';
import '../space_booking_controller.dart';
import 'space_controls_bar.dart';
import 'space_room_card.dart';

/// 空间预约「研修空间」列表 Tab。
class SpaceRoomsTab extends StatefulWidget {
  const SpaceRoomsTab({
    super.key,
    required this.controller,
    required this.onRefresh,
    required this.onOpenWebBooking,
    required this.onOpenRoom,
  });

  final SpaceBookingController controller;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenWebBooking;
  final ValueChanged<SpaceRoom> onOpenRoom;

  @override
  State<SpaceRoomsTab> createState() => _SpaceRoomsTabState();
}

class _SpaceRoomsTabState extends State<SpaceRoomsTab> {
  final GlobalKey _capacityPillKey = GlobalKey();
  final GlobalKey _buildingPillKey = GlobalKey();
  bool _buildingMenuOpen = false;
  bool _capacityMenuOpen = false;

  SpaceBookingController get _c => widget.controller;

  Widget get _controlsBar => SpaceControlsBar(
    date: _c.selectedDate,
    onDateChanged: _c.changeDate,
    capacityLabel: SpaceRoomFilters.capacityLabel(_c.selectedCapacityFilter),
    capacityFiltered:
        _c.selectedCapacityFilter != SpaceRoomFilters.allCapacities,
    capacityOpen: _capacityMenuOpen,
    capacityAnchorKey: _capacityPillKey,
    onCapacityTap: _openCapacityMenu,
    buildingLabel:
        '${SpaceRoomFilters.buildingShortName(_c.selectedBuilding)} · '
        '${_c.countForBuilding(_c.selectedBuilding)} 间',
    buildingFiltered: _c.selectedBuilding != SpaceRoomFilters.allBuildings,
    buildingOpen: _buildingMenuOpen,
    buildingAnchorKey: _buildingPillKey,
    onBuildingTap: _openBuildingMenu,
  );

  Future<void> _openBuildingMenu() async {
    if (_buildingMenuOpen || _capacityMenuOpen) return;
    setState(() => _buildingMenuOpen = true);
    String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _buildingPillKey,
        dense: true,
        minWidth: 220,
        items: <FilterOption>[
          for (final b in _c.availableBuildings)
            FilterOption(
              value: b,
              label: SpaceRoomFilters.buildingShortName(b),
              secondary: '${_c.countForBuilding(b)} 间',
              selected: b == _c.selectedBuilding,
            ),
        ],
      );
    } finally {
      if (mounted) setState(() => _buildingMenuOpen = false);
    }
    if (!mounted) return;
    if (picked != null) _c.setBuilding(picked);
  }

  Future<void> _openCapacityMenu() async {
    if (_buildingMenuOpen || _capacityMenuOpen) return;
    const options = <String>['全部', '单人间', '1~4人', '3~6人'];
    setState(() => _capacityMenuOpen = true);
    String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _capacityPillKey,
        dense: true,
        minWidth: 180,
        items: <FilterOption>[
          for (final opt in options)
            FilterOption(
              value: opt,
              label: SpaceRoomFilters.capacityLabel(opt),
              secondary: '${_c.countForCapacity(opt)} 间',
              selected: opt == _c.selectedCapacityFilter,
            ),
        ],
      );
    } finally {
      if (mounted) setState(() => _capacityMenuOpen = false);
    }
    if (!mounted) return;
    if (picked != null) _c.setCapacity(picked);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final roomsError = _c.roomsError ?? _c.error;
    if (_c.loading && _c.rooms.isEmpty) {
      return Column(
        children: <Widget>[
          _controlsBar,
          const Expanded(child: AsyncStateView(loading: true)),
        ],
      );
    }

    if (roomsError != null && _c.rooms.isEmpty) {
      return Column(
        children: <Widget>[
          _controlsBar,
          Expanded(
            child: AuthAwareErrorState(
              message: roomsError,
              onRetry: widget.onRefresh,
              secondaryLabel: '在网页端打开',
              onSecondary: widget.onOpenWebBooking,
            ),
          ),
        ],
      );
    }

    final filtered = _c.filteredRooms;
    final availableCount = filtered.where((r) => r.isAvailable).length;

    return AppRefreshView(
      onRefresh: widget.onRefresh,
      child: AppScrollView(
        scrollToTop: true,
        physics: kAppListPhysics,
        slivers: <Widget>[
          SliverToBoxAdapter(child: _controlsBar),
          if (filtered.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.snug,
                  AppSpace.lg,
                  0,
                ),
                child: Row(
                  children: <Widget>[
                    Text(
                      '共 ${filtered.length} 间',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      '可预约 $availableCount 间',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600,
                        color: availableCount > 0
                            ? p.successText
                            : p.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    if (_c.loading) const AppSpinner.tiny(),
                  ],
                ),
              ),
            ),
          if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: AsyncStateView(
                  emptyIcon: PhosphorIconsRegular.armchair,
                  emptyText:
                      _c.selectedBuilding == SpaceRoomFilters.allBuildings
                      ? '当前筛选条件下暂无研讨空间'
                      : '【${_c.selectedBuilding}】暂无匹配研讨空间',
                  secondaryLabel:
                      _c.selectedBuilding != SpaceRoomFilters.allBuildings ||
                          _c.selectedCapacityFilter !=
                              SpaceRoomFilters.allCapacities
                      ? '重置筛选条件'
                      : null,
                  onSecondary: _c.resetRoomFilters,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.sm,
              ),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((ctx, i) {
                  final room = filtered[i];
                  return SpaceRoomCard(
                    room: room,
                    onTap: () => widget.onOpenRoom(room),
                  );
                }, childCount: filtered.length),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: AppSpace.xxxl)),
        ],
      ),
    );
  }
}
