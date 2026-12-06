import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show
        HardwareKeyboard,
        HapticFeedback,
        KeyDownEvent,
        KeyEvent,
        LogicalKeyboardKey;

import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/calendar/calendar_service.dart';
import '../data/campus_places.dart';
import '../data/ext/ext_models.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/jwgl_schedule.dart';
import '../data/map_focus.dart';
import '../data/models.dart';
import '../services/ext/ext_host.dart';
import '../widgets/app_motion.dart';
import '../widgets/filter_panel.dart';
import '../widgets/app_routes.dart';
import 'map_page.dart';
import 'today/models/course_theme.dart';
import 'today/widgets/course_detail_sheet.dart';
import 'today/widgets/schedule_grid.dart';
import 'today/widgets/today_header_bar.dart';
import 'today/widgets/today_placeholders.dart';

/// 「今日」独立课表主页
class TodayPage extends StatefulWidget {
  const TodayPage({super.key, this.auth});

  final JwglAuth? auth;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  JwglAuth get _auth => widget.auth ?? JwglAuth.instance;

  // 本地账号与网络会话分开；每次加载/账号变化都使旧异步结果失效。
  String? _account;
  int _localGeneration = 0;
  int _scheduleGeneration = 0;
  bool _resolvingCache = true;
  CasClient? _sessionClient;

  bool _isLocalCurrent(int generation, String account) =>
      mounted &&
      generation == _localGeneration &&
      _account == account &&
      (_auth.activeAccount.isEmpty || _auth.activeAccount == account);

  bool _isCurrent(int generation, String account) =>
      mounted &&
      generation == _scheduleGeneration &&
      _account == account &&
      (_auth.activeAccount.isEmpty || _auth.activeAccount == account);

  CourseSnapshot? _snapshot;
  int _selectedWeek = 1;

  /// 周次下拉面板是否打开（只用来转箭头；面板本身在 overlay 里）
  bool _weekMenuOpen = false;

  /// 面板锚点：标题那一条
  final GlobalKey _weekAnchorKey = GlobalKey();

  static const double _periodWidth = 36.0;
  static const double _headerHeight = 36.0;

  Timer? _minuteTimer;
  bool _isAppResumed = true;
  bool _isTickerActive = true;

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
  String? _themeSkinId;
  List<CourseTheme>? _themeCoursePalettes;
  final Map<int, Map<String, CourseTheme>> _themeByWeek =
      <int, Map<String, CourseTheme>>{};

