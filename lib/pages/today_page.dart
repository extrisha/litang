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
import '../data/jwc/exam_repository.dart';
import '../data/jwc/exam_schedule.dart';
import '../data/jwc/jwgl_schedule.dart';
import '../data/lms/todo_api.dart';
import '../data/map_focus.dart';
import '../data/models.dart';
import '../services/ext/ext_host.dart';
import '../widgets/app_motion.dart';
import '../widgets/exam_detail_sheet.dart';
import '../widgets/filter_panel.dart';
import '../widgets/app_routes.dart';
import 'map_page.dart';
import 'today/models/course_theme.dart';
import 'today/widgets/course_detail_sheet.dart';
import 'today/widgets/schedule_export_sheet.dart';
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

  CourseSnapshot? _currentSnapshot;
  CourseTermOption? _viewingTerm;
  CourseSnapshot? _viewingSnapshot;
  bool get _isViewingCurrentTerm => _viewingTerm == null;
  CourseSnapshot? get _activeSnapshot =>
      _isViewingCurrentTerm ? _currentSnapshot : _viewingSnapshot;
  bool _termMenuOpen = false;
  final GlobalKey _termAnchorKey = GlobalKey();
  List<CourseTermOption> _termOptions = const [];
  List<CourseTermOption> _cachedTerms = const [];
  int _termRequestGeneration = 0;
  int? _pendingTermRequest;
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
  int? _lastExamMinute;
  int _lastDayStamp = 0;

  /// 手动同步进行中：用于显示顶部细进度线
  bool _syncing = false;

  /// 最近一次同步是否失败（包含静默同步），用于区分「没课」和「取不到」
  bool _syncFailed = false;

  /// 当前查看学期的教务考试列表及按周索引的课表映射。
  List<LmsExam> _exams = const <LmsExam>[];
  Map<int, List<ScheduledExam>> _examsByWeek =
      const <int, List<ScheduledExam>>{};
  int _examGeneration = 0;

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
    ExamRepository.changes.addListener(_onExamsChanged);
    CalendarService.instance.notifier.addListener(_onCalendarChanged);
    _sessionClient = _auth.client;
    final account = _auth.activeAccount;
    if (account.isNotEmpty) _account = account;
    _initSchedule();
    // 每分钟自检，跨节次或跨日无需手动刷新即可实时高亮
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _lastActivePeriod = _activePeriod();
    _lastExamMinute = _activeMinute();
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
        _lastExamMinute = _activeMinute();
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

  bool _isCurrentExamOnlyWeek() {
    if (!_isViewingCurrentTerm || _selectedWeek != _currentWeek) return false;
    final exams = _examsByWeek[_selectedWeek];
    if (exams == null || exams.isEmpty) return false;
    final hasCourses = (_activeSnapshot?.courses ?? const <Course>[]).any(
      (c) => c.activeInWeek(_selectedWeek),
    );
    return !hasCourses;
  }

  void _tickClock() {
    if (!mounted) return;
    final now = DateTime.now();
    final period = _activePeriod();
    final stamp = _dayStamp(now);
    final examMinute = _isCurrentExamOnlyWeek() ? _activeMinute() : null;
    // 普通教学周仅在跨节次/跨日时重建；本周纯考试周按分钟推进当前时刻红线
    if (period == _lastActivePeriod &&
        stamp == _lastDayStamp &&
        examMinute == _lastExamMinute) {
      return;
    }
    _lastActivePeriod = period;
    _lastExamMinute = examMinute;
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
        _lastExamMinute = _activeMinute();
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
    ExamRepository.changes.removeListener(_onExamsChanged);
    CalendarService.instance.notifier.removeListener(_onCalendarChanged);
    super.dispose();
  }

  void _onCalendarChanged() {
    if (!mounted) return;
    final week = CalendarService.instance.currentWeek;
    setState(() {
      _rebuildExamScheduleState();
      if (!_isViewingCurrentTerm) {
        _selectedWeek = _selectedWeek.clamp(1, _maxWeek);
      } else if (week != null && _selectedWeek == _currentWeek) {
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
      _examGeneration++;
      setState(() {
        _account = account;
        _currentSnapshot = null;
        _viewingTerm = null;
        _viewingSnapshot = null;
        _exams = const <LmsExam>[];
        _examsByWeek = const <int, List<ScheduledExam>>{};
        _termOptions = const [];
        _cachedTerms = const [];
        _termMenuOpen = false;
        _termRequestGeneration++;
        _pendingTermRequest = null;
        _jumpController.stop();
        _jumpFromWeek = null;
        _jumpDirection = 0;
        _resolvingCache = account.isNotEmpty;
        _syncing = false;
        _syncFailed = false;
        _weekMenuOpen = false;
        _selectedWeek = (CalendarService.instance.currentWeek ?? 1).clamp(
          1,
          _maxWeek,
        );
      });
      if (account.isNotEmpty) _loadCacheAndRefresh(silent: true);
    } else if (!_isViewingCurrentTerm || _pendingTermRequest != null) {
      // 指定学期恢复会话或重登时，不连带刷新默认课表。
      if (sessionChanged) _scheduleGeneration++;
      setState(() => _syncing = false);
    } else if (sessionChanged) {
      // 只刷新网络会话，不打断冷启动正在读取本地缓存的 _localGeneration。
      final scheduleGen = ++_scheduleGeneration;
      setState(() => _syncing = false);
      if (_auth.isLoggedIn) {
        if (_currentSnapshot != null || _resolvingCache) {
          _refresh(silent: true, generation: scheduleGen);
        } else {
          _loadCacheAndRefresh(silent: true);
        }
      }
    } else if (_auth.isLoggedIn && !_syncing) {
      if (_currentSnapshot != null || _resolvingCache) {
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
      _currentSnapshot = cached;
      _resolvingCache = false;
      if (_isViewingCurrentTerm && wasCurrent) {
        _selectedWeek =
            (CalendarService.instance.currentWeek ??
                    cached.currentWeek ??
                    _selectedWeek)
                .clamp(1, _maxWeek);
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
    unawaited(_loadTerms(account, localGen));
    if (cached != null) {
      final week =
          CalendarService.instance.currentWeek ??
          cached.currentWeek ??
          _selectedWeek;
      setState(() {
        _currentSnapshot = cached;
        if (_isViewingCurrentTerm) {
          _selectedWeek = week.clamp(1, _maxWeek);
        }
        _resolvingCache = false;
      });
    } else if (_resolvingCache) {
      setState(() => _resolvingCache = false);
    }
    if (onlyIfStale &&
        cached != null &&
        DateTime.now().difference(cached.updatedAt) < CourseRepository.ttl) {
      unawaited(_loadExamCacheAndMaybeRefresh(account));
      return;
    }
    unawaited(_loadExamCacheAndMaybeRefresh(account));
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
      if (_currentSnapshot == null) {
        setState(() => _syncing = true);
      } else {
        _syncing = true;
      }
    }
    try {
      if (!auth.isLoggedIn) await auth.restore();
      if (!_isCurrent(requestGeneration, account)) return;
      if (!auth.isLoggedIn) {
        if (_currentSnapshot == null) {
          setState(() => _syncing = false);
        } else {
          _syncing = false;
        }
        if (!silent) {
          _showToast(
            _currentSnapshot == null
                ? AuthGate.jwgl.message
                : '暂时无法连接教务系统，已保留本地课表',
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
          _currentSnapshot = fresh;
          _resolvingCache = false;
          if (_isViewingCurrentTerm) {
            _selectedWeek =
                (CalendarService.instance.currentWeek ??
                        fresh.currentWeek ??
                        _selectedWeek)
                    .clamp(1, _maxWeek);
          }
          _syncFailed = false;
          _syncing = false;
        });
        unawaited(_refreshTerms(client, account, requestGeneration));
        unawaited(_loadExamCacheAndMaybeRefresh(account, forceRefresh: true));
        if (!silent) {
          _showToast('课表同步完成');
        }
      }
    } catch (e) {
      if (_isCurrent(requestGeneration, account)) {
        if (_currentSnapshot == null || !_syncFailed) {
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

  Future<void> _loadTerms(String account, int generation) async {
    try {
      final options = await CourseRepository.loadTermOptions(username: account);
      final cached = await CourseRepository.loadCachedTerms(username: account);
      if (!_isLocalCurrent(generation, account)) return;
      setState(() {
        _termOptions = options;
        _cachedTerms = cached;
      });
    } catch (_) {
      // 索引不可读时仍可使用校历和学年窗口。
    }
  }

  Future<void> _refreshTerms(CasClient client, String account, int gen) async {
    try {
      final options = await CourseRepository.refreshTermOptions(
        client,
        auth: _auth,
      );
      if (_isCurrent(gen, account) && options.isNotEmpty) {
        setState(() => _termOptions = options);
      }
    } catch (_) {
      // 学期列表失败不影响课表同步。
    }
  }

  CourseTermOption _option(String year, String code) => CourseTermOption(
    xnm: year,
    xqm: code,
    label: CourseTermOption.formatTermLabel(year, code),
  );

  CourseTermOption? _calendarOption(String id) {
    final match = RegExp(r'^(\d{4})-\d{4}-([123])$').firstMatch(id);
    if (match == null) return null;
    const codes = {'1': '3', '2': '12', '3': '16'};
    return _option(match[1]!, codes[match[2]]!);
  }

  CourseTermOption get _currentTerm {
    final snapshot = _currentSnapshot;
    if (snapshot != null &&
        snapshot.xnm.isNotEmpty &&
        snapshot.xqm.isNotEmpty) {
      return _option(snapshot.xnm, snapshot.xqm);
    }
    final calendar = CalendarService.instance.currentTerm;
    final now = DateTime.now();
    return (calendar == null ? null : _calendarOption(calendar.id)) ??
        _option(
          '${now.month >= 8 ? now.year : now.year - 1}',
          now.month >= 8 || now.month == 1 ? '3' : '12',
        );
  }

  List<CourseTermOption> _buildTermOptions() {
    final current = _currentTerm;
    final year = int.tryParse(current.xnm) ?? DateTime.now().year;
    final account = _account ?? '';
    final entry = RegExp(r'^\d{10}$').hasMatch(account)
        ? 2000 + int.parse(account.substring(0, 2))
        : year - 3;
    final first = entry <= year ? entry : year - 3;
    final options = <CourseTermOption>{current};
    void add(CourseTermOption option, {bool keepHistory = false}) {
      if (CourseTermOption.compareDesc(option, current) < 0) return;
      if (keepHistory || (int.tryParse(option.xnm) ?? 0) >= first) {
        options.add(option);
      }
    }

    for (final option in _cachedTerms) {
      add(option, keepHistory: true);
    }
    final viewing = _viewingTerm;
    if (viewing != null) add(viewing, keepHistory: true);
    for (final option in _termOptions) {
      add(option);
    }
    final calendar = CalendarService.instance.calendar;
    if (calendar != null) {
      for (final term in calendar.terms) {
        final option = _calendarOption(term.id);
        if (option != null) add(option);
      }
    }
    for (var y = first; y <= year; y++) {
      add(_option('$y', '3'));
      add(_option('$y', '12'));
    }
    return options.toList()..sort(CourseTermOption.compareDesc);
  }

  double _panelOffset(int selectedIndex) {
    final scale =
        (MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body)
            .clamp(1.0, 3.0);
    return math.max(0.0, (selectedIndex - 2) * 44.0 * scale);
  }

  Future<void> _openTermMenu() async {
    if (_termMenuOpen || _weekMenuOpen) return;
    final account = _account;
    final generation = _termRequestGeneration;
    final options = _buildTermOptions();
    final current = _currentTerm;
    final selected = _viewingTerm ?? current;
    setState(() => _termMenuOpen = true);
    final String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _termAnchorKey,
        items: [
          for (final option in options)
            FilterOption(
              value: option.id,
              label: option == current ? '${option.label}（当前）' : option.label,
              selected: option == selected,
            ),
        ],
        minWidth: 240,
        initialScrollOffset: _panelOffset(options.indexOf(selected)),
      );
    } finally {
      if (mounted) setState(() => _termMenuOpen = false);
    }
    if (!mounted ||
        picked == null ||
        account != _account ||
        generation != _termRequestGeneration) {
      return;
    }
    final option = options.firstWhere((o) => o.id == picked);
    if (option == _currentTerm) {
      _backToCurrentTerm();
    } else {
      await _selectTerm(option);
    }
  }

  void _displayTerm(CourseTermOption? term, CourseSnapshot? snapshot) {
    _jumpController.stop();
    setState(() {
      _jumpFromWeek = null;
      _jumpDirection = 0;
      _viewingTerm = term;
      _viewingSnapshot = snapshot;
      _exams = const <LmsExam>[];
      _examsByWeek = const <int, List<ScheduledExam>>{};
      _selectedWeek = (term == null ? _currentWeek : 1).clamp(1, _maxWeek);
    });
    final account = _account;
    if (account != null && account.isNotEmpty) {
      unawaited(_loadExamCacheAndMaybeRefresh(account));
    }
  }

  void _backToCurrentTerm() {
    _termRequestGeneration++;
    _pendingTermRequest = null;
    _displayTerm(null, null);
  }

  Future<void> _selectTerm(
    CourseTermOption term, {
    bool refresh = false,
  }) async {
    final account = _account;
    if (account == null || account.isEmpty) return;
    final generation = ++_termRequestGeneration;
    _pendingTermRequest = generation;
    bool valid() =>
        mounted &&
        generation == _termRequestGeneration &&
        account == _account &&
        (_auth.activeAccount.isEmpty || _auth.activeAccount == account);
    var silent = false;
    const unavailable = '该学期课表尚未缓存，联网登录后可查看';
    try {
      if (!refresh) {
        final cached = await CourseRepository.loadTermCache(
          term.xnm,
          term.xqm,
          username: account,
        );
        if (!valid()) return;
        if (cached != null) {
          _displayTerm(term, cached);
          if (!_auth.isLoggedIn ||
              DateTime.now().difference(cached.updatedAt) <
                  CourseRepository.ttl) {
            return;
          }
          silent = true;
        }
      }
      if (!_auth.isLoggedIn) await _auth.restore();
      if (!valid()) return;
      final client = _auth.client;
      if (!_auth.isLoggedIn || client == null || client.studentId != account) {
        if (!silent) _showToast(refresh ? '暂时无法连接教务系统，已保留本地课表' : unavailable);
        return;
      }
      final fresh = await CourseRepository.fetchTerm(
        client,
        xnm: term.xnm,
        xqm: term.xqm,
        auth: _auth,
      );
      if (!valid()) return;
      _cachedTerms = {..._cachedTerms, term}.toList();
      if (_viewingTerm == term) {
        setState(() {
          _viewingSnapshot = fresh;
          _selectedWeek = _selectedWeek.clamp(1, _maxWeek);
        });
      } else {
        _displayTerm(term, fresh);
      }
      if (refresh) _showToast('课表同步完成');
    } catch (error) {
      if (valid() && !silent) {
        _showToast(
          refresh
              ? AppException.messageOf(error, fallback: '课表更新失败，已保留本地课表')
              : unavailable,
        );
      }
    } finally {
      if (_pendingTermRequest == generation) _pendingTermRequest = null;
    }
  }

  DateTime? get _viewingWeek1Monday {
    final calendar = CalendarService.instance.calendar;
    if (calendar == null || _viewingTerm == null) return null;
    for (final term in calendar.terms) {
      if (_calendarOption(term.id) == _viewingTerm) {
        return term.week1Monday;
      }
    }
    return null;
  }

  DateTime? get _activeWeek1Monday => _isViewingCurrentTerm
      ? CalendarService.instance.currentTerm?.week1Monday
      : _viewingWeek1Monday;

  CourseTermOption get _activeExamTerm => _viewingTerm ?? _currentTerm;

  String get _activeExamTermId {
    final t = _activeExamTerm;
    final fromCodes = LmsApi.termIdFromCodes(t.xnm, t.xqm);
    if (fromCodes.isNotEmpty) return fromCodes;
    return CalendarService.instance.termId;
  }

  int get _calendarMaxWeek {
    final cal = CalendarService.instance.calendar;
    final total = _isViewingCurrentTerm
        ? CalendarService.instance.currentTerm?.totalWeeks
        : cal?.terms
              .where((term) => _calendarOption(term.id) == _viewingTerm)
              .firstOrNull
              ?.totalWeeks;
    if (total != null && total > _maxWeekCount) {
      return total.clamp(_maxWeekCount, 24);
    }
    return 24;
  }

  void _rebuildExamScheduleState() {
    final monday = _activeWeek1Monday;
    if (monday == null || _exams.isEmpty) {
      _examsByWeek = const <int, List<ScheduledExam>>{};
      return;
    }
    final mapped = mapExamsToSchedule(
      _exams,
      week1Monday: monday,
      maxWeek: _calendarMaxWeek,
    );
    final grouped = <int, List<ScheduledExam>>{};
    for (final item in mapped) {
      (grouped[item.week] ??= <ScheduledExam>[]).add(item);
    }
    _examsByWeek = grouped;
  }

  void _onExamsChanged() {
    if (!mounted) return;
    final account = _account;
    if (account == null || account.isEmpty) return;
    unawaited(_loadExamCacheOnly(account));
  }

  Future<void> _loadExamCacheOnly(String account) async {
    final termId = _activeExamTermId;
    if (termId.isEmpty) return;
    final gen = ++_examGeneration;
    try {
      final cached = await ExamRepository.loadCache(
        termId: termId,
        username: account,
      );
      if (!mounted ||
          gen != _examGeneration ||
          account != _account ||
          termId != _activeExamTermId ||
          cached == null) {
        return;
      }
      setState(() {
        _exams = cached;
        _rebuildExamScheduleState();
        _selectedWeek = _selectedWeek.clamp(1, _maxWeek);
      });
    } catch (e) {
      debugPrint('[today] 读取考试缓存失败: ${e.runtimeType}');
    }
  }

  Future<void> _loadExamCacheAndMaybeRefresh(
    String account, {
    bool forceRefresh = false,
  }) async {
    final term = _activeExamTerm;
    final termId = _activeExamTermId;
    if (termId.isEmpty) return;
    final gen = ++_examGeneration;
    final isCurrentTerm = _isViewingCurrentTerm;
    ({List<LmsExam> items, DateTime savedAt})? cachedEntry;
    try {
      cachedEntry = await ExamRepository.loadCacheEntry(
        termId: termId,
        username: account,
      );
      if (!mounted ||
          gen != _examGeneration ||
          account != _account ||
          termId != _activeExamTermId) {
        return;
      }
      if (cachedEntry != null) {
        setState(() {
          _exams = cachedEntry!.items;
          _rebuildExamScheduleState();
          _selectedWeek = _selectedWeek.clamp(1, _maxWeek);
        });
      }
    } catch (e) {
      debugPrint('[today] 读取考试缓存失败: ${e.runtimeType}');
    }

    final client = _auth.client;
    if (!_auth.isLoggedIn || client == null) return;
    final stale =
        forceRefresh ||
        cachedEntry == null ||
        DateTime.now().difference(cachedEntry.savedAt) >= ExamRepository.ttl;
    if (!stale) return;

    try {
      final fresh = await ExamRepository.refresh(
        client,
        termId: termId,
        xnm: term.xnm,
        xqm: term.xqm,
        auth: _auth,
        allowReauth: false,
        syncReminders: isCurrentTerm,
      );
      if (!mounted ||
          gen != _examGeneration ||
          account != _account ||
          termId != _activeExamTermId) {
        return;
      }
      setState(() {
        _exams = fresh;
        _rebuildExamScheduleState();
        _selectedWeek = _selectedWeek.clamp(1, _maxWeek);
      });
    } catch (e) {
      // 有意的局部降级：考试拉取失败不影响课表显示与离线体验
      debugPrint('[today] 静默同步考试失败: ${e.runtimeType}');
    }
  }

  static const int _maxWeekCount = 20;
  int get _maxWeek {
    var maxW = _maxWeekCount;
    for (final w in _examsByWeek.keys) {
      if (w > maxW) maxW = w;
    }
    return maxW;
  }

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
        _selectedWeek = week.clamp(1, _maxWeek);
      });
      return;
    }

    // 无论是左右滑动、相邻周还是跨多周，统一使用同一套方向性滑入淡入过渡。
    _jumpController.duration = AppMotion.of(context, AppMotion.base);
    setState(() {
      _jumpFromWeek = prev;
      _jumpDirection = week > prev ? 1 : -1;
      _selectedWeek = week.clamp(1, _maxWeek);
    });
    _jumpController.forward(from: 0);
  }

  /// 左右滑动翻页后，走同一套周次切换动画。
  void _onPageChanged(int index) => _goWeek(index + 1);

  int get _currentWeek =>
      (CalendarService.instance.currentWeek ??
              _currentSnapshot?.currentWeek ??
              1)
          .clamp(1, _maxWeek);

  DateTime? _dateForDay(int week, int dayIndex) {
    final monday = _isViewingCurrentTerm
        ? CalendarService.instance.currentTerm?.week1Monday
        : _viewingWeek1Monday;
    return monday?.add(Duration(days: (week - 1) * 7 + dayIndex));
  }

  bool _isToday(int dayIndex) {
    // 是否"本周"由调用方（表头的 displayedWeek / 页的 isCurrentWeek）判断，
    // 这里只管"今天星期几"。带上 _selectedWeek 判断的话，翻页过渡期间
    // 旧页会因为 _selectedWeek 已经变了而突然失去今天高亮。
    final now = DateTime.now();
    return _isViewingCurrentTerm && (now.weekday - 1) == dayIndex;
  }

  int? _activeMinute() {
    if (!_isViewingCurrentTerm || _selectedWeek != _currentWeek) return null;
    final now = DateTime.now();
    return now.hour * 60 + now.minute;
  }

  int? _activePeriod() {
    // 只有正在看「本周」时才有"当前节次"概念。
    // 原来不判这一条，加上翻页后每一周都会被画上那条红色高亮。
    if (!_isViewingCurrentTerm || _selectedWeek != _currentWeek) return null;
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

  void _locateRoomOnMap(String room) {
    if (!kMapFeatureEnabled) {
      _showToast('校园地图升级维护中，暂未开放');
      return;
    }
    final place = placeForRoom(room);
    if (place == null) {
      _showToast('未在校园地图找到【$room】对应楼栋');
      return;
    }
    MapFocus.focus(place);
  }

  void _locateCourseOnMap(Course course) => _locateRoomOnMap(course.room);

  void _locateExamOnMap(ScheduledExam item) => _locateRoomOnMap(item.exam.room);

  void _showExamDetailModal(ScheduledExam item) {
    showExamDetailModal(
      context,
      exam: item.exam,
      onLocateOnMap: item.exam.room.isEmpty
          ? null
          : () => _locateExamOnMap(item),
    );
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

  void _openScheduleExport() {
    if ((_account ?? '').isEmpty && !_auth.isLoggedIn) {
      showAuthToast(context, AuthGate.jwgl);
      return;
    }
    unawaited(
      showScheduleExportSheet(
        context,
        isViewingHistoryTerm: !_isViewingCurrentTerm,
      ),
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
                      isCurrentTerm: _isViewingCurrentTerm,
                      termMenuOpen: _termMenuOpen,
                      termAnchorKey: _termAnchorKey,
                      onOpenTermMenu: _account?.isNotEmpty == true
                          ? _openTermMenu
                          : null,
                      onBackToCurrentTerm: _backToCurrentTerm,
                      termLabel:
                          _viewingTerm?.label ??
                          (CalendarService.instance.termLabel.isNotEmpty
                              ? CalendarService.instance.termLabel
                              : (_currentSnapshot?.termLabel ?? '本学期')),
                      weekMenuOpen: _weekMenuOpen,
                      weekAnchorKey: _weekAnchorKey,
                      onOpenWeekMenu: _openWeekMenu,
                      onBackToCurrentWeek: () => _goWeek(_currentWeek),
                      onOpenMap: showMapShortcut ? _openMap : null,
                      onExportSchedule: _openScheduleExport,
                      maxWeek: _maxWeek,
                      onPrevWeek: () => _goWeek(_selectedWeek - 1),
                      onNextWeek: () => _goWeek(_selectedWeek + 1),
                    );
                  },
                ),
                // 同步中不再另画一条红进度线：下拉刷新已经有圆环，
                // 空态按钮自己会变成菊花，两处同时转反而像卡住
                Expanded(
                  child: _activeSnapshot != null
                      ? KeyedSubtree(
                          key: ValueKey(_viewingTerm?.id),
                          child: _scheduleGrid(),
                        )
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
    final String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _weekAnchorKey,
        items: <FilterOption>[
          for (var week = 1; week <= _maxWeek; week++)
            FilterOption(
              value: '$week',
              label: _weekOptionLabel(week),
              selected: week == _selectedWeek,
            ),
        ],
        // 「第3周」这种锚点只有一百来像素，面板再窄就放不下「（本周）」
        minWidth: 172,
        // 面板露 6 行（kFilterPanelRows）：打开时把选中周滚到第 3 行位置，上下都留一点上下文
        initialScrollOffset: _panelOffset(_selectedWeek - 1),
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
      currentMinute: _activeMinute(),
      // 周末列由每一页按自己那周的课程决定（见 ScheduleGrid.visibleDaysOf）
      displayedWeek: _selectedWeek,
      currentWeek: _isViewingCurrentTerm ? _currentWeek : -1,
      isToday: _isToday,
      dateForDay: _dateForDay,
      onRefresh: () => _viewingTerm == null
          ? _refresh()
          : _selectTerm(_viewingTerm!, refresh: true),
      onCourseTap: _showCourseDetailModal,
      onCourseLongPress: _locateCourseOnMap,
      onExamTap: _showExamDetailModal,
      onExamLongPress: _locateExamOnMap,
      jumpAnimation: _jumpController,
      jumpFromWeek: _jumpFromWeek,
      jumpDirection: _jumpDirection,
      periodWidth: _periodWidth,
      headerHeight: _headerHeight,
    );
  }

  String _weekOptionLabel(int week) {
    final examCount = _examsByWeek[week]?.length ?? 0;
    final isCur = _isViewingCurrentTerm && week == _currentWeek;
    if (examCount > 0 && isCur) {
      return '第$week周（本周 · $examCount场考试）';
    }
    if (examCount > 0) {
      return '第$week周 · $examCount场考试';
    }
    return isCur ? '第$week周（本周）' : '第$week周';
  }

  /// 某一周的课表数据（`PageView` 只对实际构建的页调用）。
  WeekPage _pageOf(int week) {
    final courses = (_activeSnapshot?.courses ?? const <Course>[])
        .where((c) => c.activeInWeek(week))
        .toList();
    return WeekPage(
      week: week,
      courses: courses,
      exams: _examsByWeek[week] ?? const <ScheduledExam>[],
      themeMap: _themeMapFor(_activeSnapshot, week),
      isCurrentWeek: _isViewingCurrentTerm && week == _currentWeek,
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
