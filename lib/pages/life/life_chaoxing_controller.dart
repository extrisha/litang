import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/auth/jwgl_auth.dart';
import '../../data/bounded_requests.dart';
import '../../data/chaoxing/chaoxing_auth.dart';
import '../../data/chaoxing/chaoxing_cache.dart';
import '../../data/chaoxing/chaoxing_client.dart';
import '../../data/chaoxing/chaoxing_course_detail.dart';
import '../../data/chaoxing/chaoxing_sso.dart';
import '../../data/course_name.dart';
import '../../data/request_guard.dart';
import '../../services/reminder_service.dart';
import '../../widgets/auth_gate.dart';

/// 校园服务页「学习通」数据切片：签到活动 / 作业 / 考试。
///
/// 与页面 UI 解耦，网页登录弹窗（可见或隐藏 WebView）通过 [promptLogin] 回调注入。
class LifeChaoxingController extends ChangeNotifier {
  LifeChaoxingController({
    JwglAuth? auth,
    required this._promptLogin,
    required this._ensureCurrentCourseNames,
    required this._timetableNamesGetter,
    this._onAutoLoginCompleted,
    this._ensureSessionOverride,
    this._clientOverride,
  }) : _auth = auth ?? JwglAuth.instance;

  final JwglAuth _auth;
  final Future<bool> Function({bool hidden}) _promptLogin;
  final Future<void> Function() _ensureCurrentCourseNames;
  final Set<String> Function() _timetableNamesGetter;
  final VoidCallback? _onAutoLoginCompleted;
  final Future<bool> Function()? _ensureSessionOverride;
  final ChaoxingClient? Function()? _clientOverride;

  final RequestGuard _guard = RequestGuard();

  /// 学习通请求是否在途（纯互斥锁，不参与渲染）
  bool _loading = false;
  int? _activeRequestId;
  String? _requestUser;
  String? _error;
  List<ChaoxingCourse> _courses = const <ChaoxingCourse>[];

  /// 学习通的考试（和作业一样算"待办"，不是教务处的期中/期末考）
  List<({ChaoxingCourse course, ChaoxingExam exam})> _exams =
      const <({ChaoxingCourse course, ChaoxingExam exam})>[];
  List<ChaoxingActivity> _activities = const <ChaoxingActivity>[];
  List<ChaoxingWork> _works = const <ChaoxingWork>[];
  bool _disposed = false;

  String? get error => _error;
  List<ChaoxingCourse> get courses => _courses;
  List<({ChaoxingCourse course, ChaoxingExam exam})> get exams => _exams;
  List<ChaoxingActivity> get activities => _activities;
  List<ChaoxingWork> get works => _works;

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// 给 `LifeActions` 用的轻量忙锁；不触发整页重建。
  void setBusy(bool busy) {
    _loading = busy;
  }

  /// 更新全量学习通课程列表（课程切片拉完后同步过来，避免重复请求）。
  void setCourses(List<ChaoxingCourse> courses) {
    if (_disposed) {
      return;
    }
    _courses = courses;
    _notify();
  }

  ChaoxingCourse? findCourseById(String id) {
    for (final course in _courses) {
      if (course.courseId == id) {
        return course;
      }
    }
    return null;
  }