  /// 跨多周跳转（如下拉直跳或「回到本周」）的滑入淡入动画，避免从远周硬切或滚过十多页。
  late final AnimationController _jumpController;
  int? _jumpFromWeek;
  int _jumpDirection = 0;
  bool _keyHandlerAttached = false;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
    WidgetsBinding.instance.addObserver(this);
    _jumpController = AnimationController(vsync: this, duration: AppMotion.base)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() {
            _jumpFromWeek = null;
            _jumpDirection = 0;
          });
        }
      });
    _auth.addListener(_onAuthChanged);
    CourseRepository.changes.addListener(_onCoursesChanged);
    CalendarService.instance.notifier.addListener(_onCalendarChanged);
    _sessionClient = _auth.client;
    final account = _auth.activeAccount;
    if (account.isNotEmpty) _account = account;
    _initSchedule();
    // 每分钟自检，跨节次或跨日无需手动刷新即可实时高亮
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _lastActivePeriod = _activePeriod();
    _lastDayStamp = _dayStamp(DateTime.now());
    _syncMinuteTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active != _isTickerActive) {
      _isTickerActive = active;
      if (active && _isAppResumed) {
        _lastActivePeriod = _activePeriod();
        _lastDayStamp = _dayStamp(DateTime.now());
      }
      _syncMinuteTimer();
    }
  }

  void _syncMinuteTimer() {
    if (!mounted || !_isAppResumed || !_isTickerActive) {
      _minuteTimer?.cancel();
      _minuteTimer = null;
      return;
    }
    _minuteTimer ??= Timer.periodic(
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
    if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      _syncMinuteTimer();
      if (mounted && _isTickerActive) {
        _lastActivePeriod = _activePeriod();
        _lastDayStamp = _dayStamp(DateTime.now());
        setState(() {});
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isAppResumed = false;
      _syncMinuteTimer();
    }
  }

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    _minuteTimer?.cancel();
    _jumpController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _auth.removeListener(_onAuthChanged);
    CourseRepository.changes.removeListener(_onCoursesChanged);
    CalendarService.instance.notifier.removeListener(_onCalendarChanged);
    super.dispose();
  }

  void _onCalendarChanged() {
    if (!mounted) return;
    final week = CalendarService.instance.currentWeek;
    setState(() {
      if (week != null && _selectedWeek == _currentWeek) {
        _selectedWeek = week.clamp(1, _maxWeek);
      }
    });
  }

  void _onAuthChanged() {
    if (!mounted) return;
    final account = _auth.activeAccount;
    final prevClient = _sessionClient;
    final sessionChanged = !identical(prevClient, _auth.client);
    _sessionClient = _auth.client;
    if (_account != account) {
      _localGeneration++;
      _scheduleGeneration++;
      setState(() {
        _account = account;
        _snapshot = null;
        _resolvingCache = account.isNotEmpty;
        _syncing = false;
        _syncFailed = false;
        _weekMenuOpen = false;
        _selectedWeek = CalendarService.instance.currentWeek ?? 1;
      });
      if (account.isNotEmpty) _loadCacheAndRefresh(silent: true);
    } else if (sessionChanged) {
      // 只刷新网络会话，不打断冷启动正在读取本地缓存的 _localGeneration。
      final scheduleGen = ++_scheduleGeneration;
      setState(() => _syncing = false);
      if (_auth.isLoggedIn) {
        if (_snapshot != null || _resolvingCache) {
          _refresh(silent: true, generation: scheduleGen);
        } else {
          _loadCacheAndRefresh(silent: true);
        }
      }
    } else if (_auth.isLoggedIn && !_syncing) {
      if (_snapshot != null || _resolvingCache) {
        _refresh(silent: true);
      } else {
        _loadCacheAndRefresh(silent: true);
      }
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
    final localGen = _localGeneration;
    final cached = await CourseRepository.loadCache(username: account);
    if (!_isLocalCurrent(localGen, account) || cached == null) return;
    final wasCurrent = _selectedWeek == _currentWeek;
    setState(() {
      _snapshot = cached;
      _resolvingCache = false;
      if (wasCurrent) {
        _selectedWeek =
            CalendarService.instance.currentWeek ??
            cached.currentWeek ??
            _selectedWeek;
      }
    });
  }

  Future<void> _initSchedule() async {
    final localGen = _localGeneration;
    if (_account == null) {
      String account;
      try {
        // restore 可能仍在等校园网，只读本地账号即可先展示缓存。
        account = await SessionStore().loadUsername();
      } catch (_) {
        account = '';
      }
      if (!mounted || localGen != _localGeneration) return;
      if (account.isEmpty) {
        setState(() {
          _account = '';
          _resolvingCache = false;
        });
        return;
      }
      _account = account;
    }
    await _loadCacheAndRefresh(silent: true, onlyIfStale: true);
  }

  Future<void> _loadCacheAndRefresh({
    bool silent = false,
    bool onlyIfStale = false,
  }) async {
    final account = _account;
    if (account == null || account.isEmpty) {
      if (mounted && _resolvingCache) {
        setState(() => _resolvingCache = false);
      }
      return;
    }
    final localGen = ++_localGeneration;
    final scheduleGen = ++_scheduleGeneration;
    final cached = await CourseRepository.loadCache(username: account);
    if (!_isLocalCurrent(localGen, account)) return;
    if (cached != null) {
      final week =
          CalendarService.instance.currentWeek ??
          cached.currentWeek ??
          _selectedWeek;
      setState(() {
        _snapshot = cached;
        _selectedWeek = week;
        _resolvingCache = false;
      });
    } else if (_resolvingCache) {
      setState(() => _resolvingCache = false);
    }
    if (onlyIfStale &&
        cached != null &&
        DateTime.now().difference(cached.updatedAt) < CourseRepository.ttl) {
      return;
    }
    if (!_isCurrent(scheduleGen, account)) return;
    await _refresh(silent: silent, generation: scheduleGen);
  }

  Future<void> _refresh({bool silent = false, int? generation}) async {
    final auth = _auth;
    final account = _account;
    if (account == null || account.isEmpty) return;
    final requestGeneration = generation ?? ++_scheduleGeneration;
    if (!_isCurrent(requestGeneration, account)) return;
    if (silent && !auth.isLoggedIn) return;
    // 仅空态占位时才需要把按钮切为菊花；已有课表时避免整页无谓重建。
    if (!silent && mounted) {
      if (_snapshot == null) {
        setState(() => _syncing = true);
      } else {
        _syncing = true;
      }
    }
    try {
      if (!auth.isLoggedIn) await auth.restore();
      if (!_isCurrent(requestGeneration, account)) return;
      if (!auth.isLoggedIn) {
        if (_snapshot == null) {
          setState(() => _syncing = false);
        } else {
          _syncing = false;
        }
        if (!silent) {
          _showToast(
            _snapshot == null ? AuthGate.jwgl.message : '暂时无法连接教务系统，已保留本地课表',
          );
        }
        return;
      }
      final client = auth.client!;
      final fresh = await CourseRepository.refresh(client, auth: auth);
      if (_isCurrent(requestGeneration, account) &&
          identical(client, auth.client)) {
        _localGeneration++;
        setState(() {
          _snapshot = fresh;
          _resolvingCache = false;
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
        if (_snapshot == null || !_syncFailed) {
          setState(() {
            _syncFailed = true;
            _syncing = false;
          });
        } else {
          _syncFailed = true;
          _syncing = false;
        }
        if (!silent) {
          _showToast(AppException.messageOf(e, fallback: '课表更新失败，请重试'));
        }
      }
    }
  }

  int get _maxWeek =>
      math.max(20, CalendarService.instance.currentTerm?.totalWeeks ?? 20);

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed ||
        hw.isAltPressed ||
        hw.isShiftPressed ||
        hw.isMetaPressed) {
      return false;
    }
    if (isTextInputFocused()) {
      return false;
    }
    if (!isPageRouteTopmost(context) || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
      _goWeek(_selectedWeek - 1);
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
      _goWeek(_selectedWeek + 1);
      return true;
    }
    return false;
  }

  /// 切换周次的唯一入口（左右滑动、下拉面板、「回到本周」按钮统一走这里）。
  void _goWeek(int week) {
    if (week < 1 || week > _maxWeek || week == _selectedWeek) return;
    final prev = _selectedWeek;
    HapticFeedback.selectionClick();
    if (AppMotion.reduce(context)) {
      _jumpController.stop();
      setState(() {
        _jumpFromWeek = null;
        _jumpDirection = 0;
        _selectedWeek = week;
      });
      return;
    }

    // 无论是左右滑动、相邻周还是跨多周，统一使用同一套方向性滑入淡入过渡。
    _jumpController.duration = AppMotion.of(context, AppMotion.base);
    setState(() {
      _jumpFromWeek = prev;
      _jumpDirection = week > prev ? 1 : -1;
      _selectedWeek = week;
    });
    _jumpController.forward(from: 0);
  }

  /// 左右滑动翻页后，走同一套周次切换动画。
  void _onPageChanged(int index) => _goWeek(index + 1);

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

  /// 打开校园地图。地图功能有总开关（维护中时只提示，不 push）。
  void _openMap() {
    if (!kMapFeatureEnabled) {
      _showToast('校园地图升级维护中，暂未开放');
      return;
    }
    Navigator.of(context).push(appRoute<void>((_) => const MapPage()));
  }

  /// 未登录占位上的「立即登录教务」：登录成功后重新读缓存并刷新。
  Future<void> _loginThenReload() async {
    final ok = await openAuthLogin(context, AuthGate.jwgl);
    if (ok && mounted) await _loadCacheAndRefresh();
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
                ValueListenableBuilder<List<ExtRecord>>(
                  valueListenable: ExtHost.instance.records,
                  builder: (context, _, _) {
                    final showMapShortcut = ExtHost.instance.hasNavSlotOverride(
                      kExtNavSlot3,
                    );
                    return TodayHeaderBar(
                      selectedWeek: _selectedWeek,
                      currentWeek: _currentWeek,
                      termLabel: CalendarService.instance.termLabel.isNotEmpty
                          ? CalendarService.instance.termLabel
                          : (_snapshot?.termLabel ?? '本学期'),
                      weekMenuOpen: _weekMenuOpen,
                      weekAnchorKey: _weekAnchorKey,
                      onOpenWeekMenu: _openWeekMenu,
                      onBackToCurrentWeek: () => _goWeek(_currentWeek),
                      onOpenMap: showMapShortcut ? _openMap : null,
                      maxWeek: _maxWeek,
                      onPrevWeek: () => _goWeek(_selectedWeek - 1),
                      onNextWeek: () => _goWeek(_selectedWeek + 1),
                    );
                  },
                ),
                // 同步中不再另画一条红进度线：下拉刷新已经有圆环，
                // 空态按钮自己会变成菊花，两处同时转反而像卡住
                Expanded(
                  child: _snapshot != null
                      ? _scheduleGrid()
                      : _resolvingCache
                      ? const SizedBox.shrink()
                      : !auth.isLoggedIn
                      ? TodayUnloggedPlaceholder(onLogin: _loginThenReload)
                      : TodayEmptyPlaceholder(
                          failed: _syncFailed,
                          syncing: _syncing,
                          onRetry: () => _refresh(),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 周次选择：走首页「学院筛选」那套下拉面板（锚在标题下方、同宽、常显滚动条），
  /// 只是不带搜索框——就 20 周，搜起来反而慢。
  ///
  /// 面板高度只露 8 行，所以打开时按当前选中周把列表滚过去；否则第 12 周
  /// 连 widget 都不会被创建，用户既看不到它、也看不到勾选标记。
  Future<void> _openWeekMenu() async {
    if (_weekMenuOpen) return;
    setState(() => _weekMenuOpen = true);
    final scale =
        (MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body)
            .clamp(1.0, 3.0);
    final String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _weekAnchorKey,
        items: <FilterOption>[
          for (var week = 1; week <= _maxWeek; week++)
            FilterOption(
              value: '$week',
              label: week == _currentWeek ? '第$week周（本周）' : '第$week周',
              selected: week == _selectedWeek,
            ),
        ],
        // 「第3周」这种锚点只有一百来像素，面板再窄就放不下「（本周）」
        minWidth: 172,
        // 面板露 6 行（kFilterPanelRows）：打开时把选中周滚到第 3 行位置，上下都留一点上下文
        initialScrollOffset: math.max(0.0, (_selectedWeek - 3) * 44.0 * scale),
      );
    } finally {
      if (mounted) setState(() => _weekMenuOpen = false);
    }
    if (!mounted) return;
    final week = int.tryParse(picked ?? '');
    if (week != null) _goWeek(week);
  }

  /// 课表：节次列与星期表头固定，只有右侧课程区左右翻页。
  ///
  /// 翻页交给 `ScheduleGrid` 内部的 `PageView`，好处是纵向滚动视图只有**一个**，
  /// 不再每翻一页就换一个新的滚动视图（那样滑动后第一下纵向拖动常常没反应）。
  Widget _scheduleGrid() {
    return ScheduleGrid(
      weekCount: _maxWeek,
      pageOf: _pageOf,
      onPageChanged: _onPageChanged,
      activePeriod: _activePeriod(),
      // 周末列由每一页按自己那周的课程决定（见 ScheduleGrid.visibleDaysOf）
      displayedWeek: _selectedWeek,
      currentWeek: _currentWeek,
      isToday: _isToday,
      dateForDay: _dateForDay,
      onRefresh: () => _refresh(),
      onCourseTap: _showCourseDetailModal,
      onCourseLongPress: _locateCourseOnMap,
      jumpAnimation: _jumpController,
      jumpFromWeek: _jumpFromWeek,
      jumpDirection: _jumpDirection,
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
    // 缓存要同时看快照、明暗与当前皮肤：切皮肤或明暗后同一份快照的课程色应重算
    final brightness = Theme.of(context).brightness;
    final skin = context.skin;
    if (!identical(_themeSnapshot, snapshot) ||
        _themeBrightness != brightness ||
        _themeSkinId != skin.id ||
        !identical(_themeCoursePalettes, skin.coursePalettes)) {
      _themeSnapshot = snapshot;
      _themeBrightness = brightness;
      _themeSkinId = skin.id;
      _themeCoursePalettes = skin.coursePalettes;
      _themeByWeek.clear();
    }
    return _themeByWeek.putIfAbsent(
      week,
      () => buildCourseThemeMap(
        (snapshot?.courses ?? const <Course>[])
            .where((c) => c.activeInWeek(week))
            .toList(),
        brightness: brightness,
        overridePalettes: skin.coursePalettes,
      ),
    );
  }
}
