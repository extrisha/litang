import 'package:flutter/material.dart';

import '../../widgets/app_scroll_list.dart';

import '../../widgets/app_alert.dart';
import '../../widgets/app_toast.dart';
import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/date_format.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../data/jwc/space_booking_rules.dart';
import '../../data/jwc/space_web_url.dart';
import '../../data/request_guard.dart';
import '../../widgets/app_motion.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/space_date_bar.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/filter_panel.dart';
import '../../widgets/blocking_progress.dart';
import '../simple_web_page.dart';
import 'widgets/space_room_cards.dart';
import 'widgets/space_slot_grid.dart';
import 'space_booking_form_page.dart';

/// 研讨间详情与时段查看/预约内页
class SpaceRoomDetailPage extends StatefulWidget {
  const SpaceRoomDetailPage({
    super.key,
    required this.room,
    required this.initialDate,
    required this.api,
    this.onReservationCompleted,
    this.onDateChanged,
  });

  final SpaceRoom room;
  final DateTime initialDate;
  final SpaceBookingApi api;
  final VoidCallback? onReservationCompleted;

  /// 在这一页换了日期时通知列表页，保证两页看的是同一天
  /// （之前详情页切到 11-16、返回后列表还停在 11-15）
  final ValueChanged<DateTime>? onDateChanged;

  @override
  State<SpaceRoomDetailPage> createState() => _SpaceRoomDetailPageState();
}

class _SpaceRoomDetailPageState extends State<SpaceRoomDetailPage> {
  late DateTime _selectedDate;
  bool _loading = false;
  String? _error;
  SpaceRoomDetail? _detail;
  List<SpacePurpose> _purposes = const <SpacePurpose>[];

  /// [_detail] 对应的是哪一天（YYYY-MM-DD）。
  /// 用来区分「切换日期」和「刷新同一天」——前者要重置选中时段，后者不该清掉用户的选择。
  String? _detailDate;

  /// 当前日期的整点时段（来自 `SpaceRoomDetail.hourSlots`，模型层已缓存）。
  List<SpaceHourSlot> _hourSlots = const <SpaceHourSlot>[];

  /// 时段表位置：底部「去选时段」用它把用户滚到时段表。
  final GlobalKey _slotsKey = GlobalKey();

  /// 详情请求代次。切日期时会有多个请求同时在飞，先发的可能后到，
  /// 只允许「最新一次」的结果落到界面上，否则会出现「选中后天、显示明天」。
  final RequestGuard _detailGuard = RequestGuard();

  // 选中的时段
  String? _selectedStartTime;
  String? _selectedEndTime;

  /// 预约草稿：用途、同行成员、联系电话、备注都在这里。
  ///
  /// 表单页只是"编辑这份草稿"，所以从表单返回时段表再进去，填过的内容还在。
  final SpaceBookingDraft _draft = SpaceBookingDraft();

  /// 当前用途：**在选时段之前**就定下来，网格才知道"该用途最多几小时"
  SpacePurpose? get _selectedPurpose => _draft.purpose;
  set _selectedPurpose(SpacePurpose? value) => _draft.purpose = value;

  /// 「用途」面板的锚点
  final GlobalKey _purposePillKey = GlobalKey();