  /// 拉取学习通数据。cookie 失效时会先尝试 CAS SSO，必要时拉起网页登录。
  Future<void> refresh({
    bool withWorks = false,
    bool autoLogin = false,
    bool allowVisibleFallback = true,
  }) async {
    final cacheUser = _auth.savedUsername;
    if (_loading && _requestUser == cacheUser) {
      return;
    }
    final request = _guard.begin();
    _activeRequestId = request;
    _requestUser = cacheUser;
    bool current() =>
        !_disposed &&
        _guard.isCurrent(request) &&
        _auth.savedUsername == cacheUser;
    if (!current()) {
      return;
    }

    // 纯互斥锁：没有接到任何 UI 上，不触发多余重建；_error 清理需要刷新界面
    _loading = true;
    _error = null;
    _notify();

    if (cacheUser.isNotEmpty && _auth.isLoggedIn) {
      final cached = await ChaoxingCache.read(cacheUser);
      if (current() && cached != null && _auth.savedUsername == cacheUser) {
        if (cached.failedCourses.isNotEmpty) {
          _error = '上次部分课程未更新：${cached.failedCourses.join('、')}（保留旧数据）';
        }
        if (_courses.isEmpty && cached.courses.isNotEmpty) {
          _courses = cached.courses;
        }
        if (_works.isEmpty && cached.works.isNotEmpty) {
          _works = cached.works;
        }
        if (_activities.isEmpty && cached.activities.isNotEmpty) {
          _activities = cached.activities;
        }
        _notify();
      }
    }

    try {
      final cxAuth = ChaoxingAuth.instance;
      var ready =
          await (_ensureSessionOverride?.call() ?? cxAuth.ensureSession());
      if (!current()) {
        return;
      }
      var cas = _auth.client;
      if (!ready && autoLogin && (cas != null || _auth.isLoggedIn)) {
        // 没有 CASTGC 时先走一次教务会话恢复/重登，与一网畅学保持同口径
        if (!ChaoxingSso.hasCastgc(cas) && _auth.isLoggedIn) {
          if (!await _auth.ensureSession() ||
              !ChaoxingSso.hasCastgc(_auth.client)) {
            await _auth.reauthenticate();
          }
          cas = _auth.client;
        }
        // 仍然没有 CASTGC 时隐藏 WebView 同样换不到 SSO，直接走可见页，避免白等
        var ok = false;
        if (ChaoxingSso.hasCastgc(cas)) {
          ok = await _promptLogin(hidden: true);
        }
        if (!ok && allowVisibleFallback) {
          ok = await _promptLogin();
        }
        ready = ok && (_clientOverride != null || cxAuth.isLoggedIn);
      }
      if (!ready || !current()) {
        if (current()) {
          // 不能只清空：清空后待办卡片会显示「暂无待办作业」，
          // 让"没登录上"看起来像"确实没有作业"
          _error = AuthGate.chaoxing.expiredMessage;
          _notify();
        }
        return;
      }
      final client = _clientOverride?.call() ?? cxAuth.client;
      if (client == null) {
        return;
      }
      final rawCourses = _courses.isNotEmpty
          ? _courses
          : await client.fetchCourses();
      await _ensureCurrentCourseNames();
      if (!current()) {
        return;
      }
      final timetableNames = _timetableNamesGetter();
      final currentCourses = timetableNames.isEmpty
          ? rawCourses
          : rawCourses
                .where((c) => timetableNames.contains(CourseName.clean(c.name)))
                .toList();
      final needWorks = withWorks || _works.isEmpty;
      // 作业/学习通考试只看当前学期的课；签到活动不过滤（status==1 且命名常有差异）
      final activitiesFuture = client.fetchActivitiesBatch(rawCourses);
      final worksFuture = needWorks
          ? client.fetchWorksBatch(currentCourses)
          : null;
      final examsFuture = needWorks
          ? client.fetchExamsBatch(currentCourses)
          : null;
      final activityBatch = await activitiesFuture;
      final workBatch = await worksFuture;
      final examBatch = await examsFuture;
      if (!current()) {
        return;
      }
      final activities = activityBatch.merge(
        _activities,
        (a) => '${a.courseId}:${a.classId}',
      );
      final works = workBatch?.merge(_works, (w) => w.courseKey) ?? _works;
      final exams = _mergeCxExams(examBatch, currentCourses);
      final failures = <String>{
        ...activityBatch.failed.values,
        ...?workBatch?.failed.values,
        ...?examBatch?.failed.values,
      };
      // 这里必须存全量课程：下次刷新签到还要拿全量课程
      _courses = rawCourses;
      _activities = activities;
      _works = works;
      _exams = exams;
      _error = failures.isEmpty ? null : '部分课程未更新：${failures.join('、')}（保留旧数据）';
      _notify();

      if (cacheUser.isNotEmpty && _auth.savedUsername == cacheUser) {
        unawaited(ChaoxingCache.writeCourses(cacheUser, rawCourses));
        unawaited(
          ChaoxingCache.writeActivities(
            cacheUser,
            activities,
            failedCourses: activityBatch.failed.values.toList(),
          ),
        );
        if (workBatch != null) {
          unawaited(
            ChaoxingCache.writeWorks(
              cacheUser,
              works,
              failedCourses: workBatch.failed.values.toList(),
            ),
          );
        }
      }
      if (workBatch != null && current()) {
        await ReminderService.instance.syncChaoxingWorks(works);
      }
      if (current()) {
        _onAutoLoginCompleted?.call();
      }
    } catch (_) {
      if (current()) {
        _error = '学习通数据拉取失败，请稍后重试';
        _notify();
      }
    } finally {
      if (!_disposed && _activeRequestId == request) {
        _loading = false;
        _activeRequestId = null;
      }
    }
  }

  /// 交互式登录学习通，成功后重新拉取学习通数据并通知课程切片。
  Future<void> loginInteractively() async {
    if (!await _promptLogin()) {
      return;
    }
    await refresh(withWorks: true);
    _onAutoLoginCompleted?.call();
  }

  /// 退出或切换账号时清空状态并使在途请求失效。
  void reset() {
    _guard.invalidate();
    _activeRequestId = null;
    _requestUser = null;
    _loading = false;
    _error = null;
    _courses = const <ChaoxingCourse>[];
    _exams = const <({ChaoxingCourse course, ChaoxingExam exam})>[];
    _activities = const <ChaoxingActivity>[];
    _works = const <ChaoxingWork>[];
    _notify();
  }

  List<({ChaoxingCourse course, ChaoxingExam exam})> _mergeCxExams(
    CourseBatch<ChaoxingExam>? batch,
    List<ChaoxingCourse> courses,
  ) {
    if (batch == null) {
      return _exams;
    }
    final byKey = <String, ChaoxingCourse>{
      for (final c in courses) '${c.courseId}:${c.classId}': c,
    };
    final out = <({ChaoxingCourse course, ChaoxingExam exam})>[];
    for (final entry in batch.successful.entries) {
      final course = byKey[entry.key];
      if (course == null) {
        continue;
      }
      for (final exam in entry.value) {
        out.add((course: course, exam: exam));
      }
    }
    // 拉取失败的课程：保留上一次的考试，避免"刷新一下考试就消失了"
    for (final old in _exams) {
      final key = '${old.course.courseId}:${old.course.classId}';
      if (!batch.failed.containsKey(key)) {
        continue;
      }
      out.add(old);
    }
    return out;
  }

  @override
  void dispose() {
    _disposed = true;
    _guard.invalidate();
    _activeRequestId = null;
    super.dispose();
  }
}
