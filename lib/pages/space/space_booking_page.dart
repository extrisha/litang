import 'dart:async';

import 'package:flutter/material.dart';

import '../../widgets/app_scroll_list.dart';

import '../../widgets/app_toast.dart';
import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/date_format.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../data/jwc/space_filters.dart';
import 'widgets/space_controls_bar.dart';
import 'widgets/space_reservation_actions_sheet.dart';
import 'widgets/space_reservation_card.dart';
import 'widgets/space_room_card.dart';
import 'widgets/space_sign_code_dialog.dart';
import '../../data/jwc/space_web_url.dart';
import '../../data/request_guard.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/async_state.dart';
import '../../widgets/app_progress.dart';
import '../../widgets/filter_panel.dart';
import '../../widgets/blocking_progress.dart';
import '../simple_web_page.dart';
import 'space_room_detail_page.dart';
import '../../widgets/app_spinner.dart';

/// 空间预约原生主页面（图书馆研讨间 / 静音舱 / 研修空间系统）
class SpaceBookingPage extends StatefulWidget {
  const SpaceBookingPage({super.key, this.api});

  final SpaceBookingApi? api;

  static const String spaceBaseUrl =
      'https://libspace.usst.edu.cn/student/studentIndex';

  @override
  State<SpaceBookingPage> createState() => _SpaceBookingPageState();
}

class _SpaceBookingPageState extends State<SpaceBookingPage> {
  SpaceBookingApi? _api;
  bool _loading = false;
  String? _error;

  /// 两个数据源各自的失败信息。
  ///
  /// 房间列表和预约记录来自不同接口，一边失败不该把另一边也清空/报错。
  /// 整页级错误（未登录、CAS 失败）仍走 [_error]。
  String? _roomsError;
  String? _reservationsError;
  String? _historyError;
  bool _currentLoading = false;
  bool _historyLoading = false;
  int _historyPage = 0;
  bool _hasMoreHistory = false;
  bool _historyResetFailed = false;

  /// 列表请求代次。`_initAndLoad`（首次/下拉刷新/重试）与 `_changeDate`（切日期）
  /// 会并发，先发的慢响应不能覆盖后发的结果。
  final RequestGuard _roomsGuard = RequestGuard();
  final RequestGuard _initGuard = RequestGuard();
  final RequestGuard _currentGuard = RequestGuard();
  final RequestGuard _historyGuard = RequestGuard();

  /// 网页端入口是否正在打开中（防止连点叠出多个遮罩/页面）
  bool _webBookingOpening = false;

  /// 取消/签退/暂离等写操作是否正在进行（防止连点重复提交）
  bool _actionInFlight = false;

  List<SpaceRoom> _rooms = const <SpaceRoom>[];
  List<SpaceReservation> _currentReservations = const [];
  List<SpaceReservation> _historyReservations = const [];

  /// 当前预约 + 历史分页，按 id 去重（实现在 [SpaceReservationFilters.merged]）
  List<SpaceReservation> get _reservations => SpaceReservationFilters.merged(
    _currentReservations,
    _historyReservations,
  );

  late DateTime _selectedDate;
  String _selectedBuilding = '全部场馆';
  String _selectedCapacityFilter = '全部'; // 全部, 单人间, 1~4人, 3~6人
  int _reservationFilterIndex = 0; // 0: 全部, 1: 进行中, 2: 已结束

  /// 「人数」下拉的锚点（`showFilterPanel` 靠它算位置）
  final GlobalKey _capacityPillKey = GlobalKey();

  /// 「场馆」下拉的锚点
  final GlobalKey _buildingPillKey = GlobalKey();

  /// 两个下拉是否展开（箭头翻转用；面板关掉时置回 false）
  bool _buildingMenuOpen = false;
  bool _capacityMenuOpen = false;

