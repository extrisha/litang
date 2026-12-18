import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/app_exception.dart';
import '../../data/auth/cas_client.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/auth/xuegong_auth.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/chaoxing/chaoxing_auth.dart';
import '../../data/chaoxing/chaoxing_client.dart';
import '../../data/course_name.dart';
import '../../data/jwc/course_api.dart';
import '../../data/jwc/course_repository.dart';
import '../../data/jwc/exam_repository.dart';
import '../../data/life_cache.dart';
import '../../data/lms/rollcall_api.dart';
import '../../data/lms/todo_api.dart';
import '../../data/lms/tronclass_auth.dart';
import '../../data/request_guard.dart';
import '../../data/sign/sign_target.dart';
import '../../services/reminder_service.dart';
import '../../widgets/auth_gate.dart';
import 'life_chaoxing_controller.dart';
import 'life_course_controller.dart';
import 'life_dorm_controller.dart';

/// 「校园服务」页里可以独立刷新的三块教务数据。
enum LifeSlice { rollcalls, todos, exams }

/// 「校园服务」页的全局业务与生命周期协调器。
///
/// 统一托管教务账号切换、冷启动恢复与并发下拉刷新，并组合学习通、课程目录、
/// 宿舍电费三个独立切片控制器；UI 导航、弹窗和轻提示仍留给页面与 `LifeActions`。
class LifeController extends ChangeNotifier {
  LifeController({
    JwglAuth? auth,
    required Future<bool> Function() promptChaoxingLogin,
    Future<bool> Function()? ensureTronLoggedInOverride,
    Future<bool> Function()? ensureChaoxingSessionOverride,
    ChaoxingClient? Function()? cxClientOverride,
    this._fetchRollcallsOverride,
    this._fetchTodosOverride,
    this._fetchExamsOverride,
    this._syncHomeworkRemindersOverride,
    this._loadCourseCacheOverride,
    this._refreshTimetableOverride,
    Future<List<LmsCourseInfo>> Function()? fetchTronCoursesOverride,
    LifeDormController? dormController,
  }) : _auth = auth ?? JwglAuth.instance,
       _ensureTronLoggedInOverride = ensureTronLoggedInOverride {
    chaoxing = LifeChaoxingController(
      auth: _auth,
      promptLogin: promptChaoxingLogin,
      ensureCurrentCourseNames: ensureCurrentCourseNames,
      timetableNamesGetter: () => _timetableNames,
      onAutoLoginCompleted: () {
        if (courses.showChaoxingCourses) {
          unawaited(courses.load(force: true));
        }
      },
      ensureSessionOverride: ensureChaoxingSessionOverride,
      clientOverride: cxClientOverride,
    );
    courses = LifeCourseController(
      auth: _auth,
      currentTermGetter: () => _currentTerm,
      ensureCurrentCourseNames: ensureCurrentCourseNames,
      timetableNamesGetter: () => _timetableNames,
      timetableTeacherGetter: (cleanName) => _timetableTeachers[cleanName],
      cxCoursesGetter: () => chaoxing.courses,
      cxCoursesSetter: chaoxing.setCourses,
      ensureTronLoggedInOverride: ensureTronLoggedInOverride,
      ensureChaoxingSessionOverride: ensureChaoxingSessionOverride,
      cxClientOverride: cxClientOverride,
      fetchTronCoursesOverride: fetchTronCoursesOverride,
    );
    dorm = dormController ?? LifeDormController(auth: _auth);

    chaoxing.addListener(_onChildChanged);
    courses.addListener(_onChildChanged);
    dorm.addListener(_onChildChanged);

    _lastAuthStudentId = _auth.studentId;
    _auth.addListener(_onAuthChanged);
    ExamRepository.changes.addListener(_onExamsChanged);
  }

  final JwglAuth _auth;
  final Future<bool> Function()? _ensureTronLoggedInOverride;
  final Future<List<Rollcall>> Function(CasClient client)?
  _fetchRollcallsOverride;
  final Future<List<LmsTodo>> Function(CasClient client)? _fetchTodosOverride;
  final Future<List<LmsExam>> Function(CasClient client, String termId)?
  _fetchExamsOverride;
  final Future<void> Function(CasClient client, List<LmsTodo> todos)?
  _syncHomeworkRemindersOverride;
  final Future<CourseSnapshot?> Function()? _loadCourseCacheOverride;
  final Future<CourseSnapshot> Function(CasClient client)?
  _refreshTimetableOverride;

