import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/life_cache.dart';
import 'package:project_usst/data/lms/rollcall_model.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/life/life_chaoxing_controller.dart';
import 'package:project_usst/pages/life/life_controller.dart';
import 'package:project_usst/pages/life/life_course_controller.dart';
import 'package:project_usst/pages/life/life_dorm_controller.dart';
import 'package:project_usst/services/dorm_electricity_service.dart';
import 'package:project_usst/widgets/auth_gate.dart';

class _MemStore extends SessionStore {
  _MemStore(this.stored);

  StoredSession? stored;

  @override
  Future<StoredSession?> load() async => stored;

  @override
  Future<String> loadUsername() async => stored?.username ?? '';

  @override
  Future<void> save(
    CasClient client, {
    required String username,
    String? password,
  }) async {}

  @override
  Future<void> clear() async {
    stored = null;
  }
}

class _FakeCasClient extends CasClient {
  _FakeCasClient() : super();

  @override
  Future<bool> checkSession() async => true;

  @override
  Future<bool> silentLogin() async => false;
}

class _MutableAuth extends JwglAuth {
  _MutableAuth(super.store, {super.clientFactory}) : super.forTesting();

  @override
  Future<bool> ensureSession() async => client != null;

  @override
  Future<bool> reauthenticate({bool forcePassword = false}) async =>
      client != null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LifeController 错误语义与切片并发', () {
    test('未登录 bootstrap 写入 authError 而非 tronclassError', () async {
      final auth = JwglAuth.forTesting(_MemStore(null));
      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () async => false,
        ensureChaoxingSessionOverride: () async => false,
        loadCourseCacheOverride: () async => null,
        fetchTronCoursesOverride: () async => const <LmsCourseInfo>[],
      );
      addTearDown(controller.dispose);

      await controller.bootstrap();

      expect(controller.authError, AuthGate.jwgl.message);
      expect(controller.tronclassError, isNull);
      expect(controller.rollcallDisplayError, AuthGate.jwgl.message);
    });

    test('已登录但一网畅学登录失败时写入 tronclassError，重试成功后清空', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      var tronOk = false;
      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () async => tronOk,
        ensureChaoxingSessionOverride: () async => false,
        fetchRollcallsOverride: (_) async => tronOk
            ? const <Rollcall>[]
            : throw const AppException(AppFailure.auth, '一网畅学未登录'),
        fetchTodosOverride: (_) async => tronOk
            ? const <LmsTodo>[]
            : throw const AppException(AppFailure.auth, '一网畅学未登录'),
        fetchExamsOverride: (_, _) async => tronOk
            ? const <LmsExam>[]
            : throw const AppException(AppFailure.auth, '一网畅学未登录'),
        syncHomeworkRemindersOverride: (_, _) async {},
        loadCourseCacheOverride: () async => null,
        fetchTronCoursesOverride: () async => const <LmsCourseInfo>[],
        dormController: LifeDormController(
          auth: auth,
          fetchOverride: (_, _) async => throw DormElectricityException('skip'),
        ),
      );
      addTearDown(controller.dispose);

      await controller.bootstrap();
      expect(controller.authError, isNull);
      expect(controller.tronclassError, '一网畅学登录失败，点「重试」重新登录');

      tronOk = true;
      await controller.retryTronclass();
      expect(controller.tronclassError, isNull);
      expect(controller.rollcallDisplayError, isNull);
    });

    test('切片失败保留旧数据，且签到失败不污染 rollcallDisplayError', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      var shouldFail = false;
      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () async => true,
        ensureChaoxingSessionOverride: () async => false,
        fetchRollcallsOverride: (_) async {
          if (shouldFail) {
            throw const AppException(AppFailure.network, '网络超时');
          }
          return const <Rollcall>[
            Rollcall(
              id: 'r1',
              courseName: '高等数学',
              status: 'on_call',
              type: 'number',
              timeText: '08:00-08:10',
            ),
          ];
        },
        fetchTodosOverride: (_) async {
          if (shouldFail) {
            throw const AppException(AppFailure.network, '待办超时');
          }
          return const <LmsTodo>[
            LmsTodo(
              id: 1,
              courseId: 10,
              title: '第一章作业',
              courseName: '高等数学',
              type: 'homework',
              deadline: null,
            ),
          ];
        },
        fetchExamsOverride: (_, _) async {
          if (shouldFail) {
            throw const AppException(AppFailure.network, '考试超时');
          }
          return const <LmsExam>[
            LmsExam(
              courseName: '高等数学',
              examName: '期末考试',
              termLabel: '2026-2027-1',
              timeText: '09:00',
              location: '一教',
              teacher: '张老师',
            ),
          ];
        },
        syncHomeworkRemindersOverride: (_, _) async {},
      );
      addTearDown(controller.dispose);

      await controller.refresh(force: true);
      expect(controller.rollcalls, hasLength(1));
      expect(controller.todos, hasLength(1));
      expect(controller.exams, hasLength(1));

      shouldFail = true;
      await controller.refreshSlice(LifeSlice.rollcalls);
      await controller.refreshSlice(LifeSlice.todos);
      await controller.refreshSlice(LifeSlice.exams);

      expect(controller.rollcalls, hasLength(1));
      expect(controller.rollcallDisplayError, isNull);
      expect(controller.todos, hasLength(1));
      expect(controller.todosError, '待办拉取失败：待办超时');
      expect(controller.exams, hasLength(1));
      expect(controller.examsError, '考试安排拉取失败：考试超时');
    });

    test('登出时使 todos/exams 在途请求失效，晚到响应不回写', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      var blockSlices = false;
      final todosCompleter = Completer<List<LmsTodo>>();
      final examsCompleter = Completer<List<LmsExam>>();

      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () async => true,
        ensureChaoxingSessionOverride: () async => false,
        fetchRollcallsOverride: (_) async => const <Rollcall>[],
        fetchTodosOverride: (_) => blockSlices
            ? todosCompleter.future
            : Future<List<LmsTodo>>.value(const <LmsTodo>[]),
        fetchExamsOverride: (_, _) => blockSlices
            ? examsCompleter.future
            : Future<List<LmsExam>>.value(const <LmsExam>[]),
        syncHomeworkRemindersOverride: (_, _) async {},
        loadCourseCacheOverride: () async => null,
        fetchTronCoursesOverride: () async => const <LmsCourseInfo>[],
        dormController: LifeDormController(
          auth: auth,
          fetchOverride: (_, _) async => throw DormElectricityException('skip'),
        ),
      );
      addTearDown(controller.dispose);

      await controller.bootstrap();
      blockSlices = true;
      // 进入在途请求后立即登出，验证两个切片的 RequestGuard 都会失效
      final todosFuture = controller.refreshSlice(LifeSlice.todos);
      final examsFuture = controller.refreshSlice(LifeSlice.exams);

      await auth.logout();

      todosCompleter.complete(const <LmsTodo>[
        LmsTodo(
          id: 99,
          courseId: 1,
          title: '旧账号待办',
          courseName: '旧课程',
          type: 'homework',
          deadline: null,
        ),
      ]);
      examsCompleter.complete(const <LmsExam>[
        LmsExam(
          courseName: '旧课程',
          examName: '期中',
          termLabel: '2026-1',
          timeText: '10:00',
          location: 'A101',
          teacher: '王老师',
        ),
      ]);

      expect(await todosFuture, isFalse);
      expect(await examsFuture, isFalse);
      expect(controller.todos, isEmpty);
      expect(controller.exams, isEmpty);
    });
  });

  group('子切片控制器（课程 / 学习通 / 电费）', () {
    test('LifeCourseController reset 会清空请求去重键，同一账号重登可继续加载', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260005',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      final tronStarted = Completer<void>();
      final tronFinish = Completer<bool>();
      var calls = 0;
      final courses = LifeCourseController(
        auth: auth,
        currentTermGetter: () => '2026-2027-1',
        ensureCurrentCourseNames: () async {},
        timetableNamesGetter: () => const <String>{},
        timetableTeacherGetter: (_) => null,
        cxCoursesGetter: () => const <ChaoxingCourse>[],
        cxCoursesSetter: (_) {},
        ensureTronLoggedInOverride: () {
          calls++;
          if (calls == 1) {
            if (!tronStarted.isCompleted) tronStarted.complete();
            return tronFinish.future;
          }
          return Future<bool>.value(false);
        },
        fetchTronCoursesOverride: () async => const <LmsCourseInfo>[],
      );
      addTearDown(courses.dispose);

      final firstLoad = courses.load();
      await tronStarted.future;
      // 模拟切账号 reset，此时第一次请求仍在途
      courses.reset();
      tronFinish.complete(true);
      await firstLoad;

      // 同一账号重新发起 non-force load() 不应被残余的 _courseRequestKey 跳过
      await courses.load();
      expect(calls, 2);
    });

    test('LifeDormController 异常文案与 reset() 丢弃晚到响应', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      final pending = Completer<DormElectricity>();
      final dorm = LifeDormController(
        auth: auth,
        fetchOverride: (_, _) => pending.future,
      );
      addTearDown(dorm.dispose);

      final first = dorm.load(force: true);
      expect(dorm.loading, isTrue);
      dorm.reset();
      expect(dorm.loading, isFalse);

      pending.complete(
        const DormElectricity(
          dormAddress: '一公寓 101',
          zmKwh: '20',
          zmMoney: '10',
          ktKwh: '30',
          ktMoney: '15',
          hasAirConditioner: true,
        ),
      );
      await first;
      expect(dorm.info, isNull);

      final dormErr = LifeDormController(
        auth: auth,
        fetchOverride: (_, _) async => throw DormElectricityException('认证超时'),
      );
      addTearDown(dormErr.dispose);
      await dormErr.load(force: true);
      expect(dormErr.error, '认证超时（请使用校园网访问）');
    });

    test('LifeChaoxingController 未就绪时标记过期错误并支持 findCourseById', () async {
      final auth = JwglAuth.forTesting(_MemStore(null));
      final cx = LifeChaoxingController(
        auth: auth,
        promptLogin: ({bool hidden = false}) async => false,
        ensureCurrentCourseNames: () async {},
        timetableNamesGetter: () => const <String>{},
        ensureSessionOverride: () async => false,
      );
      addTearDown(cx.dispose);

      cx.setCourses(const <ChaoxingCourse>[
        ChaoxingCourse(
          courseId: 'c100',
          classId: 'k1',
          cpi: '1',
          name: '大学物理',
          teacher: '李老师',
        ),
      ]);
      expect(cx.findCourseById('c100')?.name, '大学物理');
      expect(cx.findCourseById('missing'), isNull);

      await cx.refresh();
      expect(cx.error, AuthGate.chaoxing.expiredMessage);

      cx.reset();
      expect(cx.courses, isEmpty);
      expect(cx.error, isNull);
    });

    test(
      'LifeChaoxingController 统一走纯 CAS 认证：静默失败时不弹隐藏 WebView 并标记过期',
      () async {
        final store = _MemStore(
          StoredSession(
            username: '20260001',
            password: 'pwd',
            cookies: const <CasCookie>[],
            savedAt: DateTime.now(),
          ),
        );
        var promptCalls = 0;
        final auth = _MutableAuth(
          store,
          clientFactory: (_) => _FakeCasClient(),
        );
        await auth.restore();
        final cx = LifeChaoxingController(
          auth: auth,
          promptLogin: () async {
            promptCalls++;
            return false;
          },
          ensureCurrentCourseNames: () async {},
          timetableNamesGetter: () => const <String>{},
          ensureSessionOverride: () async => false,
        );
        addTearDown(cx.dispose);

        await cx.refresh(autoLogin: true, allowVisibleFallback: false);
        expect(promptCalls, 0);
        expect(cx.error, AuthGate.chaoxing.expiredMessage);

        await cx.refresh(autoLogin: true, allowVisibleFallback: true);
        expect(promptCalls, 1);
        expect(cx.error, AuthGate.chaoxing.expiredMessage);
      },
    );

    test('bootstrap 在 _auth.restore 完成前先展示本地待办与课表缓存', () async {
      final tempDir = await Directory.systemTemp.createTemp('life_ctrl_test_');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      addTearDown(() async {
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });

      await LifeCache.writeTodos(const <LmsTodo>[
        LmsTodo(
          id: 9,
          courseId: 100,
          title: '本地缓存作业',
          courseName: '离散数学',
          type: 'homework',
          deadline: null,
        ),
      ], username: '20260001');

      final sessionGate = Completer<bool>();
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(
        store,
        clientFactory: (_) => _GatedCasClient(sessionGate.future),
      );

      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () async => false,
        ensureChaoxingSessionOverride: () async => false,
        loadCourseCacheOverride: () async => CourseSnapshot(
          termLabel: '2026-1',
          xnm: '2026',
          xqm: '3',
          currentWeek: 1,
          updatedAt: DateTime.now(),
          courses: const <Course>[
            Course(
              name: '离散数学',
              day: 0,
              start: 0,
              span: 2,
              room: '一教101',
              weeks: <int>[1],
              weeksText: '1周',
            ),
          ],
        ),
        fetchTronCoursesOverride: () async => const <LmsCourseInfo>[],
        dormController: LifeDormController(
          auth: auth,
          fetchOverride: (_, _) async => throw DormElectricityException('skip'),
        ),
      );
      addTearDown(controller.dispose);

      final booting = controller.bootstrap();
      for (
        var i = 0;
        i < 40 &&
            (controller.todos.isEmpty || controller.timetableNames.isEmpty);
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }

      expect(sessionGate.isCompleted, isFalse);
      expect(controller.todos, hasLength(1));
      expect(controller.todos.single.title, '本地缓存作业');
      expect(controller.timetableNames, contains('离散数学'));
      expect(controller.authError, isNull);

      sessionGate.complete(false);
      await booting;

      expect(controller.todos.single.title, '本地缓存作业');
    });

    test('refresh 抢占/退出登录不会让旧请求把新 loading 置为 false', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      var firstGate = Completer<bool>();
      var secondGate = Completer<bool>();
      var callCount = 0;
      final auth = _MutableAuth(store, clientFactory: (_) => _FakeCasClient());
      await auth.restore();

      final controller = LifeController(
        auth: auth,
        promptChaoxingLogin: () async => false,
        ensureTronLoggedInOverride: () =>
            callCount++ == 0 ? firstGate.future : secondGate.future,
        ensureChaoxingSessionOverride: () async => false,
        fetchRollcallsOverride: (_) async => const <Rollcall>[],
        fetchTodosOverride: (_) async => const <LmsTodo>[],
        fetchExamsOverride: (_, _) async => const <LmsExam>[],
        dormController: LifeDormController(
          auth: auth,
          fetchOverride: (_, _) async => throw DormElectricityException('skip'),
        ),
      );
      addTearDown(controller.dispose);

      final firstRefresh = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(controller.loading, isTrue);

      // 新一轮 force 刷新抢占第一轮；旧请求完成后不应把第二轮的 loading 关掉
      final secondRefresh = controller.refresh(force: true);
      await Future<void>.delayed(Duration.zero);
      expect(controller.loading, isTrue);

      firstGate.complete(false);
      await firstRefresh;
      expect(controller.loading, isTrue);

      secondGate.complete(true);
      await secondRefresh;
      expect(controller.loading, isFalse);

      // 退出登录打断在途刷新时应立即复位 loading
      callCount = 0;
      final thirdGate = Completer<bool>();
      final fourthGate = Completer<bool>();
      firstGate = thirdGate;
      secondGate = fourthGate;
      final thirdRefresh = controller.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(controller.loading, isTrue);
      await auth.logout();
      expect(controller.loading, isFalse);
      thirdGate.complete(false);
      await thirdRefresh;
      expect(controller.loading, isFalse);
    });

    test('LifeChaoxingController.loginInteractively 在 dispose 后安全返回', () async {
      final promptGate = Completer<bool>();
      final cx = LifeChaoxingController(
        promptLogin: () => promptGate.future,
        ensureCurrentCourseNames: () async {},
        timetableNamesGetter: () => const <String>{},
      );

      final future = cx.loginInteractively();
      cx.dispose();
      promptGate.complete(true);
      await future;
    });

    test('LifeCourseController 在学习通会话失效时保留已有课程信息', () async {
      final store = _MemStore(
        StoredSession(
          username: '20260001',
          password: 'pwd',
          cookies: const <CasCookie>[],
          savedAt: DateTime.now(),
        ),
      );
      final auth = _MutableAuth(store);
      await auth.restore();

      var cxCourses = <ChaoxingCourse>[
        const ChaoxingCourse(
          courseId: 'c1',
          classId: 'cl1',
          cpi: '1',
          name: '高等数学',
          teacher: '张老师',
        ),
      ];
      var sessionOk = true;
      final courseController = LifeCourseController(
        auth: auth,
        currentTermGetter: () => '2026-1',
        ensureCurrentCourseNames: () async {},
        timetableNamesGetter: () => const <String>{'高等数学'},
        timetableTeacherGetter: (_) => '张老师',
        cxCoursesGetter: () => cxCourses,
        cxCoursesSetter: (v) => cxCourses = v,
        ensureChaoxingSessionOverride: () async => sessionOk,
        cxClientOverride: () => ChaoxingClient(),
      );
      addTearDown(courseController.dispose);

      courseController.toggleSource();
      await courseController.load(force: true);
      expect(courseController.courseInfos, isNotEmpty);

      sessionOk = false;
      await courseController.load(force: true);
      expect(courseController.courseInfos, isNotEmpty);
      expect(courseController.courseInfos.first.name, '高等数学');
    });
  });
}

class _GatedCasClient extends CasClient {
  _GatedCasClient(this._sessionFuture);

  final Future<bool> _sessionFuture;

  @override
  Future<bool> checkSession() => _sessionFuture;

  @override
  Future<bool> silentLogin() async => false;
}
