import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/academic_calendar.dart';
import 'package:project_usst/data/calendar/calendar_service.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/ecard/ecard_api.dart';
import 'package:project_usst/data/ecard/ecard_auth.dart';
import 'package:project_usst/data/ecard/ecard_config.dart';
import 'package:project_usst/data/ecard/ecard_models.dart';
import 'package:project_usst/data/ecard/ecard_session_store.dart';
import 'package:project_usst/data/forum/forum_models.dart';
import 'package:project_usst/data/forum/forum_repository.dart';
import 'package:project_usst/data/jwc/academic_api.dart';
import 'package:project_usst/data/jwc/classroom_api.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/grade_api.dart';
import 'package:project_usst/data/jwc/jwgl_schedule.dart';
import 'package:project_usst/data/jwc/rank_api.dart';
import 'package:project_usst/data/jwc/space_booking_rules.dart';
import 'package:project_usst/data/lms/course_detail_api.dart';
import 'package:project_usst/data/lms/homework_api.dart';
import 'package:project_usst/data/lms/qr_diagnosis.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/map_trace.dart';
import 'package:project_usst/data/notice_source.dart';

class _StubEcardStore extends EcardSessionStore {
  @override
  Future<EcardStoredSession?> load() async => null;
  @override
  Future<void> save(EcardStoredSession session) async {}
  @override
  Future<void> clear() async {}
}

class _StubSessionStore extends SessionStore {
  @override
  Future<StoredSession?> load() async => null;
  @override
  Future<void> save(
    CasClient c, {
    required String username,
    String? password,
  }) async {}
  @override
  Future<String> loadUsername() async => '';
  @override
  Future<void> clear() async {}
}

class _StubJwgl extends JwglAuth {
  _StubJwgl() : super.forTesting(_StubSessionStore());
  @override
  bool get isLoggedIn => false;
  @override
  String get activeAccount => '';
}

class _StubEcardAuth extends EcardAuth {
  _StubEcardAuth()
    : super.forTesting(
        store: _StubEcardStore(),
        configService: EcardConfigService.forTesting(dio: Dio()),
        jwgl: _StubJwgl(),
        dio: Dio(),
      );

  @override
  Future<String> ensureSwToken({bool forceRefresh = false}) async => 'Bearer t';

  @override
  Future<void> invalidateSwToken() async {}
}

class _Adapter implements HttpClientAdapter {
  _Adapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options);

  @override
  void close({bool force = false}) {}
}

class _FakeCasClient extends CasClient {
  _FakeCasClient({this.statusCode = 200, this.body = '', this.error});

  final int statusCode;
  final String body;
  final Object? error;

  Response<String> _resp(Uri uri) => Response<String>(
    requestOptions: RequestOptions(path: uri.toString()),
    statusCode: statusCode,
    data: body,
  );

  @override
  Future<Response<String>> getJson(
    Uri uri, {
    Map<String, String>? data,
    Map<String, String>? headers,
  }) async {
    if (error != null) throw error!;
    return _resp(uri);
  }

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    if (error != null) throw error!;
    return _resp(uri);
  }
}