  late final LifeChaoxingController chaoxing;
  late final LifeCourseController courses;
  late final LifeDormController dorm;

  bool _loading = false;

  /// 将「未登录教务 / 一网畅学登录失败 / 签到接口异常」三种错误语义拆开，
  /// UI 仍按原版面展示在签到卡片，但登录问题会走 AuthAwareErrorState 直接给登录入口。
  String? _authError;
  String? _tronclassError;
  String? _rollcallError;

  List<Rollcall> _rollcalls = const <Rollcall>[];
  List<LmsTodo> _todos = const <LmsTodo>[];
  List<LmsExam> _exams = const <LmsExam>[];
  String? _todosError;
  String? _examsError;
  String _currentTerm = '';
  String _snapshotTermId = '';

  final Set<String> _timetableNames = <String>{};
  final Map<String, String> _timetableTeachers = <String, String>{};

  /// 整页级代次（登录态 / bootstrap / warmup）。
  final RequestGuard _lifeGuard = RequestGuard();
  final RequestGuard _refreshGuard = RequestGuard();

  /// 三块教务数据各自的代次：卡片各自重试时互不影响。
  final RequestGuard _rollcallsGuard = RequestGuard();
  final RequestGuard _todosGuard = RequestGuard();
  final RequestGuard _examsGuard = RequestGuard();

  Future<void>? _ensuringCourseNames;
  CasClient? _ensuringCourseNamesClient;

  String? _lastAuthStudentId;
  bool _bootstrapped = false;
  bool _disposed = false;

  bool get loading => _loading;
  String? get authError => _authError;
  String? get tronclassError => _tronclassError;
  String? get rollcallError => _rollcallError;

  /// 签到卡展示的错误：优先级 未登录教务 > 一网畅学登录失败 > 刷新异常。
  String? get rollcallDisplayError =>
      _authError ?? _tronclassError ?? _rollcallError;

  List<Rollcall> get rollcalls => _rollcalls;
  List<LmsTodo> get todos => _todos;
  List<LmsExam> get exams => _exams;
  String? get todosError => _todosError;
  String? get examsError => _examsError;
  String get currentTerm => _currentTerm;
  Set<String> get timetableNames => _timetableNames;

  List<SignTarget> get signTargets => <SignTarget>[
    for (final rollcall in _rollcalls) SignTarget.fromRollcall(rollcall),
    for (final activity in chaoxing.activities)
      SignTarget.fromActivity(activity),
  ];

  void _onChildChanged() {
    _notify();
  }