  @override
  void initState() {
    super.initState();
    _selectedDate = DateTime.now();
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final requestId = _initGuard.begin();
    _roomsGuard.invalidate();
    _currentGuard.invalidate();
    _historyGuard.invalidate();
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
        _roomsError = null;
        _reservationsError = null;
        _historyError = null;
        _currentLoading = true;
        _historyLoading = true;
      });
    }

    try {
      if (widget.api != null) {
        _api = widget.api;
      } else {
        final sessionOk = await JwglAuth.instance.ensureSession();
        if (!mounted || !_initGuard.isCurrent(requestId)) return;
        final client = JwglAuth.instance.client;
        if (!sessionOk || client == null) {
          _handleInitFailure('请先在“我的”页面登录统一身份认证（CAS）后再使用空间预约');
          return;
        }
        if (_api == null || !identical(_api!.casClient, client)) {
          _api = SpaceBookingApi(client);
          _rooms = [];
          _currentReservations = [];
          _historyReservations = [];
        }
      }
      final ok = await _api!.ensureAuthenticated();
      if (!mounted || !_initGuard.isCurrent(requestId)) return;
      if (!ok) {
        _handleInitFailure('统一身份认证（CAS）免密登录空间预约失败，请检查网络或登录 WebVPN 后重试');
        return;
      }
      await Future.wait([
        _loadRooms(_selectedDate),
        _loadCurrentReservations(),
        _loadHistory(reset: true),
      ]);
    } catch (e) {
      if (!mounted || !_initGuard.isCurrent(requestId)) return;
      _handleInitFailure(_message(e, '空间预约加载失败，请重试'));
    }
  }

  String _message(Object error, String fallback) =>
      error is SpaceBookingException ? error.message : fallback;

  Future<void> _loadCurrentReservations() async {
    final requestId = _currentGuard.begin();
    setState(() {
      _currentLoading = true;
      _reservationsError = null;
    });
    try {
      final items = await _api!.fetchCurrentReservations();
      if (!mounted || !_currentGuard.isCurrent(requestId)) return;
      setState(() => _currentReservations = items);
    } catch (e) {
      if (!mounted || !_currentGuard.isCurrent(requestId)) return;
      setState(() => _reservationsError = _message(e, '当前预约加载失败'));
    } finally {
      if (mounted && _currentGuard.isCurrent(requestId)) {
        setState(() => _currentLoading = false);
      }
    }
  }

  Future<void> _loadHistory({bool reset = false}) async {
    if (!reset && _historyLoading) return;
    final requestId = _historyGuard.begin();
    final page = reset ? 1 : _historyPage + 1;
    setState(() {
      _historyLoading = true;
      _historyError = null;
    });
    try {
      final result = await _api!.fetchReservationHistory(page: page);
      if (!mounted || !_historyGuard.isCurrent(requestId)) return;
      setState(() {
        final unique = <String, SpaceReservation>{
          if (!reset)
            for (final item in _historyReservations) item.id: item,
          for (final item in result.items) item.id: item,
        };
        _historyReservations = unique.values.toList();
        _historyPage = result.page;
        _hasMoreHistory = result.hasMore;
      });
    } catch (e) {
      if (!mounted || !_historyGuard.isCurrent(requestId)) return;
      setState(() {
        _historyError = _message(e, '历史预约加载失败');
        _historyResetFailed = reset;
      });
    } finally {
      if (mounted && _historyGuard.isCurrent(requestId)) {
        setState(() => _historyLoading = false);
        _scheduleLoadMoreCheck();
      }
    }
  }

  /// 「我的预约」列表的滚动控制器（无限滚动用）
  final ScrollController _reservationsScroll = ScrollController();

  /// 距离底部多远开始翻页
  static const double _loadMoreThreshold = 400;

  /// 滚到接近底部就自动翻页（不再有「加载更多」按钮）。
  ///
  /// 三重防抖都在这里：`_historyLoading`（同一时刻只发一页）、
  /// `_historyError != null`（失败后等用户点「重试」，不自动重试）、
  /// `_hasMoreHistory`（没有下一页就不发）。
  void _maybeLoadMoreHistory() {
    if (!_hasMoreHistory || _historyLoading || _historyError != null) return;
    if (_api == null) return;
    if (_reservations.isEmpty && _historyReservations.isEmpty) return;
    unawaited(_loadHistory());
  }

  bool _handleReservationScroll(ScrollNotification notification) {
    if (notification.depth != 0) return false;
    if (notification.metrics.extentAfter < _loadMoreThreshold) {
      _maybeLoadMoreHistory();
    }
    return false;
  }

  /// 布局完成后再判断一次"要不要继续翻页"。
  ///
  /// 只靠滚动通知不够：每页 20 条在 iPad / 桌面上往往不满一屏，内容没有溢出
  /// 就不会产生 metrics 变化，列表永远等不到第一次滚动。这里在帧末量一次
  /// `extentAfter`，不满一屏就继续补页（补到超过一屏 + 阈值为止，不会无限拉）。
  void _scheduleLoadMoreCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_reservationsScroll.hasClients) return;
      if (_reservationsScroll.position.extentAfter < _loadMoreThreshold) {
        _maybeLoadMoreHistory();
      }
    });
  }

  @override
  void dispose() {
    _reservationsScroll.dispose();
    _initGuard.invalidate();
    _roomsGuard.invalidate();
    _currentGuard.invalidate();
    _historyGuard.invalidate();
    super.dispose();
  }

  /// 首次加载/整页刷新失败：始终留下错误信息，有旧数据时再补一条提示。
  ///
  /// 错误只在「该 tab 自己没数据」时整页渲染，所以有旧数据时不会把列表换掉；
  /// 但如果另一个 tab 本来就是空的（例如房间一直没拉到、只有预约记录），
  /// 也必须让它显示真实原因，而不是「暂无研讨空间」。
  void _handleInitFailure(String message) {
    final hasData = _rooms.isNotEmpty || _reservations.isNotEmpty;
    setState(() {
      _loading = false;
      _currentLoading = false;
      _historyLoading = false;
      _error = message;
    });
    if (hasData) {
      _showSnack('刷新失败：$message，当前显示上次加载的数据');
    } else {
      debugPrint('[space] 加载失败：$message');
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  Future<void> _changeDate(DateTime date) async {
    setState(() {
      _selectedDate = date;
      _rooms = [];
    });
    if (_api == null) return _initAndLoad();
    await _loadRooms(date);
  }

  Future<void> _loadRooms(DateTime date) async {
    final requestId = _roomsGuard.begin();
    setState(() {
      _loading = true;
      _roomsError = null;
    });
    final api = _api;
    if (api == null) {
      // 首次登录就没成功时 `_api` 为 null：这里必须把 loading 收掉并明确报错，
      // 否则页面会永久停在转圈，连错误提示都看不到。
      setState(() {
        _rooms = const <SpaceRoom>[];
        _roomsError = '登录状态已失效，请返回上一页重新登录';
        _loading = false;
      });
      return;
    }

    try {
      final rooms = await api.fetchRooms(date: DateFmt.ymd(date));
      if (!mounted || !_roomsGuard.isCurrent(requestId)) return;
      setState(() {
        _rooms = rooms;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || !_roomsGuard.isCurrent(requestId)) return;
      setState(() {
        // 切日期失败时不能保留上一天的列表，否则界面会变成「新日期 + 旧房间」，
        // 用户会照着错的可用状态去挑房间。
        _rooms = const <SpaceRoom>[];
        // 接口层已经把「登录失效」「HTTP 失败」「解析失败」分开了，直接透出
        _roomsError = e is SpaceBookingException
            ? e.message
            : '获取空间预约数据失败，请检查网络或登录 WebVPN 后重试';
        _loading = false;
      });
    }
  }

  List<SpaceRoom> get _filteredRooms => SpaceRoomFilters.apply(
    _rooms,
    building: _selectedBuilding,
    capacity: _selectedCapacityFilter,
  );

  List<String> get _availableBuildings =>
      SpaceRoomFilters.availableBuildings(_rooms);

  int _countForBuilding(String b) => SpaceRoomFilters.countForBuilding(
    _rooms,
    b,
    capacity: _selectedCapacityFilter,
  );

  int _countForCapacity(String capacity) => SpaceRoomFilters.countForCapacity(
    _rooms,
    capacity,
    building: _selectedBuilding,
  );

  List<SpaceReservation> get _filteredReservations =>
      SpaceReservationFilters.apply(
        _sortedReservations,
        _reservationFilterIndex,
      );

  /// 预约列表排序：使用中 → 待使用（时间正序）→ 已结束（时间倒序）。
  /// 实现在 [SpaceReservationFilters.sorted]。
  List<SpaceReservation> get _sortedReservations =>
      SpaceReservationFilters.sorted(_reservations);

  /// 统一的二次确认弹窗。
  ///
  /// [confirmColor] 现在真的生效了（`AppAlertAction.color`）：「确认暂离」用
  /// `palette.warning`，和普通确认区分开。不传就按默认（主色红字）。
  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
    String cancelLabel = '取消',
    Color? confirmColor,
  }) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: title,
        message: content,
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: cancelLabel, result: false),
          AppAlertAction<bool>(
            label: confirmLabel,
            result: true,
            color: confirmColor,
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// 执行一个写操作：做重入保护，成功后刷新数据。
  ///
  /// 原先三个操作都是「直接 await → 弹提示」，连点会发出两次请求
  /// （取消/签退接口不具备幂等性，第二次会报错，用户会以为第一次没成功）。
  Future<void> _performReservationAction({
    required Future<bool> Function() action,
    required String successMessage,
    required String failureMessage,
  }) async {
    if (_actionInFlight) return;
    _actionInFlight = true;
    try {
      final ok = await action();
      if (!mounted) return;
      if (ok) {
        _showSnack(successMessage);
        await _initAndLoad();
      } else {
        _showSnack(failureMessage);
      }
    } finally {
      _actionInFlight = false;
    }
  }

  Future<void> _handleCancel(SpaceReservation res) async {
    final api = _api;
    if (api == null) {
      _showSnack('登录状态已失效，请返回重新登录');
      return;
    }

    final confirmed = await _confirm(
      title: '确认取消预约',
      content: '您确定要取消【${res.roomName}】(${res.date} ${res.timeRange}) 的预约吗？',
      confirmLabel: '确认取消',
      cancelLabel: '放弃',
    );
    if (!confirmed || !mounted) return;

    await _performReservationAction(
      action: () => api.cancelReservation(res.id),
      successMessage: '预约已成功取消',
      failureMessage: '取消预约失败，请稍后重试或在网页端操作',
    );
  }

  Future<void> _handleSignOut(SpaceReservation res) async {
    final api = _api;
    if (api == null || res.roomId.isEmpty) {
      _showSnack('当前预约缺少房间信息，请到网页端操作');
      return;
    }

    final confirmed = await _confirm(
      title: '确认签退',
      content: '确认对【${res.roomName}】执行签退并释放房间吗？',
      confirmLabel: '确认签退',
    );
    if (!confirmed || !mounted) return;

    await _performReservationAction(
      action: () => api.signOutReservation(roomId: res.roomId),
      successMessage: '签退成功，房间已释放',
      failureMessage: '签退失败，请重试或在门口设备刷卡',
    );
  }

  Future<void> _handleAfk(SpaceReservation res) async {
    final api = _api;
    if (api == null || res.roomId.isEmpty) {
      _showSnack('当前预约缺少房间信息，请到网页端操作');
      return;
    }

    final confirmed = await _confirm(
      title: '确认暂离',
      content: '使用中暂离最长 30 分钟。超过时间系统将自动释放房间，确定暂离吗？',
      confirmLabel: '确认暂离',
      // 「暂离」是警告级操作，不是普通确认：橙字才和「取消预约」区分得开
      confirmColor: context.palette.warning,
    );
    if (!confirmed || !mounted) return;

    await _performReservationAction(
      action: () => api.afkReservation(roomId: res.roomId),
      successMessage: '已登记暂离，请在 30 分钟内返回',
      failureMessage: '登记暂离失败，请稍后重试',
    );
  }

  Future<void> _openRoomDetail(SpaceRoom room) async {
    if (_api == null) return;
    var dateChanged = false;
    final goToReservations = await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => SpaceRoomDetailPage(
          room: room,
          initialDate: _selectedDate,
          api: _api!,
          // 详情页换了日期就跟着走：回列表时不该还是"11-15 的房间 + 11-16 的时段"
          onDateChanged: (date) {
            if (_isSameDay(date, _selectedDate)) return;
            setState(() => _selectedDate = date);
            dateChanged = true;
          },
          onReservationCompleted: () => _initAndLoad(),
        ),
      ),
    );
    if (!mounted) return;
    // 预约成功后弹窗里的「查看我的预约」：直接切到第二个 tab
    if (goToReservations == true) {
      DefaultTabController.of(context).animateTo(1);
      _loadCurrentReservations();
    }
    // 只在真的换过日期时重拉：切来切去不该每点一次都打三组请求
    if (dateChanged && mounted) {
      await _loadRooms(_selectedDate);
    }
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// 官方网页端入口（免密跳转）
  ///
  /// 网页端和 App 各自持有一套 CAS 会话：在网页里登录一次，很可能把 App
  /// 这边的 TGT 顶掉。所以出来之后必须重新校验一次，不能沿用网页打开前的状态。
  Future<void> _openWebBooking([SpaceRoom? room]) async {
    // 连点会叠出多个遮罩、多次 push，这里直接拦住
    if (_webBookingOpening) return;
    _webBookingOpening = true;
    try {
      final api = _api;
      final code = api == null
          ? null
          : await runWithBlockingProgress<String?>(
              context,
              '正在同步免密凭据...',
              () => api.acquireFreshAuthCode(
                redirectPath: room != null
                    ? '/mStudent/room'
                    : '/mStudent/index',
              ),
            );

      final dateStr = DateFmt.ymd(_selectedDate);
      // 授权码已解码，必须重新做百分号编码（含 '+'、'/'、'='）
      final webUrl = room != null
          ? SpaceWebUrl.room(roomId: room.id, date: dateStr, code: code)
          : SpaceWebUrl.index(code: code);

      final cookies =
          JwglAuth.instance.client?.jar.cookies ?? const <CasCookie>[];

      if (!mounted) return;
      await Navigator.of(context).push(
        appRoute<void>(
          (_) => SimpleWebPage(
            title: room != null ? '网页预约 · ${room.name}' : '图书馆空间预约',
            url: webUrl,
            cookies: cookies,
          ),
        ),
      );

      // 从网页回来后重新同步。
      //
      // 关键：网页端的登录很可能已经把服务端会话换掉了。本地这个 token 按
      // 签发时间算还在 2 小时有效期内，但服务端已经认不出来——继续用只会一直
      // 拿到 400。所以先作废 token，逼一次重新认证。
      if (!mounted) return;
      _api?.invalidateToken();
      await _initAndLoad();
    } finally {
      _webBookingOpening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(
          title: const Text('空间预约'),
          actions: <Widget>[
            IconButton(
              tooltip: '在官方网页端打开',
              icon: const Icon(Icons.open_in_browser_rounded, size: 20),
              onPressed: () => _openWebBooking(),
            ),
          ],
          bottom: TabBar(
            // 颜色来自 tabBarTheme；这里只保留「带图标 Tab」自己的字号与条宽
            indicatorWeight: 3,
            labelStyle: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: AppType.body,
            ),
            unselectedLabelStyle: const TextStyle(
              fontWeight: FontWeight.normal,
              fontSize: AppType.body,
            ),
            tabs: const <Widget>[
              Tab(
                icon: Icon(Icons.meeting_room_outlined, size: 20),
                text: '研修空间',
              ),
              Tab(
                icon: Icon(Icons.calendar_today_outlined, size: 20),
                text: '我的预约',
              ),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[_buildRoomsTab(), _buildReservationsTab()],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 1: 研讨间列表
  // =========================================================================

  Widget _buildRoomsTab() {
    final p = context.palette;
    final roomsError = _roomsError ?? _error;
    if (_loading && _rooms.isEmpty) {
      return Column(
        children: [
          _controlsBar,
          const Expanded(child: AsyncStateView(loading: true)),
        ],
      );
    }

    if (roomsError != null && _rooms.isEmpty) {
      return Column(
        children: [
          _controlsBar,
          Expanded(
            child: AsyncStateView(
              error: roomsError,
              onRetry: _initAndLoad,
              secondaryLabel: '在网页端打开',
              onSecondary: () => _openWebBooking(),
            ),
          ),
        ],
      );
    }

    final filtered = _filteredRooms;
    final availableCount = filtered.where((r) => r.isAvailable).length;

    return AppRefreshView(
      onRefresh: () => _initAndLoad(),
      child: AppScrollView(
        // 内容不满一屏时也要能下拉刷新
        physics: kAppListPhysics,
        slivers: <Widget>[
          // 两行选项栏（第1行选择日期与场馆，点开原地拉出抽屉；第2行筛选 单人间 / 1~4人 / 3~6人）
          SliverToBoxAdapter(child: _controlsBar),
          if (filtered.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: <Widget>[
                    Text(
                      '共 ${filtered.length} 间',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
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
                    if (_loading) const AppSpinner.tiny(),
                  ],
                ),
              ),
            ),
          if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: <Widget>[
                    Icon(
                      Icons.weekend_outlined,
                      color: p.textSecondary,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _selectedBuilding == '全部场馆'
                          ? '当前筛选条件下暂无研讨空间'
                          : '【$_selectedBuilding】暂无匹配研讨空间',
                      style: TextStyle(
                        color: p.textSecondary,
                        fontSize: AppType.body,
                      ),
                    ),
                    if (_selectedBuilding != '全部场馆' ||
                        _selectedCapacityFilter != '全部') ...<Widget>[
                      const SizedBox(height: 12),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _selectedBuilding = '全部场馆';
                            _selectedCapacityFilter = '全部';
                          });
                        },
                        child: const Text('重置筛选条件'),
                      ),
                    ],
                  ],
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              sliver: SliverList(
                delegate: SliverChildBuilderDelegate((ctx, i) {
                  final room = filtered[i];
                  return SpaceRoomCard(
                    room: room,
                    onTap: () => _openRoomDetail(room),
                  );
                }, childCount: filtered.length),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  /// 顶部控制条：日期 + 人数 + 场馆（见 [SpaceControlsBar]）。
  ///
  /// 这里只把页面状态翻译成组件参数：选中值、面板展开态、锚点 key、回调。
  Widget get _controlsBar => SpaceControlsBar(
    date: _selectedDate,
    onDateChanged: _changeDate,
    capacityLabel: _capacityLabel(_selectedCapacityFilter),
    capacityFiltered: _selectedCapacityFilter != SpaceRoomFilters.allCapacities,
    capacityOpen: _capacityMenuOpen,
    capacityAnchorKey: _capacityPillKey,
    onCapacityTap: _openCapacityMenu,
    buildingLabel:
        '${_buildingShortName(_selectedBuilding)} · '
        '${_countForBuilding(_selectedBuilding)} 间',
    buildingFiltered: _selectedBuilding != SpaceRoomFilters.allBuildings,
    buildingOpen: _buildingMenuOpen,
    buildingAnchorKey: _buildingPillKey,
    onBuildingTap: _openBuildingMenu,
  );

  static String _capacityLabel(String value) =>
      SpaceRoomFilters.capacityLabel(value);

  /// 场馆短名（下拉里一行放得下；面板里仍给全称 + 间数）
  String _buildingShortName(String b) => SpaceRoomFilters.buildingShortName(b);

  /// 场馆下拉：和首页「学院/类型」同一个锚点面板（`showFilterPanel`）。
  Future<void> _openBuildingMenu() async {
    setState(() => _buildingMenuOpen = true);
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _buildingPillKey,
      // 紧凑档 + 只露 4 行：这一页的场馆面板只有 5 项，用默认行高（44/54）+
      // 6 行高度会盖住大半个列表。这两个参数是本页自己的，其他页面的
      // 同类面板（首页学院、教室筛选…）完全不受影响。
      dense: true,
      // 面板宽度 = max(锚点宽, minWidth)：场馆 chip 里带着间数、名字又长，
      // 只跟锚点同宽的话「复兴路校区（12 间）」会被省略号吃掉
      minWidth: 220,
      items: <FilterOption>[
        for (final b in _availableBuildings)
          FilterOption(
            value: b,
            label: _buildingShortName(b),
            secondary: '${_countForBuilding(b)} 间',
            selected: b == _selectedBuilding,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _buildingMenuOpen = false);
    if (picked == null) return;
    setState(() => _selectedBuilding = picked);
  }

  /// 人数（容量档位）：和场馆一样走锚点面板，两个下拉现在是**同一行**、
  /// 同一个手势（点开面板选一个）。
  Future<void> _openCapacityMenu() async {
    const options = <String>['全部', '单人间', '1~4人', '3~6人'];
    setState(() => _capacityMenuOpen = true);
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _capacityPillKey,
      // 同样走紧凑档：4 行带副标题的面板从 224 降到 200
      dense: true,
      minWidth: 180,
      items: <FilterOption>[
        for (final opt in options)
          FilterOption(
            value: opt,
            label: _capacityLabel(opt),
            secondary: '${_countForCapacity(opt)} 间',
            selected: opt == _selectedCapacityFilter,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _capacityMenuOpen = false);
    if (picked == null) return;
    setState(() => _selectedCapacityFilter = picked);
  }

  // =========================================================================
  // TAB 2: 我的预约
  // =========================================================================

  Widget _buildReservationsTab() {
    final p = context.palette;
    // 切到这一页时列表可能是第一次挂载（此前在「研修空间」tab），
    // 帧末补一次"要不要翻页"的判断。
    _scheduleLoadMoreCheck();
    final reservationsError = _reservationsError ?? _historyError ?? _error;
    if ((_currentLoading || _historyLoading) && _reservations.isEmpty) {
      return const AsyncStateView(loading: true);
    }

    // 之前这个 tab 完全不看 _error：登录失败或断网时显示「当前没有预约记录」，
    // 等于告诉用户"你的预约没了"。
    if (reservationsError != null && _reservations.isEmpty) {
      return AsyncStateView(
        error: reservationsError,
        onRetry: _initAndLoad,
        secondaryLabel: '在网页端查看',
        onSecondary: () => _openWebBooking(),
        emptyIcon: Icons.event_busy_outlined,
      );
    }

    final filtered = _filteredReservations;
    final activeCount = _sortedReservations
        .where((r) => r.isUpcoming || r.isInProgress)
        .length;
    final pastCount = _sortedReservations
        .where((r) => r.isFinished || r.isCancelled)
        .length;

    return AppRefreshView(
      onRefresh: () => _initAndLoad(),
      child: Column(
        children: <Widget>[
          // 分类子标签：铺在页面底色上（原来是一条通栏白带 + 分隔线，
          // 和 TabBar 之间又形成一条"第二导航栏"）
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                _buildReservationFilterChip('全部 (${_reservations.length})', 0),
                _buildReservationFilterChip('进行中 ($activeCount)', 1),
                _buildReservationFilterChip('已结束 ($pastCount)', 2),
              ],
            ),
          ),
          // 刷新用顶部细条；翻页的状态在列表末尾（不再两处同时转）
          if (_currentLoading) const AppProgressBar(),
          if (_reservationsError != null)
            _reservationErrorBanner(
              '当前预约刷新失败：$_reservationsError',
              _loadCurrentReservations,
            ),
          if (_historyError != null)
            _reservationErrorBanner(
              '历史预约加载失败：$_historyError',
              () => _loadHistory(reset: _historyResetFailed),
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
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              Icon(
                                Icons.event_busy_outlined,
                                color: p.textSecondary,
                                size: 52,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _reservationFilterIndex == 1
                                    ? '当前没有进行中或待使用的预约'
                                    : _reservationFilterIndex == 2
                                    ? '当前没有历史预约记录'
                                    : '当前没有进行中或近期的预约记录',
                                style: TextStyle(
                                  color: p.textSecondary,
                                  fontSize: AppType.body,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: p.usstRed,
                                  foregroundColor: Colors.white,
                                ),
                                icon: const Icon(Icons.search, size: 16),
                                label: const Text('去挑选研修空间'),
                                onPressed: () {
                                  DefaultTabController.of(ctx).animateTo(0);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : NotificationListener<ScrollMetricsNotification>(
                    // 内容不满一屏时不会产生滚动事件，靠 metrics 变化补一次
                    onNotification: (notification) {
                      if (notification.depth == 0) _maybeLoadMoreHistory();
                      return false;
                    },
                    child: NotificationListener<ScrollNotification>(
                      onNotification: _handleReservationScroll,
                      child: AppScrollList(
                        key: const ValueKey('reservations-list'),
                        controller: _reservationsScroll,
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        physics: kAppListPhysics,
                        // 卡片之间有 12 的间距，列表别再插默认的 10——那会把
                        // 整列拉长、翻页触发器也跟着改位置
                        separator: const SizedBox.shrink(),
                        // 末尾多一项：翻页状态（加载中 / 已到底）
                        itemCount: filtered.length + 1,
                        itemBuilder: (ctx, i) {
                          if (i == filtered.length) {
                            return _reservationsFooter(filtered.length);
                          }
                          final res = filtered[i];
                          return SpaceReservationCard(
                            reservation: res,
                            onShowSignCode: () =>
                                showSpaceSignCodeDialog(context, res),
                            onSignOut: () => _handleSignOut(res),
                            onTap: () => showSpaceReservationActions(
                              context,
                              reservation: res,
                              onShowSignCode: () =>
                                  showSpaceSignCodeDialog(context, res),
                              onAfk: () => _handleAfk(res),
                              onSignOut: () => _handleSignOut(res),
                              onCancel: () => _handleCancel(res),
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

  /// 列表末尾的翻页状态。
  ///
  /// 原来是一个「加载更多历史预约」按钮：和列表的滚动是两套交互，而且每翻一页
  /// 都要点一次。现在滚到底自动加载，这里只负责告诉用户"在加载 / 到底了"。
  Widget _reservationsFooter(int loadedCount) {
    final p = context.palette;
    final Widget child;
    if (_historyError != null) {
      // 失败时顶部有横幅（带重试），列表底部不再重复一次
      child = const SizedBox(height: 8);
    } else if (_historyLoading) {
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
    } else if (!_hasMoreHistory && loadedCount > 0) {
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

  /// 刷新/分页失败的提示：和全站的提示块同一个组件（自带重试）
  Widget _reservationErrorBanner(String message, VoidCallback retry) => Padding(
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

  Widget _buildReservationFilterChip(String label, int index) {
    return AppChoiceChip(
      label: label,
      selected: _reservationFilterIndex == index,
      dense: true,
      pill: true,
      onTap: () => setState(() => _reservationFilterIndex = index),
    );
  }
}
