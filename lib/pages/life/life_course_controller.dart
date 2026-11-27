import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/chaoxing/chaoxing_auth.dart';
import '../../data/chaoxing/chaoxing_cache.dart';
import '../../data/chaoxing/chaoxing_client.dart';
import '../../data/course_name.dart';
import '../../data/lms/course_info_cache.dart';
import '../../data/lms/course_visit_history.dart';
import '../../data/lms/todo_api.dart';
import '../../data/lms/tronclass_auth.dart';
import '../../data/request_guard.dart';
import '../../widgets/auth_gate.dart';

/// 校园服务页「课程信息」切片（支持一网畅学 / 学习通数据源切换与最近访问置顶）。
class LifeCourseController extends ChangeNotifier {
  LifeCourseController({
    JwglAuth? auth,
    required this._currentTermGetter,
    required this._ensureCurrentCourseNames,
    required this._timetableNamesGetter,
    required this._timetableTeacherGetter,
    required this._cxCoursesGetter,
    required this._cxCoursesSetter,
    this._ensureTronLoggedInOverride,
    this._ensureChaoxingSessionOverride,
    this._cxClientOverride,
    this._fetchTronCoursesOverride,
  }) : _auth = auth ?? JwglAuth.instance;

  final JwglAuth _auth;
  final String Function() _currentTermGetter;
  final Future<void> Function() _ensureCurrentCourseNames;
  final Set<String> Function() _timetableNamesGetter;
  final String? Function(String cleanName) _timetableTeacherGetter;
  final List<ChaoxingCourse> Function() _cxCoursesGetter;
  final void Function(List<ChaoxingCourse>) _cxCoursesSetter;
  final Future<bool> Function()? _ensureTronLoggedInOverride;
  final Future<bool> Function()? _ensureChaoxingSessionOverride;
  final ChaoxingClient? Function()? _cxClientOverride;
  final Future<List<LmsCourseInfo>> Function()? _fetchTronCoursesOverride;

  final RequestGuard _guard = RequestGuard();

  bool _showChaoxingCourses = false;
  bool _loading = false;
  String? _error;
  List<LmsCourseInfo> _courseInfos = const <LmsCourseInfo>[];
  List<String> _recentCourseIds = const <String>[];
  String? _courseRequestKey;
  bool _disposed = false;