  void _onExamsChanged() {
    if (_disposed) return;
    final account = _auth.activeAccount;
    if (account.isEmpty) return;
    final termId = _lifeTermId;
    final authGen = _auth.generation;
    unawaited(
      ExamRepository.loadCache(termId: termId, username: account).then((
        cached,
      ) {
        if (_disposed ||
            cached == null ||
            _auth.generation != authGen ||
            (_auth.activeAccount.isNotEmpty &&
                _auth.activeAccount != account)) {
          return;
        }
        if (listEquals(_exams, cached)) {
          return;
        }
        _exams = cached;
        _examsError = null;
        _notify();
      }),
    );
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 给 `LifeActions` 用的整页忙开关。
  void setBusy(bool busy) {
    if (_disposed || _loading == busy) {
      return;
    }
    _loading = busy;
    _notify();
  }

  /// 初始化入口（页面 initState 后调用一次）。
  Future<void> bootstrap() async {
    try {
      await _bootstrapInner();
    } catch (e, stack) {
      debugPrint('[bootstrap] 初始化失败: $e\n$stack');
      if (!_disposed) {
        _tronclassError = '初始化失败';
        _notify();
      }
    } finally {
      _bootstrapped = true;
    }
  }

  /// 换教务账号或登出时清空上个账号的状态并使所有在途请求失效。
  void _onAuthChanged() {
    final prev = _lastAuthStudentId;
    final id = _auth.studentId;
    if (id == prev) {
      return;
    }
    _lastAuthStudentId = id;
    if (prev != null &&
        prev.isNotEmpty &&
        identical(_auth, JwglAuth.instance)) {
      unawaited(XuegongAuth.instance.clear());
      unawaited(TronclassAuth.instance.clear());
      unawaited(ChaoxingAuth.instance.logout());
    }
    _lifeGuard.invalidate();
    _refreshGuard.invalidate();
    _rollcallsGuard.invalidate();
    _todosGuard.invalidate();
    _examsGuard.invalidate();
    _ensuringCourseNames = null;
    _ensuringCourseNamesClient = null;
    final wasLoading = _loading;
    _loading = false;
    if (_disposed) {
      return;
    }
    if (!_bootstrapped) {
      if (wasLoading) {
        _notify();
      }
      return;
    }
    _timetableNames.clear();
    _timetableTeachers.clear();
    _rollcalls = const <Rollcall>[];
    _todos = const <LmsTodo>[];
    _exams = const <LmsExam>[];
    _examsError = null;
    _todosError = null;
    _snapshotTermId = '';
    _loading = false;
    _authError = null;
    _tronclassError = null;
    _rollcallError = null;
    chaoxing.reset();
    courses.reset();
    dorm.reset();
    _notify();
    if (id == null || id.isEmpty) {
      return;
    }
    unawaited(warmupAfterLogin(id));
  }

  Future<void> _bootstrapInner() async {
    final snapshotFuture =
        _loadCourseCacheOverride?.call() ?? CourseRepository.loadCache();

    // 先读本地账号与缓存再联网恢复会话，断网或弱网启动时首帧就能看到旧数据。
    var username = _auth.activeAccount;
    if (username.isEmpty) {
      username = await _auth.resolveLocalAccount();
      if (_disposed) return;
    }
    if (username.isNotEmpty) {
      await restoreCachedLifeData(username);
      if (_disposed) return;
    }

    final snapshot = await snapshotFuture;
    if (_disposed) {
      return;
    }
    _applyTimetableSnapshot(snapshot);

    if (!_auth.isLoggedIn) {
      await _auth.restore();
      if (_disposed) return;
    }
    final restoredUser = _auth.savedUsername;
    if (restoredUser.isNotEmpty && restoredUser != username) {
      username = restoredUser;
      await restoreCachedLifeData(username);
      if (_disposed) return;
    }

    var ok =
        await (_ensureTronLoggedInOverride?.call() ??
            TronclassAuth.instance.ensureLoggedIn());
    if (!ok) {
      await _auth.ensureSession();
      ok =
          await (_ensureTronLoggedInOverride?.call() ??
              TronclassAuth.instance.ensureLoggedIn());
    }
    if (_disposed) {
      return;
    }

    if (!ok) {
      if (!_auth.isLoggedIn) {
        _authError = AuthGate.jwgl.message;
      } else {
        _tronclassError = '一网畅学登录失败，点「重试」重新登录';
      }
      _notify();
    }

    // 签到 / 学习通 / 课程互不依赖，并发静默拉取
    await Future.wait<void>(<Future<void>>[
      _guardTask(refresh),
      _guardTask(() => chaoxing.refresh()),
      _guardTask(() => courses.load()),
    ]);
    if (_disposed) {
      return;
    }

    final dormUser = _auth.savedUsername.isNotEmpty
        ? _auth.savedUsername
        : username;
    await dorm.restoreOnBootstrap(
      dormUser,
      canFetch: _auth.client != null || _auth.hasSavedPassword,
    );
  }

  /// 登录 / 换账号后的固定预热顺序：课表 -> 一网畅学 -> 学习通 -> 电费。
  Future<void> warmupAfterLogin(String id) async {
    final client = _auth.client;
    if (client == null) {
      return;
    }
    final requestId = _lifeGuard.begin();
    bool stillActive() =>
        !_disposed && _lifeGuard.isCurrent(requestId) && _auth.studentId == id;

    _loading = true;
    _notify();
    var refreshTookOver = false;
    try {
      try {
        final snapshot =
            await (_refreshTimetableOverride?.call(client) ??
                CourseRepository.refresh(client));
        if (!stillActive()) {
          return;
        }
        _applyTimetableSnapshot(snapshot);
      } catch (_) {
        // 课表失败不阻断后续；ensureCurrentCourseNames 还会再兜一次
      }
      if (!stillActive()) {
        return;
      }

      await restoreCachedLifeData(id);
      if (!stillActive()) {
        return;
      }
      refreshTookOver = true;
      await refresh(force: true);
      if (!stillActive()) {
        return;
      }
    } finally {
      if (!refreshTookOver && !_disposed && _lifeGuard.isCurrent(requestId)) {
        _loading = false;
        _notify();
      }
    }

    if (!courses.showChaoxingCourses) {
      await courses.load(force: true);
      if (!stillActive()) {
        return;
      }
    }

    await chaoxing.refresh(
      withWorks: true,
      autoLogin: true,
      allowVisibleFallback: false,
    );
    if (!stillActive()) {
      return;
    }

    if (courses.showChaoxingCourses) {
      await courses.load(force: true);
      if (!stillActive()) {
        return;
      }
    }

    await dorm.load(force: true);
  }

  /// 一键刷新：签到 / 待办 / 考试 / 学习通 / 课程 / 电费并发拉一遍。
  Future<void> refreshAllServices() async {
    Future<void> isolated(String name, Future<void> Function() run) async {
      try {
        await run();
      } on Object catch (e, stack) {
        debugPrint('[life] $name 刷新失败: $e\n$stack');
      }
    }

    await Future.wait<void>(<Future<void>>[
      isolated('教务/签到', () => refresh(force: true)),
      isolated('学习通', () => chaoxing.refresh(withWorks: true, autoLogin: true)),
      isolated('课程', () => courses.load(force: true)),
      isolated('电费', () => dorm.load(force: true)),
    ]);
  }

  /// 冷启动贴缓存（仅在对应列表仍为空时填充，避免覆盖已经拿到的实时数据）。
  Future<void> restoreCachedLifeData(String username) async {
    final authGen = _auth.generation;
    final results = await Future.wait<Object?>(<Future<Object?>>[
      LifeCache.readTodos(username: username),
      LifeCache.readExams(username: username, termId: _lifeTermId),
      LifeCache.readRollcalls(username: username),
    ]);
    final current = _auth.activeAccount;
    if (_disposed ||
        _auth.generation != authGen ||
        (current.isNotEmpty && current != username)) {
      return;
    }
    final todos = results[0] as List<LmsTodo>?;
    final exams = results[1] as List<LmsExam>?;
    final rollcalls = results[2] as List<Rollcall>?;
    if (todos == null && exams == null && rollcalls == null) {
      return;
    }
    var changed = false;
    if (todos != null && _todos.isEmpty) {
      _todos = todos;
      changed = true;
    }
    if (exams != null && _exams.isEmpty) {
      _exams = exams;
      changed = true;
    }
    if (rollcalls != null && _rollcalls.isEmpty) {
      _rollcalls = rollcalls;
      changed = true;
    }
    if (changed) {
      _notify();
    }
  }

  /// 刷新三块教务数据（并发 + 各自独立代次保护）。
  Future<void> refresh({bool force = false}) async {
    if (_loading && !force) {
      return;
    }
    if (!_auth.isLoggedIn) {
      if (!_disposed) {
        _authError = AuthGate.jwgl.message;
        _tronclassError = null;
        _rollcallError = null;
        _notify();
      }
      return;
    }
    final requestId = _refreshGuard.begin();
    final user = _auth.savedUsername;
    bool isCurrent() =>
        !_disposed &&
        _refreshGuard.isCurrent(requestId) &&
        _auth.savedUsername == user;

    _loading = true;
    _notify();
    try {
      await (_ensureTronLoggedInOverride?.call() ??
          TronclassAuth.instance.ensureLoggedIn());
      if (!isCurrent()) {
        return;
      }

      final results = await Future.wait<bool>(<Future<bool>>[
        refreshSlice(LifeSlice.rollcalls),
        refreshSlice(LifeSlice.todos),
        refreshSlice(LifeSlice.exams),
      ]);
      if (!isCurrent()) {
        return;
      }

      if (results.every((ok) => ok)) {
        _authError = null;
        _tronclassError = null;
        _rollcallError = null;
        _notify();
      } else if (_todosError != null &&
          _examsError != null &&
          _todos.isEmpty &&
          _exams.isEmpty) {
        _todosError = '学习数据拉取失败，请稍后重试';
        _notify();
      }

      final client = _auth.client;
      if (client != null) {
        unawaited(_syncHomeworkReminders(client, _todos));
      }
    } catch (e) {
      if (isCurrent()) {
        _rollcallError = e is AppException ? e.message : '签到信息拉取失败，请稍后重试';
        _notify();
      }
    } finally {
      if (!_disposed && _refreshGuard.isCurrent(requestId)) {
        _loading = false;
        _notify();
      }
    }
  }

  /// 刷一块教务数据，返回是否成功。失败时保留旧数据。
  Future<bool> refreshSlice(LifeSlice slice) async {
    final client = _auth.client;
    if (client == null) {
      return false;
    }
    final user = _auth.savedUsername;
    final guard = switch (slice) {
      LifeSlice.rollcalls => _rollcallsGuard,
      LifeSlice.todos => _todosGuard,
      LifeSlice.exams => _examsGuard,
    };
    final requestId = guard.begin();
    bool isCurrent() =>
        !_disposed && guard.isCurrent(requestId) && _auth.savedUsername == user;

    try {
      switch (slice) {
        case LifeSlice.rollcalls:
          final list =
              await (_fetchRollcallsOverride?.call(client) ??
                  RollcallApi(client).fetchOngoing());
          if (!isCurrent()) {
            return false;
          }
          _rollcalls = list;
          _notify();
          unawaited(LifeCache.writeRollcalls(list, username: user));
        case LifeSlice.todos:
          final list =
              await (_fetchTodosOverride?.call(client) ??
                  LmsApi(client).fetchTodos());
          if (!isCurrent()) {
            return false;
          }
          _todos = list;
          _todosError = null;
          _notify();
          unawaited(LifeCache.writeTodos(list, username: user));
        case LifeSlice.exams:
          final termId = _lifeTermId;
          final override = _fetchExamsOverride;
          final List<LmsExam> list;
          if (override != null) {
            list = await override(client, termId);
            if (!isCurrent()) {
              return false;
            }
            _exams = list;
            _examsError = null;
            _notify();
            unawaited(
              LifeCache.writeExams(list, username: user, termId: termId),
            );
            ExamRepository.notifyChanged();
          } else {
            list = await ExamRepository.refresh(
              client,
              termId: termId,
              auth: _auth,
              allowReauth: true,
              syncReminders: true,
            );
            if (!isCurrent()) {
              return false;
            }
            _exams = list;
            _examsError = null;
            _notify();
          }
      }
      return true;
    } catch (e) {
      // 签到失败保持静默：卡片只表达"有没有正在进行的签到"，
      // 网络抖动时保留旧列表即可，不必弹错误。
      debugPrint('[life] $slice 拉取失败: $e');
      if (isCurrent() && slice != LifeSlice.rollcalls) {
        final reason = e is AppException ? e.message : '请检查网络后重试';
        if (slice == LifeSlice.todos) {
          _todosError = '待办拉取失败：$reason';
        } else {
          _examsError = '考试安排拉取失败：$reason';
        }
        _notify();
      }
      return false;
    }
  }

  /// 一网畅学登录失败或会话失效时的重试入口。
  Future<void> retryTronclass() async {
    if (_loading) {
      return;
    }
    if (!_auth.isLoggedIn) {
      _authError = AuthGate.jwgl.message;
      _tronclassError = null;
      _rollcallError = null;
      _notify();
      return;
    }
    final requestId = _refreshGuard.begin();
    final user = _auth.savedUsername;
    bool isCurrent() =>
        !_disposed &&
        _refreshGuard.isCurrent(requestId) &&
        _auth.savedUsername == user;

    _authError = null;
    _tronclassError = null;
    _rollcallError = null;
    _loading = true;
    _notify();
    try {
      await _auth.reauthenticate();
      if (!isCurrent()) {
        return;
      }
      final ok =
          await (_ensureTronLoggedInOverride?.call() ??
              TronclassAuth.instance.ensureLoggedIn());
      if (!isCurrent()) {
        return;
      }
      if (!ok) {
        _tronclassError = '一网畅学登录失败，请先到「我的」重新登录教务';
        _notify();
        return;
      }
      await refresh(force: true);
    } finally {
      if (!_disposed && _refreshGuard.isCurrent(requestId) && _loading) {
        _loading = false;
        _notify();
      }
    }
  }

  /// 刷新待办卡片关联的两个数据源（一网畅学待办 + 学习通作业/考试）。
  Future<void> retryTodos() async {
    await Future.wait<void>(<Future<void>>[
      refreshSlice(LifeSlice.todos).then((_) {}),
      chaoxing.refresh(withWorks: true),
    ]);
  }

  /// 确保当前学期的课表课程名基准已就绪；并发调用复用同一次请求。
  Future<void> ensureCurrentCourseNames() {
    if (_timetableNames.isNotEmpty) {
      return Future<void>.value();
    }
    final client = _auth.client;
    if (client == null) {
      return Future<void>.value();
    }
    final inFlight = _ensuringCourseNames;
    if (inFlight != null && identical(_ensuringCourseNamesClient, client)) {
      return inFlight;
    }
    final future = _fetchCurrentCourseNames(client).whenComplete(() {
      if (identical(_ensuringCourseNamesClient, client)) {
        _ensuringCourseNames = null;
        _ensuringCourseNamesClient = null;
      }
    });
    _ensuringCourseNames = future;
    _ensuringCourseNamesClient = client;
    return future;
  }

  Future<void> _fetchCurrentCourseNames(CasClient client) async {
    try {
      final snapshot =
          await (_refreshTimetableOverride?.call(client) ??
              CourseRepository.refresh(client));
      if (_disposed || !identical(_auth.client, client)) {
        return;
      }
      _applyTimetableSnapshot(snapshot);
    } catch (_) {
      // 课表失败时再试一网畅学当前课程
    }
    if (_timetableNames.isNotEmpty ||
        _disposed ||
        !identical(_auth.client, client)) {
      return;
    }
    try {
      final list = await LmsApi(client).fetchCourseInfos();
      if (_disposed || !identical(_auth.client, client)) {
        return;
      }
      _timetableNames.addAll(
        list.map((c) => CourseName.clean(c.name)).where((n) => n.isNotEmpty),
      );
    } catch (_) {
      // 两边都失败就只能不过滤，至少别把课程藏起来
    }
  }

  void _applyTimetableSnapshot(CourseSnapshot? snapshot) {
    if (snapshot == null) {
      return;
    }
    _snapshotTermId = LmsApi.termIdFromCodes(snapshot.xnm, snapshot.xqm);
    _currentTerm =
        CalendarService.instance.currentTerm?.id ??
        (snapshot.termLabel.isNotEmpty ? snapshot.termLabel : _currentTerm);
    _timetableNames.clear();
    _timetableTeachers.clear();
    for (final course in snapshot.courses) {
      final name = CourseName.clean(course.name);
      if (name.isEmpty) {
        continue;
      }
      _timetableNames.add(name);
      final teacher = course.teacher;
      if (teacher != null && teacher.isNotEmpty) {
        _timetableTeachers[name] = teacher;
      }
    }
  }

  String get _lifeTermId {
    if (_snapshotTermId.isNotEmpty) {
      return _snapshotTermId;
    }
    final id = CalendarService.instance.termId;
    if (id.isNotEmpty) {
      return id;
    }
    if (_currentTerm.isNotEmpty) {
      return _currentTerm;
    }
    return CalendarService.fallbackTermId();
  }

  Future<void> _syncHomeworkReminders(
    CasClient client,
    List<LmsTodo> todos,
  ) async {
    try {
      if (_syncHomeworkRemindersOverride != null) {
        await _syncHomeworkRemindersOverride(client, todos);
        return;
      }
      final submitted = await ReminderService.instance.fetchSubmittedIds(
        client,
        todos,
      );
      await ReminderService.instance.syncHomework(
        todos: todos,
        submittedActivityIds: submitted,
      );
    } catch (e) {
      debugPrint('[reminders] 同步失败: $e');
    }
  }

  static Future<void> _guardTask(Future<void> Function() task) async {
    try {
      await task();
    } catch (e, stack) {
      debugPrint('[bootstrap] 任务失败: $e\n$stack');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _lifeGuard.invalidate();
    _refreshGuard.invalidate();
    _rollcallsGuard.invalidate();
    _todosGuard.invalidate();
    _examsGuard.invalidate();
    ExamRepository.changes.removeListener(_onExamsChanged);
    _auth.removeListener(_onAuthChanged);
    chaoxing
      ..removeListener(_onChildChanged)
      ..dispose();
    courses
      ..removeListener(_onChildChanged)
      ..dispose();
    dorm
      ..removeListener(_onChildChanged)
      ..dispose();
    super.dispose();
  }
}