void main() {
  group('Layer 09 守门检查', () {
    test('lib/data/ 严禁引入 package:flutter/material.dart', () async {
      final dataDir = Directory('lib/data');
      final files = dataDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      for (final file in files) {
        final content = await file.readAsString();
        expect(
          content.contains('package:flutter/material.dart'),
          isFalse,
          reason: '${file.path} 不应引入 material.dart',
        );
      }
    });

    test('除 api_client.dart 外 lib/ 中无私建 Dio(', () async {
      final libDir = Directory('lib');
      final files = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'));
      final ctorPattern = RegExp(r'\bDio\s*\(');
      for (final file in files) {
        final norm = file.path.replaceAll('\\', '/');
        if (norm.endsWith('lib/data/http/api_client.dart')) continue;
        final lines = await file.readAsLines();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.startsWith('//') || line.startsWith('///')) continue;
          expect(
            ctorPattern.hasMatch(line),
            isFalse,
            reason: '$norm:${i + 1} 应统一使用 ApiClient.scoped',
          );
        }
      }
    });
  });

  group('Layer 09 失败契约与纯解析器边界', () {
    test('EcardApi 5xx 映射为 AppFailure.server，畸形字段不抛 TypeError', () async {
      final dio = Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
        ..httpClientAdapter = _Adapter(
          (_) async => ResponseBody.fromString('server error', 502),
        );
      final api = EcardApi(
        auth: _StubEcardAuth(),
        configService: EcardConfigService.forTesting(
          dio: dio,
          remoteUrls: const <String>[],
        ),
        dio: dio,
      );
      await expectLater(
        api.fetchQrCode(),
        throwsA(
          isA<EcardException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.server,
          ),
        ),
      );

      expect(parseEcardQrText('{"code":"0","data":{"qrcode":123}}'), '');
      final parsed = parseEcardMonthlyTransactions('2026-11', {
        'code': 0,
        'data': {
          'cnt': 'bad',
          'dtls': [
            {
              'transname': 123,
              'tradetype': '2',
              'amount': '12.5',
              'termname': null,
              'transtime': 456,
            },
          ],
        },
      });
      expect(parsed, isNotNull);
      expect(parsed!.items.single.formattedAmount, '-12.50');
    });

    test('ForumSubject.fromJson 畸形字段不抛 TypeError', () {
      final s = ForumSubject.fromJson(<String, dynamic>{
        'id': 1,
        'category': 'course',
        'title': '测试',
        'avgRating': '4.5',
        'reviewCount': '2',
        'topTags': 'not-a-list',
        'reviews': 'not-a-list',
      });
      expect(s.avgRating, 4.5);
      expect(s.reviewCount, 2);
      expect(s.topTags, isEmpty);
      expect(s.reviews, isEmpty);
    });

    test('CacheStore.clearCache 保留 forum_favorites_v1 与 map.* 数据', () async {
      final tempDir = await Directory.systemTemp.createTemp('litang_l09_cache');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      addTearDown(() async {
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      await CacheStore.write('forum_favorites_v1', <String>['course:1']);
      await CacheStore.write('map.survey.points.v1', <String>['p1']);
      await CacheStore.write('forum_static_snapshot_v1', <String>['s1']);

      await CacheStore.clearCache();

      expect(await CacheStore.read('forum_favorites_v1'), isNotNull);
      expect(await CacheStore.read('map.survey.points.v1'), isNotNull);
      expect(await CacheStore.read('forum_static_snapshot_v1'), isNull);
    });

    test('RemoteNoticeSource.parseFeed 单条畸形不破坏整批', () {
      final raw = jsonEncode(<String, dynamic>{
        'updatedAt': '2026-11-26T00:00:00Z',
        'notices': <dynamic>[
          <String, dynamic>{'title': 123, 'dept': '教务处'},
          <String, dynamic>{
            'title': '正常通知',
            'dept': '教务处',
            'kind': 999,
            'date': '2026-11-26',
          },
        ],
      });
      final feed = RemoteNoticeSource.parseFeed(raw);
      expect(feed, isNotNull);
      expect(feed!.notices, hasLength(1));
      expect(feed.notices.single.title, '正常通知');
      expect(feed.notices.single.kind, '通知');
    });

    test('AcademicApi / GradeApi / CourseApi / RankApi 登录页抛 auth', () async {
      const loginHtml = '<html><form id="login_slogin">用户登录</form></html>';
      final client = _FakeCasClient(statusCode: 200, body: loginHtml);

      await expectLater(
        AcademicApi(client).fetch(),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );
      await expectLater(
        GradeApi(client).fetchAll(),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );
      await expectLater(
        CourseApi(client).fetchCurrent(includeExtras: false),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );
      await expectLater(
        RankApi(client).fetch(),
        throwsA(
          isA<RankException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );
    });

    test('LMS / Chaoxing 登录页抛 auth 且纯解析器面对畸形输入不抛', () async {
      const loginHtml =
          '<html><a href="https://passport2.chaoxing.com/login">请登录</a></html>';
      final cas = _FakeCasClient(statusCode: 200, body: loginHtml);

      await expectLater(
        TronCourseDetailApi(cas).fetch('1'),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );
      await expectLater(
        HomeworkApi(cas).fetch(1),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );

      expect(LmsApi.parseTodos('{broken'), isEmpty);
      expect(LmsApi.parseExams('{broken'), isEmpty);

      final cxDio =
          Dio(BaseOptions(validateStatus: (s) => s != null && s < 500))
            ..httpClientAdapter = _Adapter(
              (_) async => ResponseBody.fromString(loginHtml, 200),
            );
      final cx = ChaoxingClient(dio: cxDio);
      await expectLater(
        cx.fetchCourses(),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.auth,
          ),
        ),
      );

      final serverCas = _FakeCasClient(
        error: DioException.badResponse(
          statusCode: 503,
          requestOptions: RequestOptions(path: '/jwgl'),
          response: Response(
            statusCode: 503,
            requestOptions: RequestOptions(path: '/jwgl'),
          ),
        ),
      );
      await expectLater(
        AcademicApi(serverCas).fetch(),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.server,
          ),
        ),
      );

      final forumRepo = StaticForumRepository(
        persist: false,
        remoteFetcher: () async => throw const ForumLoadException(
          'server',
          failure: AppFailure.server,
        ),
      );
      await expectLater(
        forumRepo.load(category: ForumCategory.course),
        throwsA(
          isA<ForumLoadException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.server,
          ),
        ),
      );
    });
  });

  group('Layer 09 领域逻辑回归', () {
    test('CourseApi.parseKb 保留同时间同教室分段周次课程', () {
      final raw = jsonEncode(<String, dynamic>{
        'xsxx': <String, dynamic>{'XNM': '2026', 'XQM': '3'},
        'kbList': <Map<String, dynamic>>[
          <String, dynamic>{
            'kcmc': '大学物理',
            'xqj': '1',
            'jcs': '1-2',
            'cdmc': '一教101',
            'xm': '张老师',
            'zcd': '1-8周',
          },
          <String, dynamic>{
            'kcmc': '大学物理',
            'xqj': '1',
            'jcs': '1-2',
            'cdmc': '一教101',
            'xm': '李老师',
            'zcd': '9-16周',
          },
        ],
      });
      final snap = CourseApi.parseKb(raw);
      expect(snap.courses, hasLength(2));
    });

    test('parseCourseWeeks 正确处理混合单双周', () {
      expect(parseCourseWeeks('1-4周(单),5-6周'), equals(<int>[1, 3, 5, 6]));
      expect(parseCourseWeeks('1-4周(单),2-4周(双)'), equals(<int>[1, 2, 3, 4]));
    });

    test('CourseTimeSlot.isActiveInWeek 与 filterSchoolCourses 精确匹配', () {
      const slot = CourseTimeSlot(
        dayOfWeek: 1,
        startPeriod: 1,
        periodLength: 2,
        classroom: '一教101',
        classroomCode: '',
        startWeek: 1,
        endWeek: 16,
        weeksText: '1,3,5,7',
        startTime: '08:00',
        endTime: '09:35',
      );
      expect(slot.isActiveInWeek(1), isTrue);
      expect(slot.isActiveInWeek(2), isFalse);

      const course = SchoolCourse(
        courseCode: 'C1',
        courseName: '测试课',
        teacherName: '老师',
        college: '理学院',
        className: '1班',
        classCode: '',
        teacherCode: '',
        teacherTitle: '',
        hours: '',
        credit: '2',
        courseType: '必修',
        semester: '2026-2027-1',
        academicYear: '2026-2027',
        slots: <CourseTimeSlot>[
          CourseTimeSlot(
            dayOfWeek: 1,
            startPeriod: 1,
            periodLength: 2,
            classroom: 'A',
            classroomCode: '',
            startWeek: 1,
            endWeek: 8,
            weeksText: '1,2,3',
            startTime: '08:00',
            endTime: '09:35',
          ),
          CourseTimeSlot(
            dayOfWeek: 3,
            startPeriod: 1,
            periodLength: 2,
            classroom: 'A',
            classroomCode: '',
            startWeek: 9,
            endWeek: 16,
            weeksText: '9,10',
            startTime: '08:00',
            endTime: '09:35',
          ),
        ],
      );
      expect(
        ClassroomApi.filterSchoolCourses(
          <SchoolCourse>[course],
          dayOfWeek: 1,
          week: 9,
        ),
        isEmpty,
      );
    });

    test('SpaceBookingRules.isPastHour 仅判断当天整点宽限期', () {
      final today = DateTime(2026, 11, 26);
      expect(
        SpaceBookingRules.isPastHour(10, today, DateTime(2026, 11, 26, 10, 9)),
        isFalse,
      );
      expect(
        SpaceBookingRules.isPastHour(10, today, DateTime(2026, 11, 26, 10, 10)),
        isTrue,
      );
      expect(
        SpaceBookingRules.isPastHour(
          20,
          DateTime(2026, 11, 25),
          DateTime(2026, 11, 26, 10, 0),
        ),
        isFalse,
      );
      expect(
        SpaceBookingRules.isPastHour(
          8,
          DateTime(2026, 11, 27),
          DateTime(2026, 11, 26, 10, 0),
        ),
        isFalse,
      );
    });

    test('CalendarService.pickPreferred 择新且 weekFor 计算正确', () {
      final oldCal = AcademicCalendar(
        schemaVersion: 1,
        academicYear: '2025-2026',
        currentTermId: '2025-2026-1',
        updatedAt: DateTime(2025, 9, 1),
        terms: <AcademicTerm>[
          AcademicTerm(
            id: '2025-2026-1',
            label: '旧学年',
            week1Monday: DateTime(2025, 9, 8),
            totalWeeks: 20,
            weekTypes: const <CalendarWeekType>[],
          ),
        ],
      );
      final newCal = AcademicCalendar(
        schemaVersion: 1,
        academicYear: '2026-2027',
        currentTermId: '2026-2027-1',
        updatedAt: DateTime(2026, 9, 1),
        terms: <AcademicTerm>[
          AcademicTerm(
            id: '2026-2027-1',
            label: '新学年',
            week1Monday: DateTime(2026, 9, 7),
            totalWeeks: 24,
            weekTypes: const <CalendarWeekType>[],
          ),
        ],
      );
      expect(CalendarService.pickPreferred(oldCal, newCal), same(newCal));
      expect(newCal.terms.single.weekFor(DateTime(2026, 9, 14)), 2);
    });

    test('MapTraces.add 拒绝 NaN 坐标，QrSample.fromJson 拦截畸形字段', () async {
      await expectLater(
        MapTraces.add(
          MapTrace(
            fromName: 'A',
            toName: 'B',
            points: <LatLng>[LatLng(double.nan, 121.5)],
            startedAt: DateTime(2026, 11, 26),
          ),
        ),
        throwsStateError,
      );

      final sample = QrSample.fromJson(<String, dynamic>{
        'scanned_at': '2026-11-26T10:00:00.000',
        'raw': 'test',
        'data': 12345,
        'ts': 999999999999999,
        'notes': 'not-a-list',
      });
      expect(sample, isNotNull);
      expect(sample!.data, isNull);
      expect(sample.ts, isNull);
      expect(sample.notes, isEmpty);
    });
  });
}