  /// 网页端入口是否正在打开（防止连点叠出多个遮罩/页面）
  bool _webBookingOpening = false;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate;
    // 手机号先用登录档案里的，表单里可以改（草稿持有，跨页面往返不丢）
    _draft.mobileCtrl.text = widget.api.userProfile?.mobile ?? '';
    _loadDetail();
    _loadPurposes();
  }

  @override
  void dispose() {
    _draft.dispose();
    super.dispose();
  }

  Future<void> _loadPurposes() async {
    try {
      final pList = await widget.api.fetchPurposes();
      if (mounted) {
        setState(() {
          _purposes = pList;
          // 默认挑"限制最宽松"的用途：选时段之前就得知道用途的时长上限，
          // 否则用户按 3 小时选完、进表单才被告知该用途最长 2 小时。
          _selectedPurpose ??= pList.isEmpty
              ? null
              : pList.reduce((a, b) => a.maxTime >= b.maxTime ? a : b);
        });
      }
    } catch (e) {
      // 用途字典拉不到时不阻塞页面，但也不该完全无声：
      // 抽屉里会提示「将按系统默认用途提交」，避免静默用错 dictId。
      debugPrint('[space] 拉取预约用途失败: $e');
    }
  }

  Future<void> _loadDetail() async {
    final requestId = _detailGuard.begin();
    setState(() {
      _loading = true;
      _error = null;
    });

    final dateStr = DateFmt.ymd(_selectedDate);
    try {
      // fetchRoomReservationDetail 失败时会抛（不再吞成 null），
      // 所以「登录失败 / 网络失败」和「当天确实没有时段」能区分开。
      final detail = await widget.api.fetchRoomReservationDetail(
        roomId: widget.room.id,
        date: dateStr,
      );

      // 晚到的旧响应必须丢掉，不能覆盖当前选中日期的数据
      if (!mounted || !_detailGuard.isCurrent(requestId)) return;

      if (detail == null) {
        setState(() {
          _detail = null;
          _detailDate = null;
          _hourSlots = const <SpaceHourSlot>[];
          _selectedStartTime = null;
          _selectedEndTime = null;
          _error = '未取到该空间 $dateStr 的时段数据，请点重试';
          _loading = false;
        });
        return;
      }

      final dateChanged = _detailDate != dateStr;
      setState(() {
        _detail = detail;
        _detailDate = dateStr;
        _hourSlots = detail.hourSlots;
        _loading = false;
        // 默认不选中任何时段：用户点哪个整点就选哪个，再点一次取消。
        // 刷新同一天时保留仍然有效的选择，被占掉/过时了才清空。
        final current = _selection;
        if (dateChanged ||
            (current != null &&
                !_isRangeFree(current.startHour, current.endHour))) {
          _selectedStartTime = null;
          _selectedEndTime = null;
        }
      });
    } catch (e) {
      if (!mounted || !_detailGuard.isCurrent(requestId)) return;
      setState(() {
        _detail = null;
        _detailDate = null;
        _hourSlots = const <SpaceHourSlot>[];
        _selectedStartTime = null;
        _selectedEndTime = null;
        _error = e is SpaceBookingException
            ? e.message
            : '获取房间时段详情失败，请检查网络或登录 WebVPN 后重试';
        _loading = false;
      });
    }
  }

  /// 当前选中的区间；未选或数据不完整时返回 null。
  SpaceSlotSelection? get _selection {
    final start = _selectedStartTime;
    final end = _selectedEndTime;
    if (start == null || end == null) return null;
    final startH = int.tryParse(start.split(':').first);
    final endH = int.tryParse(end.split(':').first);
    if (startH == null || endH == null || endH <= startH) return null;
    return SpaceSlotSelection(startHour: startH, endHour: endH);
  }

  /// 当天实际生效的房间数据：详情接口返回的比列表快照更新。
  SpaceRoom get _room => _detail?.room ?? widget.room;

  int get _openEndHour =>
      int.tryParse(_room.openEndTime.split(':').first) ?? 21;

  void _applySelection(SpaceSlotSelection? selection) {
    setState(() {
      _selectedStartTime = selection?.startLabel;
      _selectedEndTime = selection?.endLabel;
    });
  }

  /// 区间内每个整点都能约（存在、未被占、未过时、未超出闭馆时间）。
  bool _isRangeFree(int startHour, int endHour) {
    if (endHour <= startHour || endHour > _openEndHour) return false;
    for (var h = startHour; h < endHour; h++) {
      SpaceHourSlot? found;
      for (final slot in _hourSlots) {
        if (slot.startHour == SpaceSlotSelection.labelOf(h)) {
          found = slot;
          break;
        }
      }
      if (found == null || found.isOccupied || found.isPastFor(_selectedDate)) {
        return false;
      }
    }
    return true;
  }

  /// 当前日期是否还有至少一个「满足最短时长」的可约起点。
  bool get _hasBookableSlot {
    final minH = SpaceBookingRules.minHoursFromMinutes(
      _room.reservationMinTime,
    );
    for (final slot in _hourSlots) {
      if (slot.isOccupied || slot.isPastFor(_selectedDate)) continue;
      final h = int.tryParse(slot.startHour.split(':').first);
      if (h == null) continue;
      if (_isRangeFree(h, h + minH)) return true;
    }
    return false;
  }

  int get _freeHourCount => _hourSlots
      .where((s) => !s.isOccupied && !s.isPastFor(_selectedDate))
      .length;

  /// 房间状态以「当天真实时段」为准。
  ///
  /// 详情接口返回的房间对象里没有 `spaceTime`（被解析成 0），直接读
  /// `statusDesc` 会永远显示「已约满」——这就是右上角那个莫名其妙的状态。
  ({String text, Color bg, Color fg}) _statusStyle(SpaceRoom room) {
    final p = context.palette;
    if (room.status == 1) {
      return (text: '已禁用', bg: p.surfaceMuted, fg: p.textSecondary);
    }
    if (room.status == 2) {
      return (text: '维护中', bg: p.surfaceMuted, fg: p.textSecondary);
    }
    if (_loading) {
      return (text: '加载中', bg: p.surfaceMuted, fg: p.textSecondary);
    }
    if (_detail == null) {
      return (text: '数据未取到', bg: p.surfaceMuted, fg: p.textSecondary);
    }
    if (_hasBookableSlot) {
      return (text: '可预约', bg: p.successBg, fg: p.successText);
    }
    return (text: '当天无可约时段', bg: p.warningBg, fg: p.warningText);
  }

  /// 点击一个整点：选中 / 延长 / 再点开始时段取消。
  void _onTapHourSlot(SpaceHourSlot slot) {
    if (slot.isOccupied || slot.isPastFor(_selectedDate)) return;

    final hour = int.tryParse(slot.startHour.split(':').first);
    if (hour == null) return;

    final room = _room;
    final result = SpaceSlotSelection.tap(
      current: _selection,
      tappedHour: hour,
      openEndHour: _openEndHour,
      minDurationHours: SpaceBookingRules.minHoursFromMinutes(
        room.reservationMinTime,
      ),
      // 上限取「房间允许」和「用途允许」的交集：用途在网格上方已经选好，
      // 这里就能拦住，而不是等提交表单时再报"请返回重选时段"。
      maxDurationHours: _effectiveMaxHours(
        SpaceBookingRules.maxHoursFromMinutes(room.reservationMaxTime),
      ),
      isRangeFree: _isRangeFree,
    );

    if (result.error != null) {
      AppToast.show(context, result.error!);
      return;
    }

    _applySelection(result.selection);
  }

  /// 把页面滚动到时段表（底部「去选时段」用）。
  void _scrollToSlots() {
    final ctx = _slotsKey.currentContext;
    if (ctx == null) return;
    Scrollable.ensureVisible(
      ctx,
      duration: AppMotion.of(context, AppMotion.base),
      curve: AppMotion.standard,
      alignment: 0.05,
    );
  }

  /// 当前用途允许的最长小时数；null = 不限。
  int? get _purposeMaxHours {
    final maxTime = _selectedPurpose?.maxTime;
    if (maxTime == null || maxTime <= 0) return null;
    return SpaceBookingRules.maxHoursFromMinutes(maxTime);
  }

  /// 单次预约的真实上限 = min(房间上限, 用途上限)
  int _effectiveMaxHours(int roomMax) {
    final purposeMax = _purposeMaxHours;
    if (purposeMax == null) return roomMax;
    return purposeMax < roomMax ? purposeMax : roomMax;
  }

  /// 选用途：和首页筛选同一个锚点面板。换用途后按新上限收缩已选时段。
  Future<void> _pickPurpose() async {
    if (_purposes.isEmpty) return;
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _purposePillKey,
      items: <FilterOption>[
        for (final purpose in _purposes)
          FilterOption(
            value: '${purpose.id}',
            label: purpose.maxTime > 0
                ? '${purpose.label}（最长 ${SpaceBookingRules.maxHoursFromMinutes(purpose.maxTime)} 小时）'
                : purpose.label,
            selected: purpose.id == _selectedPurpose?.id,
          ),
      ],
    );
    if (picked == null || !mounted) return;
    final purpose = _purposes.where((p) => '${p.id}' == picked).firstOrNull;
    if (purpose == null || purpose.id == _selectedPurpose?.id) return;
    setState(() => _selectedPurpose = purpose);

    // 已经选的时段超出了新用途的上限：把它收缩到上限内，而不是让用户
    // 一路走到提交才被告知"请返回重选"。
    final selection = _selection;
    final maxHours = _purposeMaxHours;
    if (selection != null && maxHours != null) {
      final startHour = int.tryParse(selection.startLabel.split(':').first);
      if (startHour != null) {
        final clamped = SpaceSlotSelection.tap(
          current: null,
          tappedHour: startHour,
          openEndHour: _openEndHour,
          minDurationHours: 1,
          maxDurationHours: maxHours,
          isRangeFree: _isRangeFree,
        ).selection;
        if (clamped != null &&
            clamped.durationHours < selection.durationHours) {
          _applySelection(clamped);
          AppToast.show(
            context,
            '已按「${purpose.label}」的时长上限收缩到 ${clamped.durationHours} 小时',
          );
        }
      }
    }
  }

  /// 免密跳转官方网页端直接预约该研讨间
  Future<void> _openWebBooking() async {
    if (_webBookingOpening) return;
    _webBookingOpening = true;
    try {
      // 遮罩交给 runWithBlockingProgress：任务无论成功、失败还是抛异常都会关掉，
      // 不会留下一个点不动的全屏挡住页面退不出去。
      final code = await runWithBlockingProgress<String?>(
        context,
        '正在同步免密凭据...',
        () => widget.api.acquireFreshAuthCode(redirectPath: '/mStudent/room'),
      );

      // 授权码已解码，必须重新做百分号编码（含 '+'、'/'、'='）
      final webUrl = SpaceWebUrl.room(
        roomId: widget.room.id,
        date: DateFmt.ymd(_selectedDate),
        code: code,
      );

      final cookies =
          JwglAuth.instance.client?.jar.cookies ?? const <CasCookie>[];

      if (!mounted) return;
      await Navigator.of(context).push(
        appRoute<void>(
          (_) => SimpleWebPage(
            title: '网页端预约 · ${widget.room.name}',
            url: webUrl,
            cookies: cookies,
          ),
        ),
      );

      // 网页端可能已经占用/释放了时段，回来必须重新拉一次，
      // 否则用户看到的是进网页之前的旧时段状态。
      if (!mounted) return;
      await _loadDetail();
    } finally {
      _webBookingOpening = false;
    }
  }

  /// 打开预约表单页（独立页面，不再用底部抽屉）。
  ///
  /// 表单页返回时：
  ///   * `SpaceBookingSuccess` → 刷新时段 + 通知列表页 + 成功提示；
  ///   * `SpaceBookingWebFallback` → 走网页端免密预约；
  ///   * `null`（用户返回/点「修改」）→ 什么都不做，选中的时段和已填内容都还在。
  Future<void> _openBookingForm(SpaceRoom room) async {
    final selection = _selection;
    if (selection == null) {
      AppToast.show(context, '请先在上方时段表中选择预约时间');
      return;
    }

    final result = await Navigator.of(context).push<SpaceBookingResult>(
      appRoute<SpaceBookingResult>(
        (_) => SpaceBookingFormPage(
          room: room,
          date: _selectedDate,
          selection: selection,
          purposes: _purposes,
          draft: _draft,
          bookedSegments:
              _detail?.bookedSegments ?? const <SpaceBookedSegment>[],
          timeSlices: _detail?.timeSlices ?? const <SpaceTimeSlice>[],
          api: widget.api,
        ),
      ),
    );
    if (!mounted || result == null) return;

    switch (result) {
      case SpaceBookingSuccess(
        :final startLabel,
        :final endLabel,
        :final unconfirmed,
      ):
        _loadDetail();
        widget.onReservationCompleted?.call();
        if (unconfirmed) {
          _showOutcomeUnknownDialog();
        } else {
          _showBookingSuccessDialog(room, start: startLabel, end: endLabel);
        }
      case SpaceBookingWebFallback():
        await _openWebBooking();
    }
  }

  /// 提交超时但服务端可能已经接单：不能当失败，也不能当成功
  void _showOutcomeUnknownDialog() {
    showAppDialog<void>(
      context: context,
      builder: (_) => AppAlertDialog<void>(
        title: '预约结果待确认',
        body: Text(
          '提交后没有收到明确结果，预约可能已经成功。请到「我的预约」核对，'
          '不要重复提交同一时段。',
          style: TextStyle(
            fontSize: AppType.subhead,
            height: AppType.lineNormal,
            color: context.palette.textSecondary,
          ),
        ),
        actions: <AppAlertAction<void>>[
          AppAlertAction<void>(
            label: '去我的预约',
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop(true);
            },
          ),
          AppAlertAction<void>(
            label: '留在这里',
            isCancel: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  void _showBookingSuccessDialog(
    SpaceRoom room, {
    required String start,
    required String end,
  }) {
    final p = context.palette;
    showAppDialog<void>(
      context: context,
      builder: (_) => AppAlertDialog<void>(
        titleWidget: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(Icons.check_circle_rounded, color: p.success, size: 28),
            const SizedBox(width: 10),
            const Text(
              '预约成功',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: AppType.title3,
              ),
            ),
          ],
        ),
        width: 300,
        body: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              '您已成功预约【${room.name}】',
              style: TextStyle(
                fontSize: AppType.callout,
                fontWeight: FontWeight.bold,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '日期：${DateFmt.ymd(_selectedDate)}\n时段：$start - $end',
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textSecondary,
                height: AppType.lineNormal,
              ),
            ),
            const SizedBox(height: 12),
            AppNoticeBlock(
              tone: AppNoticeTone.warning,
              icon: Icons.access_time_filled,
              dense: true,
              message: '请务必在开场前20分钟至开场后20分钟内在门口刷卡或扫码签到，以免影响信用积分。',
            ),
          ],
        ),
        actions: <AppAlertAction<void>>[
          AppAlertAction<void>(
            label: '查看我的预约',
            onPressed: () {
              Navigator.of(context).pop();
              Navigator.of(context).pop(true);
            },
          ),
          AppAlertAction<void>(
            label: '留在本页',
            isCancel: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final currentRoom = _detail?.room ?? widget.room;

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(currentRoom.name),
        actions: <Widget>[
          IconButton(
            tooltip: '网页端预约',
            icon: const Icon(Icons.language_outlined, size: 20),
            onPressed: _openWebBooking,
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          _buildDateSelector(),
          Expanded(
            child: AppRefreshView(
              onRefresh: _loadDetail,
              child: AppScrollList.children(
                physics: kAppListPhysics,
                padding: AppSpace.listInsets,
                // 用 `children` 而不是把 Column 拆成列表项：这页是"几张大卡往下排"，
                // 摊平之后 ListView 会把每个子项拉成满宽，和原来的
                // `Column(crossAxisAlignment: start)` 排布不一样。
                children: <Widget>[
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SpaceRoomOverviewCard(
                        room: currentRoom,
                        status: _statusStyle(currentRoom),
                        freeHourCount: _freeHourCount,
                        loading: _loading,
                        detailLoaded: _detail != null,
                      ),
                      const SizedBox(height: 12),
                      // 时段选择是主操作，放在设施/规则之前，避免用户先滚一屏才看到。
                      KeyedSubtree(
                        key: _slotsKey,
                        // 时段网格是这一页的主操作：它自己管 4 种格子状态和
                        // 「已选区间」摘要，页面只负责选中规则与用途数据。
                        child: SpaceSlotGridCard(
                          allDayOpen: currentRoom.allTime == 1,
                          slots: _hourSlots,
                          date: _selectedDate,
                          selection: _selection,
                          bookedSegments:
                              _detail?.bookedSegments ??
                              const <SpaceBookedSegment>[],
                          loading: _loading,
                          error: _error,
                          onRetry: _loadDetail,
                          onTapSlot: _onTapHourSlot,
                          onResetSelection: () => _applySelection(null),
                          purposeSelector: _purposes.isEmpty
                              ? null
                              : SpacePurposeSelector(
                                  anchorKey: _purposePillKey,
                                  label: _selectedPurpose?.label ?? '选择用途',
                                  selected: _selectedPurpose != null,
                                  maxHours: _purposeMaxHours,
                                  onTap: _pickPurpose,
                                ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (currentRoom.deviceList.isNotEmpty) ...<Widget>[
                        SpaceDevicesCard(room: currentRoom),
                        const SizedBox(height: 12),
                      ],
                      SpaceRulesCard(room: currentRoom),
                    ],
                  ),
                ],
              ),
            ),
          ),
          _buildBottomBar(currentRoom),
        ],
      ),
    );
  }

  // =========================================================================
  // 日期切换：和列表页共用 [SpaceDateBar]（同一组件、同一手势）
  // =========================================================================

  Widget _buildDateSelector() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.sm,
        AppSpace.sm,
      ),
      child: SpaceDateBar(date: _selectedDate, onChanged: _changeDate),
    );
  }

  /// 换日期：清空已选时段（时段是分日期算的），刷新当天时段，并把日期回传列表页。
  Future<void> _changeDate(DateTime date) async {
    if (_isSameDay(date, _selectedDate)) return;
    setState(() {
      _selectedDate = date;
      _selectedStartTime = null;
      _selectedEndTime = null;
    });
    widget.onDateChanged?.call(date);
    await _loadDetail();
  }

  bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  // =========================================================================
  // 卡片 1: 房间概览卡片
  // =========================================================================

  // =========================================================================
  // 卡片 2: 设施配置
  // =========================================================================

  // =========================================================================
  // 卡片 3: 使用与预约规则
  // =========================================================================

  // =========================================================================
  // 卡片 4: 实时时段分布卡片（按小时整点颗粒度）
  // =========================================================================

  // =========================================================================
  // 底部固定操作栏
  // =========================================================================
  Widget _buildBottomBar(SpaceRoom room) {
    final p = context.palette;
    final selection = _selection;
    // 列表页拿到的 `spaceTime` 只代表进页面那一刻；切到别的日期后并不可信。
    // 真正能不能约要看当前日期拉到的整点时段。
    final canBook =
        room.status == 0 && !_loading && _detail != null && _hasBookableSlot;

    final String hint;
    final Color hintColor;
    if (_loading) {
      hint = '正在加载当天时段...';
      hintColor = p.textSecondary;
    } else if (!canBook) {
      hint = _detail == null
          ? '未取到当天时段，请下拉刷新或点重试'
          : room.status != 0
          ? _statusStyle(room).text
          : '当天已无可约时段，可到网页端查看';
      hintColor = p.danger;
    } else if (selection == null) {
      hint = '先在下方时段表里点选预约时间（再点一次可取消）';
      hintColor = p.textSecondary;
    } else {
      hint =
          '已选：${selection.startLabel} - ${selection.endLabel}（共 ${selection.durationHours} 小时）';
      hintColor = p.successText;
    }

    // 没选时段时按钮改成「去选时段」并把页面滚到时段表，
    // 而不是给一个点不动的禁用按钮。
    final String buttonLabel;
    final IconData buttonIcon;
    final VoidCallback? onPressed;
    if (canBook) {
      if (selection == null) {
        buttonLabel = '去选时段';
        buttonIcon = Icons.touch_app_outlined;
        onPressed = _scrollToSlots;
      } else {
        buttonLabel = '去预约';
        buttonIcon = Icons.event_available;
        onPressed = () => _openBookingForm(room);
      }
    } else {
      buttonLabel = '网页端查看';
      buttonIcon = Icons.open_in_new;
      onPressed = _openWebBooking;
    }

    return Container(
      color: p.card,
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        16,
        10 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.border, width: 0.8)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  DateFmt.ymd(_selectedDate),
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: hintColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.usstRed,
              foregroundColor: Colors.white,
              disabledBackgroundColor: p.surfaceMuted,
              disabledForegroundColor: p.textMuted,
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
              elevation: 0,
            ),
            icon: Icon(buttonIcon, size: 16),
            label: Text(
              // 标签必须和真实动作一致：
              // - 可约但未选时段 → 禁用（表单只接受已选时段）
              // - 当天没有可约时段 → 网页端查看
              buttonLabel,
              style: const TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.bold,
              ),
            ),
            onPressed: onPressed,
          ),
        ],
      ),
    );
  }
}
