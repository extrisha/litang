import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/space_booking_api.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_progress.dart';
import '../../../widgets/app_refresh.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/async_state.dart';
import '../../../widgets/auth_gate.dart';
import '../space_booking_controller.dart';
import 'space_reservation_actions_sheet.dart';
import 'space_reservation_card.dart';
import 'space_sign_code_dialog.dart';

/// 空间预约「我的预约」列表 Tab（含状态筛选、无限分页与操作面板）。
class SpaceReservationsTab extends StatefulWidget {
  const SpaceReservationsTab({
    super.key,
    required this.controller,
    required this.onRefresh,
    required this.onOpenWebBooking,
    required this.onGoToRooms,
    required this.onCancel,
    required this.onSignOut,
    required this.onAfk,
  });

  final SpaceBookingController controller;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenWebBooking;
  final VoidCallback onGoToRooms;
  final ValueChanged<SpaceReservation> onCancel;
  final ValueChanged<SpaceReservation> onSignOut;
  final ValueChanged<SpaceReservation> onAfk;

  @override
  State<SpaceReservationsTab> createState() => _SpaceReservationsTabState();
}

class _SpaceReservationsTabState extends State<SpaceReservationsTab> {
  static const double _loadMoreThreshold = 400;
  final ScrollController _scroll = ScrollController();

  SpaceBookingController get _c => widget.controller;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _scheduleLoadMoreCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      if (_scroll.position.extentAfter < _loadMoreThreshold) {
        _c.maybeLoadMoreHistory();
      }
    });
  }

  bool _handleScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.extentAfter < _loadMoreThreshold) {
      _c.maybeLoadMoreHistory();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    _scheduleLoadMoreCheck();
    final reservationsError =
        _c.reservationsError ?? _c.historyError ?? _c.error;
    if ((_c.currentLoading || _c.historyLoading) && _c.reservations.isEmpty) {
      return const AsyncStateView(loading: true);
    }

    if (reservationsError != null && _c.reservations.isEmpty) {
      return AuthAwareErrorState(
        message: reservationsError,
        onRetry: widget.onRefresh,
        secondaryLabel: '在网页端查看',
        onSecondary: widget.onOpenWebBooking,
      );
    }

    final filtered = _c.filteredReservations;
    final activeCount = _c.sortedReservations
        .where((r) => r.isUpcoming || r.isInProgress)
        .length;
    final pastCount = _c.sortedReservations
        .where((r) => r.isFinished || r.isCancelled)
        .length;

    return AppRefreshView(
      onRefresh: widget.onRefresh,
      child: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.snug,
            ),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _filterChip('全部 (${_c.reservations.length})', 0),
                _filterChip('进行中 ($activeCount)', 1),
                _filterChip('已结束 ($pastCount)', 2),
              ],
            ),
          ),
          if (_c.currentLoading) const AppProgressBar(),
          if (_c.reservationsError != null)
            _errorBanner(
              '当前预约刷新失败：${_c.reservationsError}',
              _c.loadCurrentReservations,
            ),
          if (_c.historyError != null)
            _errorBanner(
              '历史预约加载失败：${_c.historyError}',
              () => _c.loadHistory(reset: _c.historyResetFailed),
            ),
          Expanded(
            child: filtered.isEmpty
                // 空态也要可滚动，否则 RefreshIndicator 收不到滚动通知、拉不动
                ? LayoutBuilder(
                    builder: (ctx, constraints) => SingleChildScrollView(
                      physics: kAppListPhysics,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: AsyncStateView(
                            emptyIcon: PhosphorIconsRegular.calendarX,
                            emptyText: _c.reservationFilterIndex == 1
                                ? '当前没有进行中或待使用的预约'
                                : _c.reservationFilterIndex == 2
                                ? '当前没有历史预约记录'
                                : '当前没有进行中或近期的预约记录',
                            secondaryLabel: '去挑选研修空间',
                            onSecondary: widget.onGoToRooms,
                          ),
                        ),
                      ),
                    ),
                  )
                : NotificationListener<ScrollMetricsNotification>(
                    onNotification: (notification) {
                      if (notification.depth == 0) _c.maybeLoadMoreHistory();
                      return false;
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _handleScroll,
                      child: AppScrollList(
                        key: const ValueKey('reservations-list'),
                        controller: _scroll,
                        padding: const EdgeInsets.fromLTRB(
                          AppSpace.lg,
                          0,
                          AppSpace.lg,
                          AppSpace.xxl,
                        ),
                        physics: kAppListPhysics,
                        separator: const SizedBox.shrink(),
                        itemCount: filtered.length + 1,
                        itemBuilder: (ctx, i) {
                          if (i == filtered.length) {
                            return _footer(filtered.length);
                          }
                          final res = filtered[i];
                          return SpaceReservationCard(
                            reservation: res,
                            onShowSignCode: () =>
                                showSpaceSignCodeDialog(context, res),
                            onSignOut: () => widget.onSignOut(res),
                            onTap: () => showSpaceReservationActions(
                              context,
                              reservation: res,
                              onShowSignCode: () =>
                                  showSpaceSignCodeDialog(context, res),
                              onAfk: () => widget.onAfk(res),
                              onSignOut: () => widget.onSignOut(res),
                              onCancel: () => widget.onCancel(res),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _footer(int loadedCount) {
    final p = context.palette;
    final Widget child;
    if (_c.historyError != null) {
      child = const SizedBox(height: AppSpace.sm);
    } else if (_c.historyLoading) {
      child = Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const AppSpinner.tiny(),
          const SizedBox(width: AppSpace.sm),
          Text(
            '正在加载更早的预约…',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ],
      );
    } else if (!_c.hasMoreHistory && loadedCount > 0) {
      child = Text(
        '没有更早的预约了',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
      );
    } else {
      child = const SizedBox.shrink();
    }

    return Padding(
      key: const ValueKey('reservations-footer'),
      padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
      child: Center(child: child),
    );
  }

  Widget _errorBanner(String message, VoidCallback retry) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppSpace.lg,
      AppSpace.xs,
      AppSpace.lg,
      AppSpace.xs,
    ),
    child: AppNoticeBlock(
      tone: AppNoticeTone.warning,
      dense: true,
      message: message,
      action: TextButton(onPressed: retry, child: const Text('重试')),
    ),
  );

  Widget _filterChip(String label, int index) {
    return AppChoiceChip(
      label: label,
      selected: _c.reservationFilterIndex == index,
      dense: true,
      onTap: () => _c.setReservationFilter(index),
    );
  }
}
