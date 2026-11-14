import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/app_toast.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/date_format.dart';
import '../data/jwc/space_booking_api.dart';
import '../data/jwc/space_web_url.dart';
import '../data/request_guard.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_overlays.dart';
import '../widgets/async_state.dart';
import '../widgets/blocking_progress.dart';
import 'simple_web_page.dart';
import 'space_room_detail_page.dart';

enum _ExpandedPanel { none, date, building }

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

  List<SpaceReservation> get _reservations {
    final unique = <String, SpaceReservation>{};
    for (final item in [..._currentReservations, ..._historyReservations]) {
      unique.putIfAbsent(item.id, () => item);
    }
    return unique.values.toList();
  }

  late DateTime _selectedDate;
  String _selectedBuilding = '全部场馆';
  String _selectedCapacityFilter = '全部'; // 全部, 单人间, 1~4人, 3~6人
  _ExpandedPanel _expandedPanel = _ExpandedPanel.none;
  int _reservationFilterIndex = 0; // 0: 全部, 1: 进行中, 2: 已结束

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
      }
    }
  }

  @override
  void dispose() {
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
      _expandedPanel = _ExpandedPanel.none;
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

  /// 房间容量分档。
  ///
  /// 原来三个分支的判定互相重叠：6 人间同时满足「1~4人」的
  /// `minNum <= 2 && maxNum <= 6` 和「3~6人」的 `maxNum >= 5 && minNum <= 6`，
  /// 同一间房会同时出现在两个筛选结果里。改成单一分档、以 maxNum 为准，
  /// 保证互斥，也让 chip 上的间数和列表对得上。
  String _capacityBucket(SpaceRoom r) {
    final isSingle =
        r.maxNum == 1 || r.name.contains('静音舱') || r.roomType.contains('单人');
    if (isSingle) return '单人间';
    if (r.maxNum >= 5) return '3~6人';
    return '1~4人';
  }

  bool _matchesBuilding(SpaceRoom r, String building) {
    if (building == '全部场馆' || building == '全部房间' || building == '全部') {
      return true;
    }
    return r.shortBuildingName == building ||
        r.buildingName.contains(building) ||
        r.name.contains(building);
  }

  bool _matchesCapacity(SpaceRoom r) {
    if (_selectedCapacityFilter == '全部') return true;
    return _capacityBucket(r) == _selectedCapacityFilter;
  }

  List<SpaceRoom> get _filteredRooms {
    return _rooms
        .where(
          (r) => _matchesBuilding(r, _selectedBuilding) && _matchesCapacity(r),
        )
        .toList();
  }

  List<String> get _availableBuildings {
    const canonicalOrder = <String>['全部场馆', '湛恩', '334号', '复兴', '1100号'];
    final present = <String>{'全部场馆'};
    for (final r in _rooms) {
      final s = r.shortBuildingName;
      if (s != '其他') {
        present.add(s);
      }
    }
    final result = <String>[];
    for (final b in canonicalOrder) {
      if (present.contains(b)) {
        result.add(b);
      }
    }
    for (final b in present) {
      if (!result.contains(b)) {
        result.add(b);
      }
    }
    return result;
  }

  int _countForBuilding(String b) {
    // 统计要同时应用容量筛选，否则选了「1~4人」后 chip 写着「全部场馆 (37间)」，
    // 下面却只列出十几间。
    return _rooms
        .where((r) => _matchesBuilding(r, b) && _matchesCapacity(r))
        .length;
  }

  int _countForCapacity(String capacity) {
    // 与场馆 chip 同理：容量 chip 上的间数要跟着已选场馆变，不然数字和列表对不上。
    return _rooms
        .where(
          (r) =>
              _matchesBuilding(r, _selectedBuilding) &&
              (capacity == '全部' || _capacityBucket(r) == capacity),
        )
        .length;
  }

  List<SpaceReservation> get _filteredReservations {
    final list = _sortedReservations;
    if (_reservationFilterIndex == 1) {
      // 进行中（待使用或使用中）
      return list.where((r) => r.isUpcoming || r.isInProgress).toList();
    } else if (_reservationFilterIndex == 2) {
      // 已结束（已完成或已取消）
      return list.where((r) => r.isFinished || r.isCancelled).toList();
    }
    return list;
  }

  /// 预约列表排序：使用中 → 待使用（按时间正序）→ 已结束（按时间倒序）。
  ///
  /// 服务端返回的是「当前预约 + 历史分页」两段拼接的结果，顺序并不稳定；
  /// 不排序时刚取消的旧预约可能排在最前面，用户要翻半天才能找到马上要用的。
  /// 日期/时间都是补零的 `YYYY-MM-DD`、`HH:mm`，字符串比较即时间顺序。
  List<SpaceReservation> get _sortedReservations {
    int rank(SpaceReservation r) {
      if (r.isInProgress) return 0;
      if (r.isUpcoming) return 1;
      return 2;
    }

    final list = List<SpaceReservation>.of(_reservations);
    list.sort((a, b) {
      final rankDiff = rank(a).compareTo(rank(b));
      if (rankDiff != 0) return rankDiff;
      final keyA = '${a.date} ${a.beginTime}';
      final keyB = '${b.date} ${b.beginTime}';
      // 进行中/待使用：越早越靠前；历史：越新越靠前
      return rank(a) == 2 ? keyB.compareTo(keyA) : keyA.compareTo(keyB);
    });
    return list;
  }

  /// 统一的二次确认弹窗
  Future<bool> _confirm({
    required String title,
    required String content,
    required String confirmLabel,
    String cancelLabel = '取消',
    Color confirmColor = AppColors.usstRed,
  }) async {
    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: title,
        message: content,
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: cancelLabel, result: false),
          AppAlertAction<bool>(label: confirmLabel, result: true),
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
      confirmColor: AppColors.warning,
    );
    if (!confirmed || !mounted) return;

    await _performReservationAction(
      action: () => api.afkReservation(roomId: res.roomId),
      successMessage: '已登记暂离，请在 30 分钟内返回',
      failureMessage: '登记暂离失败，请稍后重试',
    );
  }

  void _showSignCodeDialog(SpaceReservation res) {
    showAppDialog<void>(
      context: context,
      builder: (_) => AppAlertDialog<void>(
        titleWidget: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.qr_code_2_rounded, color: AppColors.usstRed, size: 24),
            SizedBox(width: 8),
            Text(
              '签到凭证与核验码',
              style: TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        width: 300,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              res.roomName,
              style: const TextStyle(
                fontSize: AppType.callout,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${res.date} ${res.timeRange}',
              style: const TextStyle(
                fontSize: AppType.footnote,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppColors.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                children: <Widget>[
                  const Text(
                    '签到核销码',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    res.qrCode.isNotEmpty ? res.qrCode : '可在研讨室门口刷校园卡直接签到',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: res.qrCode.isNotEmpty
                          ? AppType.title2
                          : AppType.subhead,
                      fontWeight: FontWeight.bold,
                      letterSpacing: res.qrCode.isNotEmpty ? 2.5 : 0,
                      color: AppColors.usstRed,
                    ),
                  ),
                ],
              ),
            ),
            if (res.qrCode.isNotEmpty) ...<Widget>[
              const SizedBox(height: 10),
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 14),
                label: const Text(
                  '复制核销码',
                  style: TextStyle(fontSize: AppType.footnote),
                ),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: res.qrCode));
                  AppToast.show(context, '已复制签到核销码');
                },
              ),
            ],
            const SizedBox(height: 8),
            const Text(
              '提示：到达研修室门口平板时，输入此核验码或直接刷实体校园卡即可完成快速签到。',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: AppColors.textSecondary,
                height: 1.3,
              ),
            ),
          ],
        ),
        actions: const <AppAlertAction<void>>[
          AppAlertAction<void>(label: '关闭'),
        ],
      ),
    );
  }

  void _openRoomDetail(SpaceRoom room) {
    if (_api == null) return;
    Navigator.of(context).push(
      appRoute<void>(
        (_) => SpaceRoomDetailPage(
          room: room,
          initialDate: _selectedDate,
          api: _api!,
          onReservationCompleted: () => _initAndLoad(),
        ),
      ),
    );
  }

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
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          title: const Text('空间预约'),
          actions: <Widget>[
            IconButton(
              tooltip: '在官方网页端打开',
              icon: const Icon(Icons.open_in_browser_rounded, size: 22),
              onPressed: () => _openWebBooking(),
            ),
          ],
          bottom: const TabBar(
            labelColor: AppColors.usstRed,
            unselectedLabelColor: AppColors.textSecondary,
            indicatorColor: AppColors.usstRed,
            indicatorWeight: 3,
            labelStyle: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: AppType.body,
            ),
            unselectedLabelStyle: TextStyle(
              fontWeight: FontWeight.normal,
              fontSize: AppType.body,
            ),
            tabs: <Widget>[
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
    final roomsError = _roomsError ?? _error;
    if (_loading && _rooms.isEmpty) {
      return Column(
        children: [
          _buildControlsBar(),
          const Expanded(child: AsyncStateView(loading: true)),
        ],
      );
    }

    if (roomsError != null && _rooms.isEmpty) {
      return Column(
        children: [
          _buildControlsBar(),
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
      child: CustomScrollView(
        // 内容不满一屏时也要能下拉刷新
        physics: kAppListPhysics,
        slivers: <Widget>[
          // 两行选项栏（第1行选择日期与场馆，点开原地拉出抽屉；第2行筛选 单人间 / 1~4人 / 3~6人）
          SliverToBoxAdapter(child: _buildControlsBar()),
          if (filtered.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Row(
                  children: <Widget>[
                    Text(
                      '共 ${filtered.length} 间',
                      style: const TextStyle(
                        fontSize: AppType.footnote,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '可预约 $availableCount 间',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600,
                        color: availableCount > 0
                            ? AppColors.successText
                            : AppColors.textSecondary,
                      ),
                    ),
                    const Spacer(),
                    if (_loading)
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.8,
                          color: AppColors.usstRed,
                        ),
                      ),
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
                    const Icon(
                      Icons.weekend_outlined,
                      color: AppColors.textSecondary,
                      size: 48,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _selectedBuilding == '全部场馆'
                          ? '当前筛选条件下暂无研讨空间'
                          : '【$_selectedBuilding】暂无匹配研讨空间',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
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
                delegate: SliverChildBuilderDelegate(
                  (ctx, i) => _buildRoomCard(filtered[i]),
                  childCount: filtered.length,
                ),
              ),
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  /// 两行选项栏：第一行左边日期、右边场馆（点开后原地拉出一栏）；第二行容量筛选
  Widget _buildControlsBar() {
    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // 第一行：左边选择日期，右边选择场馆
          Row(
            children: <Widget>[
              // 左边：选择日期
              Expanded(
                child: _buildSelectorButton(
                  icon: Icons.calendar_today_rounded,
                  label: _dateDisplayLabel(_selectedDate),
                  isExpanded: _expandedPanel == _ExpandedPanel.date,
                  onTap: () {
                    setState(() {
                      _expandedPanel = _expandedPanel == _ExpandedPanel.date
                          ? _ExpandedPanel.none
                          : _ExpandedPanel.date;
                    });
                  },
                ),
              ),
              const SizedBox(width: 10),
              // 右边：选择场馆
              Expanded(
                child: _buildSelectorButton(
                  icon: Icons.apartment_rounded,
                  label: _selectedBuilding,
                  isExpanded: _expandedPanel == _ExpandedPanel.building,
                  onTap: () {
                    setState(() {
                      _expandedPanel = _expandedPanel == _ExpandedPanel.building
                          ? _ExpandedPanel.none
                          : _ExpandedPanel.building;
                    });
                  },
                ),
              ),
            ],
          ),

          // 原地拉出的展开抽屉
          AnimatedSize(
            duration: AppMotion.of(context, AppMotion.base),
            curve: AppMotion.standard,
            child: _expandedPanel == _ExpandedPanel.none
                ? const SizedBox.shrink()
                : _buildExpandedDrawer(),
          ),

          const SizedBox(height: 10),

          // 第二行：筛选 单人间 1~4人 3~6人
          _buildCapacityFilterRow(),
        ],
      ),
    );
  }

  /// 选择器按钮（日期 / 场馆）
  Widget _buildSelectorButton({
    required IconData icon,
    required String label,
    required bool isExpanded,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: isExpanded ? AppColors.redTintBg : AppColors.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(
            color: isExpanded ? AppColors.usstRed : AppColors.border,
            width: isExpanded ? 1.2 : 0.8,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(
              icon,
              size: 15,
              color: isExpanded ? AppColors.usstRed : AppColors.textSecondary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: isExpanded ? FontWeight.bold : FontWeight.w600,
                  color: isExpanded ? AppColors.usstRed : AppColors.textPrimary,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Icon(
              isExpanded
                  ? Icons.arrow_drop_up_rounded
                  : Icons.arrow_drop_down_rounded,
              size: 22,
              color: isExpanded ? AppColors.usstRed : AppColors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }

  /// 原地展开的抽屉面板
  Widget _buildExpandedDrawer() {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: _expandedPanel == _ExpandedPanel.date
          ? _buildDateDrawerContent()
          : _buildBuildingDrawerContent(),
    );
  }

  /// 日期展开面板内容
  Widget _buildDateDrawerContent() {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dates = <DateTime>[
      today,
      today.add(const Duration(days: 1)),
      today.add(const Duration(days: 2)),
    ];
    const labels = <String>['今天', '明天', '后天'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (int i = 0; i < dates.length; i++)
              _buildDrawerOptionChip(
                label: '${labels[i]} ${DateFmt.md(dates[i])}',
                isSelected: _isSameDay(_selectedDate, dates[i]),
                onTap: () {
                  setState(() => _expandedPanel = _ExpandedPanel.none);
                  if (!_isSameDay(_selectedDate, dates[i])) {
                    _changeDate(dates[i]);
                  }
                },
              ),
            // 日历允许挑 14 天内，选了第 4 天以后时补一个「已选」chip，
            // 否则三个快捷项都不高亮，用户看不出当前看的是哪天。
            if (!dates.any((d) => _isSameDay(_selectedDate, d)))
              _buildDrawerOptionChip(
                label:
                    '已选 ${DateFmt.md(_selectedDate)} ${_weekdayLabel(_selectedDate)}',
                isSelected: true,
                onTap: () =>
                    setState(() => _expandedPanel = _ExpandedPanel.none),
              ),
          ],
        ),
        const SizedBox(height: 8),
        InkWell(
          onTap: () async {
            setState(() => _expandedPanel = _ExpandedPanel.none);
            final picked = await showDatePicker(
              context: context,
              initialDate: _selectedDate,
              firstDate: today,
              lastDate: today.add(const Duration(days: 14)),
              builder: (ctx, child) {
                return Theme(
                  data: Theme.of(ctx).copyWith(
                    colorScheme: const ColorScheme.light(
                      primary: AppColors.usstRed,
                      onPrimary: Colors.white,
                      onSurface: AppColors.textPrimary,
                    ),
                  ),
                  child: child!,
                );
              },
            );
            if (picked != null) {
              _changeDate(picked);
            }
          },
          borderRadius: BorderRadius.circular(AppRadius.sm),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 10),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: AppColors.borderStrong, width: 0.7),
            ),
            child: const Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  Icons.edit_calendar_rounded,
                  size: 14,
                  color: AppColors.usstRed,
                ),
                SizedBox(width: 6),
                Text(
                  '在日历中挑选未来 14 天内的日期',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w500,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _weekdayLabel(DateTime dt) {
    const weekdays = <String>['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    return weekdays[dt.weekday - 1];
  }

  /// 场馆展开面板内容
  Widget _buildBuildingDrawerContent() {
    final buildings = _availableBuildings;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: buildings.map((b) {
        final isSelected = b == _selectedBuilding;
        final count = _countForBuilding(b);
        String displayName = b;
        if (b == '湛恩') {
          displayName = '湛恩 ($count间)';
        } else if (b == '334号') {
          displayName = '334号南校区 ($count间)';
        } else if (b == '复兴') {
          displayName = '复兴路校区 ($count间)';
        } else if (b == '1100号') {
          displayName = '1100号校区 ($count间)';
        } else if (b == '全部场馆') {
          displayName = '全部场馆 ($count间)';
        } else {
          displayName = '$b ($count间)';
        }

        return _buildDrawerOptionChip(
          label: displayName,
          isSelected: isSelected,
          onTap: () {
            setState(() {
              _selectedBuilding = b;
              _expandedPanel = _ExpandedPanel.none;
            });
          },
        );
      }).toList(),
    );
  }

  /// 原地展开抽屉选项 Chip
  Widget _buildDrawerOptionChip({
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.dangerBg : Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(
            color: isSelected ? AppColors.usstRed : AppColors.borderStrong,
            width: isSelected ? 1.2 : 0.7,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppType.footnote,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? AppColors.usstRed : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  /// 第二行容量筛选选项条（带当前场馆下的间数）
  Widget _buildCapacityFilterRow() {
    const options = <String>['全部', '单人间', '1~4人', '3~6人'];
    return Row(
      children: options.map((opt) {
        final isSelected = _selectedCapacityFilter == opt;
        final count = _countForCapacity(opt);
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: InkWell(
              onTap: () {
                setState(() {
                  _selectedCapacityFilter = opt;
                });
              },
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Container(
                height: 34,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.dangerBg
                      : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  border: Border.all(
                    color: isSelected ? AppColors.usstRed : Colors.transparent,
                    width: 1,
                  ),
                ),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$opt ($count)',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.w500,
                      color: isSelected
                          ? AppColors.usstRed
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  /// 日期显示文本格式化（今天 MM-dd / 明天 MM-dd / 后天 MM-dd / MM-dd 周X）
  String _dateDisplayLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(dt.year, dt.month, dt.day);
    final diff = target.difference(today).inDays;

    final md = DateFmt.md(dt);

    if (diff == 0) {
      return '今天 $md';
    } else if (diff == 1) {
      return '明天 $md';
    } else if (diff == 2) {
      return '后天 $md';
    } else {
      return '$md ${_weekdayLabel(dt)}';
    }
  }

  Widget _buildRoomCard(SpaceRoom room) {
    Color badgeBg;
    Color badgeText;
    if (room.isAvailable) {
      badgeBg = AppColors.successBg;
      badgeText = AppColors.successText;
    } else if (room.status == 2 || room.status == 1) {
      badgeBg = AppColors.surfaceMuted;
      badgeText = AppColors.textSecondary;
    } else {
      badgeBg = AppColors.warningBg;
      badgeText = AppColors.warningText;
    }

    final devList = room.deviceList;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () => _openRoomDetail(room),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                // 左侧主要信息
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // 第一行：房间名称与状态
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              room.name,
                              style: const TextStyle(
                                fontSize: AppType.callout,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: badgeBg,
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                            ),
                            child: Text(
                              room.statusDesc,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                fontWeight: FontWeight.bold,
                                color: badgeText,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // 第二行：位置与容量
                      Row(
                        children: <Widget>[
                          if (room.locationDesc.isNotEmpty) ...<Widget>[
                            const Icon(
                              Icons.place_outlined,
                              size: 13.5,
                              color: AppColors.textSecondary,
                            ),
                            const SizedBox(width: 2.5),
                            Text(
                              room.locationDesc,
                              style: const TextStyle(
                                fontSize: AppType.footnote,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          const Icon(
                            Icons.people_outline,
                            size: 13.5,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 2.5),
                          Text(
                            room.capacityDesc,
                            style: const TextStyle(
                              fontSize: AppType.footnote,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (room.roomType.isNotEmpty) ...<Widget>[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceMuted,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.micro,
                                ),
                              ),
                              child: Text(
                                room.roomType,
                                style: const TextStyle(
                                  fontSize: AppType.caption2,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 6),
                      // 第三行：开放时段与空闲时长
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.access_time_outlined,
                            size: 13.5,
                            color: AppColors.textSecondary,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${room.openStartTime} - ${room.openEndTime}',
                            style: const TextStyle(
                              fontSize: AppType.caption1,
                              color: AppColors.textSecondary,
                            ),
                          ),
                          if (room.isAvailable &&
                              room.spaceTime > 0) ...<Widget>[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.successFaint,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.micro,
                                ),
                                border: Border.all(
                                  color: AppColors.successBorderSoft,
                                  width: 0.6,
                                ),
                              ),
                              child: Text(
                                room.freeTimeDesc,
                                style: const TextStyle(
                                  fontSize: AppType.caption2,
                                  color: AppColors.successText,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                          if (room.verify == 1) ...<Widget>[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.warningBg,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.micro,
                                ),
                              ),
                              child: const Text(
                                '须审核',
                                style: TextStyle(
                                  fontSize: AppType.caption2,
                                  color: AppColors.warningText,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (devList.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: devList.take(3).map((d) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.micro,
                                ),
                                border: Border.all(
                                  color: AppColors.border,
                                  width: 0.5,
                                ),
                              ),
                              child: Text(
                                d,
                                style: const TextStyle(
                                  fontSize: AppType.caption2,
                                  color: AppColors.textSecondary,
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                // 右侧箭头指示符
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 22,
                  color: AppColors.borderStrong,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 2: 我的预约
  // =========================================================================

  Widget _buildReservationsTab() {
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
          // 分类子标签
          Container(
            color: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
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
          const Divider(height: 1, thickness: 0.6, color: AppColors.divider),
          if (_currentLoading || _historyLoading)
            const LinearProgressIndicator(minHeight: 2),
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
                              const Icon(
                                Icons.event_busy_outlined,
                                color: AppColors.textSecondary,
                                size: 52,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _reservationFilterIndex == 1
                                    ? '当前没有进行中或待使用的预约'
                                    : _reservationFilterIndex == 2
                                    ? '当前没有历史预约记录'
                                    : '当前没有进行中或近期的预约记录',
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: AppType.body,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.usstRed,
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
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    physics: kAppListPhysics,
                    itemCount: filtered.length,
                    itemBuilder: (ctx, i) => _buildReservationCard(filtered[i]),
                  ),
          ),
          if (_hasMoreHistory && _historyError == null)
            TextButton.icon(
              key: const ValueKey('load-more-reservations'),
              onPressed: _historyLoading ? null : () => _loadHistory(),
              icon: const Icon(Icons.expand_more),
              label: Text(_historyLoading ? '正在加载历史预约…' : '加载更多历史预约'),
            ),
        ],
      ),
    );
  }

  Widget _reservationErrorBanner(String message, VoidCallback retry) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            message,
            style: const TextStyle(fontSize: AppType.footnote),
          ),
        ),
        TextButton(onPressed: retry, child: const Text('重试')),
      ],
    ),
  );

  Widget _buildReservationFilterChip(String label, int index) {
    final isSelected = _reservationFilterIndex == index;
    return InkWell(
      onTap: () => setState(() => _reservationFilterIndex = index),
      borderRadius: BorderRadius.circular(AppRadius.xxl),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.dangerBg : AppColors.surfaceMuted,
          borderRadius: BorderRadius.circular(AppRadius.xxl),
          border: Border.all(
            color: isSelected ? AppColors.usstRed : Colors.transparent,
            width: 0.8,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: AppType.footnote,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? AppColors.usstRed : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }

  Widget _buildReservationCard(SpaceReservation res) {
    Color badgeBg;
    Color badgeText;
    switch (res.status) {
      case 0:
        badgeBg = AppColors.warningBg;
        badgeText = AppColors.warningText;
        break;
      case 1:
        badgeBg = AppColors.successBg;
        badgeText = AppColors.successText;
        break;
      case 2:
        badgeBg = AppColors.surfaceMuted;
        badgeText = AppColors.textSecondary;
        break;
      default:
        badgeBg = AppColors.dangerBg;
        badgeText = AppColors.danger;
    }

    final canShowTicket = res.isUpcoming || res.isInProgress;
    final hasSignRecord =
        res.signInTime.isNotEmpty || res.signOutTime.isNotEmpty;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: AppColors.border, width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 房间名与状态徽章
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  res.roomName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              if (!res.isLeader) ...<Widget>[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceMuted,
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                  ),
                  child: const Text(
                    '同行成员',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
                child: Text(
                  res.statusDesc,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    fontWeight: FontWeight.bold,
                    color: badgeText,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 日期与时段
          Row(
            children: <Widget>[
              const Icon(
                Icons.date_range_outlined,
                size: 14,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                res.date,
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              const Icon(
                Icons.access_time_outlined,
                size: 14,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 4),
              Text(
                res.timeRange,
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  color: AppColors.textPrimary,
                ),
              ),
            ],
          ),
          // 签到窗口只对「还没结束」的预约有意义；已完成的预约再提示签到
          // 只会让历史记录看起来像待办。
          if (canShowTicket &&
              res.minSignTime.isNotEmpty &&
              res.maxSignTime.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.pin_outlined,
                  size: 14,
                  color: AppColors.warning,
                ),
                const SizedBox(width: 4),
                Text(
                  '签到窗口：${res.minSignTime} - ${res.maxSignTime}',
                  style: const TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.warningText,
                  ),
                ),
              ],
            ),
          ],
          if (hasSignRecord) ...<Widget>[
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                const Icon(
                  Icons.how_to_reg_outlined,
                  size: 14,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    <String>[
                      if (res.signInTime.isNotEmpty) '签到 ${res.signInTime}',
                      if (res.signOutTime.isNotEmpty) '签退 ${res.signOutTime}',
                    ].join(' · '),
                    style: const TextStyle(
                      fontSize: AppType.caption1,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (res.dictName.isNotEmpty || res.remark.isNotEmpty) ...<Widget>[
            const SizedBox(height: 6),
            Text(
              '用途：${res.dictName.isNotEmpty ? res.dictName : '自习研习'}${res.remark.isNotEmpty ? ' (${res.remark})' : ''}',
              style: const TextStyle(
                fontSize: AppType.caption1,
                color: AppColors.textSecondary,
              ),
            ),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1, thickness: 0.6, color: AppColors.divider),
          const SizedBox(height: 10),
          // 操作按钮用 Wrap：窄屏 + 三个按钮时 Row 会直接溢出。
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              // 查看签到码（只对进行中/待使用的预约有意义）
              if (canShowTicket)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.textPrimary,
                    side: const BorderSide(color: AppColors.borderStrong),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  icon: const Icon(Icons.qr_code, size: 14),
                  label: const Text(
                    '签到凭证',
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                  onPressed: () => _showSignCodeDialog(res),
                ),
              // 使用中：暂离
              if (res.canAfk)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.warning,
                    side: const BorderSide(color: AppColors.warning),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                  ),
                  icon: const Icon(Icons.pause_circle_outline, size: 14),
                  label: const Text(
                    '暂离',
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                  onPressed: () => _handleAfk(res),
                ),
              // 使用中：签退
              if (res.canSignOut)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.success,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    elevation: 0,
                  ),
                  icon: const Icon(Icons.logout, size: 14),
                  label: const Text(
                    '立即签退',
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                  onPressed: () => _handleSignOut(res),
                ),
              // 待使用：取消预约
              if (res.canCancel)
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.usstRed,
                    side: const BorderSide(color: AppColors.usstRed),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                  ),
                  onPressed: () => _handleCancel(res),
                  child: const Text(
                    '取消预约',
                    style: TextStyle(fontSize: AppType.footnote),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