  bool get showChaoxingCourses => _showChaoxingCourses;
  bool get loading => _loading;
  String? get error => _error;
  List<LmsCourseInfo> get courseInfos => _courseInfos;

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 加载当前选定来源（一网畅学 / 学习通）的本学期课程列表。
  Future<void> load({bool force = false}) async {
    final currentTerm = _currentTermGetter();
    final termKey = currentTerm.isNotEmpty
        ? currentTerm
        : CalendarService.fallbackTermId();
    final source = _showChaoxingCourses ? 'chaoxing' : 'tronclass';
    final cacheUser = _auth.savedUsername;
    final requestKey = '$cacheUser|$source|$termKey';
    if (_courseRequestKey == requestKey && !force) {
      return;
    }
    _courseRequestKey = requestKey;
    final requestId = _guard.begin();
    bool isCurrent() =>
        !_disposed &&
        _guard.isCurrent(requestId) &&
        _auth.savedUsername == cacheUser &&
        _showChaoxingCourses == (source == 'chaoxing');
    if (!isCurrent()) {
      return;
    }
    _loading = true;
    _error = null;
    _notify();

    var silent = false;
    try {
      try {
        final recent = await CourseVisitHistory.load(cacheUser, source);
        if (!isCurrent()) {
          return;
        }
        _recentCourseIds = recent;
        if (source == 'chaoxing' && _cxCoursesGetter().isEmpty) {
          final cached = await ChaoxingCache.read(cacheUser);
          if (!isCurrent()) {
            return;
          }
          _cxCoursesSetter(cached?.courses ?? const <ChaoxingCourse>[]);
        }
      } catch (e) {
        debugPrint('[life_course] 读取访问历史/超星缓存失败: $e');
      }

      // 缓存优先：有缓存先渲染；缓存过期就不显示加载态、后台静默刷一遍
      if (!force) {
        try {
          final cached = await CourseInfoCache.load(
            termKey,
            source,
            username: cacheUser,
          );
          if (!isCurrent()) {
            return;
          }
          if (cached != null) {
            _courseInfos = CourseVisitHistory.sort(cached, _recentCourseIds);
            _loading = false;
            _error = null;
            _notify();
            final fresh = await CourseInfoCache.isFresh(
              termKey,
              source,
              username: cacheUser,
            );
            if (!isCurrent()) {
              return;
            }
            if (fresh &&
                (source == 'tronclass' || _cxCoursesGetter().isNotEmpty)) {
              _courseRequestKey = null;
              return;
            }
            silent = true;
          }
        } catch (e) {
          debugPrint('[life_course] 读取课程缓存失败: $e');
        }
      }

      if (source == 'tronclass') {
        if (!_auth.isLoggedIn) {
          await _auth.restore();
        }
        await (_ensureTronLoggedInOverride?.call() ??
            TronclassAuth.instance.ensureLoggedIn());
        if (!isCurrent()) {
          return;
        }
        final client = _auth.client;
        if (client == null) {
          if (!silent && !_disposed) {
            _error = AuthGate.jwgl.message;
            _notify();
          }
          return;
        }
        final list =
            await (_fetchTronCoursesOverride?.call() ??
                LmsApi(client).fetchCourseInfos());
        if (!isCurrent()) {
          return;
        }
        final filtered = list
            .where((c) => _isCurrentCourse(c.name, c.termCode))
            .map(
              (c) => LmsCourseInfo(
                id: c.id,
                name: c.name,
                teacher: c.teacher.isNotEmpty
                    ? c.teacher
                    : (_timetableTeacherGetter(CourseName.clean(c.name)) ?? ''),
                termCode: c.termCode,
              ),
            )
            .toList();
        if (isCurrent()) {
          _courseInfos = CourseVisitHistory.sort(filtered, _recentCourseIds);
          _notify();
          await CourseInfoCache.save(
            termKey,
            source,
            filtered,
            username: cacheUser,
          );
        }
      } else {
        final cxAuth = ChaoxingAuth.instance;
        final hadSession = _cxClientOverride != null || cxAuth.isLoggedIn;
        if (!hadSession) {
          await cxAuth.restore();
        }
        if (!await (_ensureChaoxingSessionOverride?.call() ??
            cxAuth.ensureSession())) {
          if (isCurrent() && !silent) {
            if (_courseInfos.isEmpty) {
              _courseInfos = const <LmsCourseInfo>[];
            }
            _error = hadSession
                ? AuthGate.chaoxing.expiredMessage
                : AuthGate.chaoxing.message;
            _notify();
          }
          return;
        }
        if (!isCurrent()) {
          return;
        }
        final client = _cxClientOverride?.call() ?? cxAuth.client;
        if (client == null) {
          if (isCurrent() && !silent) {
            _error = AuthGate.chaoxing.expiredMessage;
            _notify();
          }
          return;
        }
        final cxCourses = _cxCoursesGetter();
        final courses = cxCourses.isNotEmpty
            ? cxCourses
            : await client.fetchCourses();
        // 学习通列表没有 termCode，用本学期课表课程名过滤掉往期课程
        await _ensureCurrentCourseNames();
        if (!isCurrent()) {
          return;
        }
        final timetableNames = _timetableNamesGetter();
        final filtered = courses
            .where(
              (c) =>
                  timetableNames.isEmpty ||
                  timetableNames.contains(CourseName.clean(c.name)),
            )
            .map(
              (c) => LmsCourseInfo(
                id: c.courseId,
                name: c.name,
                teacher: c.teacher.isNotEmpty
                    ? c.teacher
                    : (_timetableTeacherGetter(CourseName.clean(c.name)) ?? ''),
                termCode: '',
              ),
            )
            .toList();
        if (isCurrent()) {
          _cxCoursesSetter(courses);
          _courseInfos = CourseVisitHistory.sort(filtered, _recentCourseIds);
          _notify();
          await CourseInfoCache.save(
            termKey,
            source,
            filtered,
            username: cacheUser,
          );
          await ChaoxingCache.writeCourses(cacheUser, courses);
        }
      }
    } catch (e) {
      // 静默刷新失败就保持缓存内容，不打扰用户
      if (isCurrent() && !silent) {
        _error = e is AppException ? e.message : '课程信息拉取失败';
        _notify();
      }
    } finally {
      if (isCurrent()) {
        _courseRequestKey = null;
        _loading = false;
        _notify();
      }
    }
  }

  /// 切换一网畅学 / 学习通数据源，清空旧列表并立即加载目标源。
  void toggleSource() {
    _showChaoxingCourses = !_showChaoxingCourses;
    _courseInfos = const <LmsCourseInfo>[];
    _error = null;
    _notify();
    unawaited(load());
  }

  /// 记录一次课程点击：把该课程置顶并异步持久化到最近访问记录。
  void recordVisit(String courseId) {
    final username = _auth.savedUsername;
    final source = _showChaoxingCourses ? 'chaoxing' : 'tronclass';
    _recentCourseIds = CourseVisitHistory.promote(_recentCourseIds, courseId);
    _courseInfos = CourseVisitHistory.sort(_courseInfos, _recentCourseIds);
    _notify();
    unawaited(CourseVisitHistory.record(username, source, courseId));
  }

  /// 退出或切换账号时清空状态、请求去重键，并使在途请求失效。
  void reset() {
    _guard.invalidate();
    _courseRequestKey = null;
    _loading = false;
    _error = null;
    _courseInfos = const <LmsCourseInfo>[];
    _recentCourseIds = const <String>[];
    _notify();
  }

  bool _isCurrentCourse(String name, String termCode) {
    final clean = CourseName.clean(name);
    final timetableNames = _timetableNamesGetter();
    if (timetableNames.isNotEmpty && timetableNames.contains(clean)) {
      return true;
    }
    final currentTerm = _currentTermGetter();
    final effectiveTerm = currentTerm.isNotEmpty
        ? currentTerm
        : CalendarService.fallbackTermId();
    if (termCode.isNotEmpty &&
        normalizeTerm(termCode) == normalizeTerm(effectiveTerm)) {
      return true;
    }
    return false;
  }

  /// 统一学年学期字符串格式以便精确比对。
  static String normalizeTerm(String raw) {
    var s = raw.replaceAll(' ', '').replaceAll('学年', '');
    s = s.replaceAll('第一学期', '1').replaceAll('第二学期', '2');
    s = s.replaceAll('第1学期', '1').replaceAll('第2学期', '2');
    s = s.replaceAll('第', '-').replaceAll('学期', '');
    return s;
  }

  @override
  void dispose() {
    _disposed = true;
    _guard.invalidate();
    super.dispose();
  }
}
