import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../widgets/app_layout.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_motion.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/auth_gate.dart';
import 'space_booking_controller.dart';
import 'space_room_detail_page.dart';
import 'space_web_navigator.dart';
import 'widgets/space_reservations_tab.dart';
import 'widgets/space_rooms_tab.dart';

/// 空间预约原生主页面（图书馆研讨间 / 静音舱 / 研修空间系统）
class SpaceBookingPage extends StatefulWidget {
  const SpaceBookingPage({super.key, this.api});

  final SpaceBookingApi? api;

  static const String spaceBaseUrl =
      'https://libspace.usst.edu.cn/student/studentIndex';

  @override
  State<SpaceBookingPage> createState() => _SpaceBookingPageState();
}

class _SpaceBookingPageState extends State<SpaceBookingPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  late final SpaceBookingController _controller = SpaceBookingController(
    initialApi: widget.api,
    onToast: _showSnack,
  );

  /// 网页端入口是否正在打开中（防止连点叠出多个遮罩/页面）
  bool _webBookingOpening = false;

  @override
  void initState() {
    super.initState();
    _controller.initAndLoad();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
    String cancelLabel = '取消',
    bool destructive = false,
    Color? confirmColor,
  }) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: title,
        message: content,
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(
            label: cancelLabel,
            result: false,
            isCancel: true,
          ),
          AppAlertAction<bool>(
            label: confirmLabel,
            result: true,
            destructive: destructive,
            color: confirmColor,
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _handleCancel(SpaceReservation res) async {
    if (_controller.api == null) {
      _showSnack(AuthGate.jwgl.expiredMessage);
      return;
    }
    final confirmed = await _confirm(
      title: '确认取消预约',
      content: '您确定要取消【${res.roomName}】(${res.date} ${res.timeRange}) 的预约吗？',
      confirmLabel: '确认取消',
      cancelLabel: '放弃',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    await _controller.performReservationAction(
      action: (api) => api.cancelReservation(res.id),
      successMessage: '预约已成功取消',
      failureMessage: '取消预约失败，请稍后重试或在网页端操作',
    );
  }

  Future<void> _handleSignOut(SpaceReservation res) async {
    if (_controller.api == null || res.roomId.isEmpty) {
      _showSnack('当前预约缺少房间信息，请到网页端操作');
      return;
    }
    final confirmed = await _confirm(
      title: '确认签退',
      content: '确认对【${res.roomName}】执行签退并释放房间吗？',
      confirmLabel: '确认签退',
      destructive: true,
    );
    if (!confirmed || !mounted) return;

    await _controller.performReservationAction(
      action: (api) => api.signOutReservation(roomId: res.roomId),
      successMessage: '签退成功，房间已释放',
      failureMessage: '签退失败，请重试或在门口设备刷卡',
    );
  }

  Future<void> _handleAfk(SpaceReservation res) async {
    if (_controller.api == null || res.roomId.isEmpty) {
      _showSnack('当前预约缺少房间信息，请到网页端操作');
      return;
    }
    final confirmed = await _confirm(
      title: '确认暂离',
      content: '使用中暂离最长 30 分钟。超过时间系统将自动释放房间，确定暂离吗？',
      confirmLabel: '确认暂离',
      confirmColor: context.palette.warning,
    );
    if (!confirmed || !mounted) return;

    await _controller.performReservationAction(
      action: (api) => api.afkReservation(roomId: res.roomId),
      successMessage: '已登记暂离，请在 30 分钟内返回',
      failureMessage: '登记暂离失败，请稍后重试',
    );
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<void> _openRoomDetail(SpaceRoom room) async {
    final api = _controller.api;
    if (api == null) return;
    final prevDate = _controller.selectedDate;
    final goToReservations = await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => SpaceRoomDetailPage(
          room: room,
          initialDate: prevDate,
          api: api,
          onDateChanged: _controller.syncDateFromDetail,
          onReservationCompleted: _controller.initAndLoad,
        ),
      ),
    );
    if (!mounted) return;
    if (goToReservations == true) {
      _tabs.animateTo(
        1,
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.standard,
      );
      _controller.loadCurrentReservations();
    }
    if (!_isSameDay(prevDate, _controller.selectedDate) && mounted) {
      await _controller.loadRooms(_controller.selectedDate);
    }
  }

  Future<void> _openWebBooking() async {
    if (_webBookingOpening) return;
    _webBookingOpening = true;
    try {
      await openSpaceWebBooking(
        context,
        api: _controller.api,
        date: _controller.selectedDate,
      );
      // 网页端登录可能已顶掉服务端会话：作废本地 token 逼一次重新认证
      if (!mounted) return;
      await _controller.invalidateTokenAndReload();
    } finally {
      _webBookingOpening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final tabBar = TabBar(
      controller: _tabs,
      indicatorWeight: 3,
      labelStyle: const TextStyle(
        fontWeight: FontWeight.bold,
        fontSize: AppType.body,
      ),
      unselectedLabelStyle: const TextStyle(
        fontWeight: FontWeight.normal,
        fontSize: AppType.body,
      ),
      tabs: <Widget>[
        Tab(
          icon: const Icon(PhosphorIconsRegular.doorOpen, size: 20),
          iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 44),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('研修空间', maxLines: 1, softWrap: false),
            ),
          ),
        ),
        Tab(
          icon: const Icon(PhosphorIconsRegular.calendarBlank, size: 20),
          iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 44),
            child: const FittedBox(
              fit: BoxFit.scaleDown,
              child: Text('我的预约', maxLines: 1, softWrap: false),
            ),
          ),
        ),
      ],
    );
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('空间预约'),
        actions: <Widget>[
          IconButton(
            tooltip: '在官方网页端打开',
            icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 20),
            onPressed: _openWebBooking,
          ),
        ],
        bottom: PreferredSize(
          preferredSize: tabBar.preferredSize,
          child: AppCenteredContainer(
            maxWidth: AppContentWidth.wide,
            child: tabBar,
          ),
        ),
      ),
      body: AppCenteredContainer(
        maxWidth: AppContentWidth.wide,
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) => TabBarView(
            controller: _tabs,
            children: <Widget>[
              SpaceRoomsTab(
                controller: _controller,
                onRefresh: _controller.initAndLoad,
                onOpenWebBooking: _openWebBooking,
                onOpenRoom: _openRoomDetail,
              ),
              SpaceReservationsTab(
                controller: _controller,
                onRefresh: _controller.initAndLoad,
                onOpenWebBooking: _openWebBooking,
                onGoToRooms: () => _tabs.animateTo(
                  0,
                  duration: AppMotion.of(context, AppMotion.quick),
                  curve: AppMotion.standard,
                ),
                onCancel: _handleCancel,
                onSignOut: _handleSignOut,
                onAfk: _handleAfk,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
