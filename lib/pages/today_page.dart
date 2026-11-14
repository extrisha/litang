import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;

import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/calendar/calendar_service.dart';
import '../data/campus_places.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/jwgl_schedule.dart';
import '../data/map_focus.dart';
import '../data/models.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_routes.dart';
import 'login_page.dart';
import 'map_page.dart';
import 'today/models/course_theme.dart';
import 'today/widgets/course_detail_sheet.dart';
import 'today/widgets/schedule_grid.dart';
import 'today/widgets/week_dropdown_panel.dart';

/// 「今日」独立课表主页
class TodayPage extends StatefulWidget {
  const TodayPage({super.key, this.auth});

  final JwglAuth? auth;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> with WidgetsBindingObserver {
  JwglAuth get _auth => widget.auth ?? JwglAuth.instance;

  // 本地账号与网络会话分开；每次加载/账号变化都使旧异步结果失效。
  String? _account;
  int _scheduleGeneration = 0;
  CasClient? _sessionClient;

  String get _authAccount {
    final saved = _auth.savedUsername.trim();
    return saved.isNotEmpty ? saved : (_auth.studentId ?? '').trim();
  }

  bool _isCurrent(int generation, String account) =>
      mounted &&
      generation == _scheduleGeneration &&
      _account == account &&
      (_authAccount.isEmpty || _authAccount == account);

  CourseSnapshot? _snapshot;
  int _selectedWeek = 1;
  bool _showWeekSelector = false;

  static const double _periodWidth = 36.0;
  static const double _headerHeight = 36.0;

  Timer? _minuteTimer;

  /// 上一次刷新高亮时的时间状态。
  ///
  /// 定时器的目的是「跨节次/跨日自动更新高亮」，但它原来每分钟无条件
  /// `setState(() {})`——一天白重建 1440 次整张课表（含主题色映射和每张卡片）。
  /// 现在只有「当前节次」或「日期」真的变了才重建，一天约 30 次。
  int? _lastActivePeriod;
  int _lastDayStamp = 0;

  /// 手动同步进行中：用于显示顶部细进度线
  bool _syncing = false;

  /// 最近一次同步是否失败（包含静默同步），用于区分「没课」和「取不到」
  bool _syncFailed = false;

  /// 主题色映射缓存：按**周次**分桶。
  ///
  /// 左右滑动时相邻两页会同时构建，若只缓存「当前周」这一格，两页会互相把
  /// 缓存挤掉、每帧重算两次 `buildCourseThemeMap`（内部有 O(n²) 的 contains）。
  /// 快照换了就整表清空，最多也就 20 项。
  CourseSnapshot? _themeSnapshot;

  /// 上一次算课程色时的明暗（切主题要重算，否则缓存里还是浅色那套）
  Brightness? _themeBrightness;
  final Map<int, Map<String, CourseTheme>> _themeByWeek =
      <int, Map<String, CourseTheme>>{};

  /// 周次翻页控制器。第一帧就用 `_selectedWeek` 建，避免加载缓存后页面
  /// 还停在第 1 周、而顶栏已经显示第 8 周。
  PageController? _pageController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth.addListener(_onAuthChanged);
    CourseRepository.changes.addListener(_onCoursesChanged);
    _sessionClient = _auth.client;
    final account = _authAccount;
    if (account.isNotEmpty) _account = account;
    _initSchedule();
    // 每分钟自检，跨节次或跨日无需手动刷新即可实时高亮
    _lastActivePeriod = _activePeriod();
    _lastDayStamp = _dayStamp(DateTime.now());
    _minuteTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _tickClock(),
    );
  }

  static int _dayStamp(DateTime t) => t.year * 10000 + t.month * 100 + t.day;

  void _tickClock() {
    if (!mounted) return;
    final now = DateTime.now();
    final period = _activePeriod();
    final stamp = _dayStamp(now);
    // 什么都没变就不重建，避免无谓的整页刷新
    if (period == _lastActivePeriod && stamp == _lastDayStamp) return;
    _lastActivePeriod = period;
    _lastDayStamp = stamp;
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从后台切回（如第二天早上解锁唤醒）：立即刷新当天和当前节次高亮
    if (state == AppLifecycleState.resumed && mounted) {
      _lastActivePeriod = _activePeriod();
      _lastDayStamp = _dayStamp(DateTime.now());
      setState(() {});
    }
  }

  @override
  void dispose() {
    _minuteTimer?.cancel();
    _pageController?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_onAuthChanged);
    CourseRepository.changes.removeListener(_onCoursesChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    if (!mounted) return;
    final account = _authAccount;
    final sessionChanged = !identical(_sessionClient, _auth.client);
    _sessionClient = _auth.client;
    if (_account != account) {
      _scheduleGeneration++;
      setState(() {
        _account = account;
        _snapshot = null;
        _syncing = false;
        _syncFailed = false;
        _showWeekSelector = false;
        _selectedWeek = CalendarService.instance.currentWeek ?? 1;
      });
      _syncPageToWeek(_selectedWeek);
      if (account.isNotEmpty) _loadCacheAndRefresh(silent: true);
    } else if (sessionChanged) {
      _scheduleGeneration++;
      setState(() => _syncing = false);
      if (_auth.isLoggedIn) _loadCacheAndRefresh(silent: true);
    } else if (_auth.isLoggedIn && !_syncing) {
      _loadCacheAndRefresh(silent: true);
    } else {
      // 网络校验失败但账号仍在：保留已经显示的本地课表。
      setState(() {});
    }
  }

  void _onCoursesChanged() {
    unawaited(_readUpdatedCache());
  }

  Future<void> _readUpdatedCache() async {
    final account = _account;
    if (account == null || account.isEmpty) return;
    final generation = _scheduleGeneration;
    final cached = await CourseRepository.loadCache(username: account);
    if (!_isCurrent(generation, account) || cached == null) return;
    final wasCurrent = _selectedWeek == _currentWeek;
    setState(() {
      _snapshot = cached;
      if (wasCurrent) {
        _selectedWeek =
            CalendarService.instance.currentWeek ??
            cached.currentWeek ??
            _selectedWeek;
      }
    });
    if (wasCurrent) _syncPageToWeek(_selectedWeek);
  }

  Future<void> _initSchedule() async {
    final generation = _scheduleGeneration;
    if (_account == null) {
      String account;
      try {
        // restore 可能仍在等校园网，只读本地账号即可先展示缓存。
        account = await SessionStore().loadUsername();
      } catch (_) {
        account = '';
      }
      if (!mounted || generation != _scheduleGeneration) return;
      _account = account;
    }
    await _loadCacheAndRefresh(silent: true, onlyIfStale: true);
  }

  Future<void> _loadCacheAndRefresh({
    bool silent = false,
    bool onlyIfStale = false,
  }) async {
    final account = _account;
    if (account == null || account.isEmpty) return;
    final generation = ++_scheduleGeneration;
    final cached = await CourseRepository.loadCache(username: account);
    if (!_isCurrent(generation, account)) return;
    if (cached != null) {
      final week =
          CalendarService.instance.currentWeek ??
          cached.currentWeek ??
          _selectedWeek;
      setState(() {
        _snapshot = cached;
        _selectedWeek = week;
      });
      _syncPageToWeek(week);
    }
    if (onlyIfStale &&
        cached != null &&
        DateTime.now().difference(cached.updatedAt) < CourseRepository.ttl) {
      return;
    }
    await _refresh(silent: silent, generation: generation);
  }

  Future<void> _refresh({bool silent = false, int? generation}) async {
    final auth = _auth;
    final account = _account;
    if (account == null || account.isEmpty) return;
    final requestGeneration = generation ?? ++_scheduleGeneration;
    if (!_isCurrent(requestGeneration, account)) return;
    if (silent && !auth.isLoggedIn) return;
    // 手动刷新时给一条细进度线：原来这里是两个空的 `if (!silent) {}`，
    // 点完按钮到 toast 出现之间界面毫无反应。
    if (!silent && mounted) {
      setState(() => _syncing = true);
    }
    try {
      if (!auth.isLoggedIn) await auth.restore();
      if (!_isCurrent(requestGeneration, account)) return;
      if (!auth.isLoggedIn) {
        setState(() => _syncing = false);
        if (!silent) {
          _showToast(_snapshot == null ? '请先登录教务系统' : '暂时无法连接教务系统，已保留本地课表');
        }
        return;
      }
      final client = auth.client!;
      final fresh = await CourseRepository.refresh(client, auth: auth);
      if (_isCurrent(requestGeneration, account) &&
          identical(client, auth.client)) {
        setState(() {
          _snapshot = fresh;
          _selectedWeek =
              CalendarService.instance.currentWeek ??
              fresh.currentWeek ??
              _selectedWeek;
          _syncFailed = false;
          _syncing = false;
        });
        if (!silent) {
          _showToast('课表同步完成');
        }
      }
    } catch (e) {
      if (_isCurrent(requestGeneration, account)) {
        setState(() {
          _syncFailed = true;
          _syncing = false;
        });
        if (!silent) {
          _showToast('课表更新失败，请重试');
        }
      }
    }
  }

  int get _maxWeek => 20;

  /// 切换周次的唯一入口（下拉面板、「回到本周」按钮都走这里）。
  /// 左右滑动不经过它——拖拽由 PageView 自己处理，停下后回调 `_onPageChanged`。
  void _goWeek(int week) {
    if (week < 1 || week > _maxWeek || week == _selectedWeek) return;
    final distance = (week - _selectedWeek).abs();
    HapticFeedback.selectionClick();
    setState(() => _selectedWeek = week);
    // 相邻周平滑滑过去；从面板直接跳很远时用跳转，避免滚过中间每一页
    _syncPageToWeek(week, animate: distance == 1);
  }

  PageController get _page =>
      _pageController ??= PageController(initialPage: _selectedWeek - 1);

  /// 让翻页视图对齐到指定周（controller 还没挂载时直接跳过）。
  void _syncPageToWeek(int week, {bool animate = false}) {
    final target = (week - 1).clamp(0, _maxWeek - 1);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final controller = _pageController;
      if (controller == null || !controller.hasClients) return;
      final current = controller.page?.round() ?? target;
      if (current == target) return;
      if (animate) {
        controller.animateToPage(
          target,
          duration: AppMotion.of(context, AppMotion.base),
          curve: AppMotion.standard,
        );
      } else {
        controller.jumpToPage(target);
      }
    });
  }

  /// 拖拽翻页停下后，把顶栏与状态切到目标周。
  void _onPageChanged(int index) {
    final week = index + 1;
    if (week == _selectedWeek) return;
    HapticFeedback.selectionClick();
    setState(() => _selectedWeek = week);
  }

  int get _currentWeek =>
      CalendarService.instance.currentWeek ?? _snapshot?.currentWeek ?? 1;

  DateTime? _dateForDay(int week, int dayIndex) {
    final term = CalendarService.instance.currentTerm;
    if (term == null) return null;
    return term.week1Monday.add(Duration(days: (week - 1) * 7 + dayIndex));
  }

  bool _isToday(int dayIndex) {
    // 是否"本周"由调用方（表头的 displayedWeek / 页的 isCurrentWeek）判断，
    // 这里只管"今天星期几"。带上 _selectedWeek 判断的话，翻页过渡期间
    // 旧页会因为 _selectedWeek 已经变了而突然失去今天高亮。
    final now = DateTime.now();
    return (now.weekday - 1) == dayIndex;
  }

  int? _activePeriod() {
    // 只有正在看「本周」时才有"当前节次"概念。
    // 原来不判这一条，加上翻页后每一周都会被画上那条红色高亮。
    if (_selectedWeek != _currentWeek) return null;
    final now = DateTime.now();
    final curM = now.hour * 60 + now.minute;
    for (final p in JwglSchedule.periods) {
      final s = p.start.split(':');
      final e = p.end.split(':');
      final startM = int.parse(s[0]) * 60 + int.parse(s[1]);
      final endM = int.parse(e[0]) * 60 + int.parse(e[1]);
      if (curM >= startM && curM <= endM) {
        return p.period;
      }
    }
    return null;
  }

  void _showToast(String msg) => AppToast.show(context, msg);

  void _locateCourseOnMap(Course course) {
    if (!kMapFeatureEnabled) {
      _showToast('校园地图升级维护中，暂未开放');
      return;
    }
    final place = placeForRoom(course.room);
    if (place == null) {
      _showToast('未在校园地图找到【${course.room}】对应楼栋');
      return;
    }
    MapFocus.focus(place);
  }

  void _showCourseDetailModal(Course course) {
    showCourseDetailModal(
      context,
      course: course,
      theme: themeForCourse(
        course.name,
        brightness: Theme.of(context).brightness,
      ),
      activeInThisWeek: course.activeInWeek(_selectedWeek),
      onLocateOnMap: () => _locateCourseOnMap(course),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final auth = _auth;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Column(
              children: <Widget>[
                _appBar(),
                // 同步中不再另画一条红进度线：下拉刷新已经有圆环，
                // 空态按钮自己会变成菊花，两处同时转反而像卡住
                Expanded(
                  child: !auth.isLoggedIn && _snapshot == null
                      ? _unloggedPlaceholder()
                      : _snapshot == null
                      ? _emptyPlaceholder()
                      : _scheduleGrid(),
                ),
              ],
            ),
            // 向下展开的周次选项栏。
            //
            // 面板和遮罩都用 MotionAppear 入场：之前是 `if (...)` 直接插进
            // Stack，点一下"啪"地出现，和弹层那套 300ms 缩放落位不是一回事。
            // 遮罩传 scale: false —— 整屏纯色缩放会在首帧露出四条边。
            if (_showWeekSelector) ...<Widget>[
              Positioned.fill(
                top: 56,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _showWeekSelector = false),
                  child: MotionAppear(
                    scale: false,
                    child: Container(color: p.scrim),
                  ),
                ),
              ),
              Positioned(
                top: 56,
                left: AppSpace.lg,
                child: MotionAppear(child: _weekDropdownPanel()),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _appBar() {
    final p = context.palette;
    final term = CalendarService.instance.termLabel.isNotEmpty
        ? CalendarService.instance.termLabel
        : (_snapshot?.termLabel ?? '本学期');
    final isCur = _selectedWeek == _currentWeek;

    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        AppSpace.sm,
        AppSpace.md,
        AppSpace.sm,
      ),
      color: p.card,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                InkWell(
                  onTap: () =>
                      setState(() => _showWeekSelector = !_showWeekSelector),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 2,
                      horizontal: 4,
                    ),
                    child: Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            '第$_selectedWeek周${isCur ? ' (本周)' : ''}',
                            style: TextStyle(
                              fontSize: AppType.title3,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                              height: AppType.lineSnug,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.xs),
                        Icon(
                          _showWeekSelector
                              ? Icons.keyboard_arrow_up
                              : Icons.keyboard_arrow_down,
                          size: 20,
                          color: p.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: Text(
                    term,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (!isCur)
            TextButton.icon(
              onPressed: () => _goWeek(_currentWeek),
              style: TextButton.styleFrom(
                foregroundColor: p.usstRed,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              icon: const Icon(Icons.today, size: 16),
              label: const Text(
                '回到本周',
                style: TextStyle(
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          IconButton(
            tooltip: '校园地图',
            icon: Icon(Icons.map_outlined, size: 21, color: p.textPrimary),
            onPressed: () {
              if (!kMapFeatureEnabled) {
                _showToast('校园地图升级维护中，暂未开放');
                return;
              }
              Navigator.of(context)
                  .push(appRoute<void>((_) => const MapPage()));
            },
          ),
        ],
      ),
    );
  }

  Widget _weekDropdownPanel() {
    return WeekDropdownPanel(
      selectedWeek: _selectedWeek,
      currentWeek: _currentWeek,
      maxWeek: _maxWeek,
      onSelectWeek: (week) {
        setState(() => _showWeekSelector = false);
        _goWeek(week);
      },
    );
  }

  Widget _unloggedPlaceholder() {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
              child: Icon(
                Icons.calendar_month_outlined,
                size: 48,
                color: p.usstRed,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              '登录教务，一键同步课表',
              style: TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: p.usstRed,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
              onPressed: () async {
                final ok = await Navigator.of(context)
                    .push<bool>(appRoute<bool>((_) => const LoginPage()));
                if (ok == true && mounted) {
                  _loadCacheAndRefresh();
                }
              },
              icon: const Icon(Icons.login, size: 18),
              label: const Text('立即登录教务'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyPlaceholder() {
    final p = context.palette;
    // 没数据时要区分「真的没课」和「同步失败」——原来两者都显示「暂无课表数据」
    final failed = _syncFailed;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            failed ? Icons.cloud_off_rounded : Icons.event_busy_outlined,
            size: 48,
            color: p.textSecondary,
          ),
          const SizedBox(height: 12),
          Text(
            failed ? '课表同步失败，请检查网络后重试' : '暂无课表数据',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.callout, color: p.textSecondary),
          ),
          const SizedBox(height: AppSpace.lg),
          if (_syncing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: AppSpinner(),
            )
          else
            OutlinedButton.icon(
              onPressed: () => _refresh(),
              icon: const Icon(Icons.refresh, size: 16),
              label: Text(failed ? '重新同步' : '重新获取'),
            ),
        ],
      ),
    );
  }

  /// 课表：节次列与星期表头固定，只有右侧课程区左右翻页。
  ///
  /// 翻页交给 `ScheduleGrid` 内部的 `PageView`，好处是纵向滚动视图只有**一个**，
  /// 不再每翻一页就换一个新的滚动视图（那样滑动后第一下纵向拖动常常没反应）。
  Widget _scheduleGrid() {
    return ScheduleGrid(
      weekCount: _maxWeek,
      pageOf: _pageOf,
      pageController: _page,
      onPageChanged: _onPageChanged,
      activePeriod: _activePeriod(),
      // 周末列由每一页按自己那周的课程决定（见 ScheduleGrid.visibleDaysOf）
      displayedWeek: _selectedWeek,
      currentWeek: _currentWeek,
      isToday: _isToday,
      dateForDay: _dateForDay,
      onRefresh: () => _refresh(),
      onCourseTap: _showCourseDetailModal,
      onCourseDoubleTap: _locateCourseOnMap,
      periodWidth: _periodWidth,
      headerHeight: _headerHeight,
    );
  }

  /// 某一周的课表数据（`PageView` 只对实际构建的页调用）。
  WeekPage _pageOf(int week) {
    final courses = (_snapshot?.courses ?? const <Course>[])
        .where((c) => c.activeInWeek(week))
        .toList();
    return WeekPage(
      week: week,
      courses: courses,
      themeMap: _themeMapFor(_snapshot, week),
      isCurrentWeek: week == _currentWeek,
    );
  }

  /// 同一份快照下的每个周次只算一次主题色映射。
  ///
  /// `buildCourseThemeMap` 内部有 O(n²) 的 `contains` 去重，原来每次 build
  /// 都要重算一遍；配合上面「每分钟一次重建」就是白烧 CPU。
  /// 拖拽翻页时相邻两页会同时构建，所以必须按周次分桶缓存，不能只留一格。
  Map<String, CourseTheme> _themeMapFor(CourseSnapshot? snapshot, int week) {
    // 缓存要同时看快照与明暗：切主题后同一份快照的课程色应该是另一套
    final brightness = Theme.of(context).brightness;
    if (!identical(_themeSnapshot, snapshot) ||
        _themeBrightness != brightness) {
      _themeSnapshot = snapshot;
      _themeBrightness = brightness;
      _themeByWeek.clear();
    }
    return _themeByWeek.putIfAbsent(
      week,
      () => buildCourseThemeMap(
        (snapshot?.courses ?? const <Course>[])
            .where((c) => c.activeInWeek(week))
            .toList(),
        brightness: brightness,
      ),
    );
  }
}
