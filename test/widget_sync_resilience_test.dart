import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/academic_calendar.dart';
import 'package:project_usst/data/calendar/calendar_service.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/life_cache.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/services/widget_sync_service.dart';
import 'package:project_usst/services/weather_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory temp;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    CacheStore.clearMemory();
    temp = await Directory.systemTemp.createTemp('litang-widget-test-');
    CacheStore.directoryOverride = () async => temp;
    for (final user in ['A', 'B']) {
      await LifeCache.writeTodos([
        LmsTodo(
          id: 1,
          courseId: 1,
          title: '$user 的作业',
          courseName: '课程',
          type: 'homework',
          deadline: DateTime(2027),
        ),
      ], username: user);
    }
  });
  tearDown(() async {
    CacheStore.clearMemory();
    CacheStore.directoryOverride = null;
    await temp.delete(recursive: true);
  });

  test('冷启动仅凭本地账号读待办；慢天气不阻塞，重复同步不重复天气请求', () async {
    await SessionStore().save(CasClient(), username: 'A');
    final weather = Completer<WeatherSummary>();
    final writes = <String, Object?>{};
    var weatherCalls = 0;
    final service = WidgetSyncService(
      weatherLoader: (_) {
        weatherCalls++;
        return weather.future;
      },
      saveData: (key, value) async {
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    await service.syncTodayWidget();
    expect(writes['todos_json'], contains('A 的作业'));
    expect(writes.containsKey('weather_icon_type'), isFalse);
    await Future.wait([service.syncTodayWidget(), service.syncTodayWidget()]);
    expect(weatherCalls, 1);
    weather.complete(
      WeatherSummary(
        hasRainOrSnow: false,
        weatherStatus: '多云',
        rainTimeWindow: '全天无雨',
        probabilityText: '全天干爽',
        umbrellaAdvice: '',
        tempRange: '16° ~ 25°',
        iconType: 'cloudy',
        updatedAt: DateTime(2026, 11, 14, 12),
      ),
    );
    await service.syncTodayWidget(awaitWeather: true);
    expect(writes['weather_icon_type'], 'cloudy');
  });

  test('天气兜底值不覆盖上一次的有效数据', () async {
    final writes = <String, Object?>{'weather_time_window': '15:00 起降雨'};
    final service = WidgetSyncService(
      identityLoader: () async => 'A',
      weatherLoader: (_) async => WeatherSummary.fallback(),
      saveData: (key, value) async {
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    await service.syncTodayWidget(awaitWeather: true);
    expect(writes['weather_time_window'], '15:00 起降雨');
    expect(writes.containsKey('weather_icon_type'), isFalse);
  });

  test('账号在写入中切换时旧快照中止，最终只发布新账号待办', () async {
    var username = 'A';
    final blocked = Completer<void>();
    final firstWrite = Completer<void>();
    final writes = <String, Object?>{};
    final service = WidgetSyncService(
      identityLoader: () async => username,
      weatherLoader: (_) async => WeatherSummary.fallback(),
      saveData: (key, value) async {
        if (!firstWrite.isCompleted) {
          firstWrite.complete();
          await blocked.future;
        }
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    final first = service.syncTodayWidget();
    await firstWrite.future;
    username = 'B';
    final second = service.syncTodayWidget(awaitWeather: true);
    blocked.complete();
    await Future.wait([first, second]);
    final items = jsonDecode(writes['todos_json'] as String) as List;
    expect(items.single['name'], 'B 的作业');
  });

  test('本地身份读取失败时保留已经发布的待办', () async {
    final writes = <String, Object?>{'todos_json': 'previous'};
    final service = WidgetSyncService(
      identityLoader: () async => throw StateError('storage unavailable'),
      weatherLoader: (_) async => WeatherSummary.fallback(),
      saveData: (key, value) async {
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    await service.syncTodayWidget(awaitWeather: true);
    expect(writes['todos_json'], 'previous');
  });

  // ---------------------------------------------------------------------------
  // 原生侧契约
  //
  // 原生（WidgetData / TodayScheduleWidgetService）对 `courses_json` 的每一节读
  // `startMin` / `endMin`，用来「渲染时现算状态」「隐藏已上完的课」「算今日还剩
  // 几节」。这两个字段以前只有原生跨天推演会写，Dart 写的那份没有——于是推演
  // 还没跑过时，4×1 卡片会把有课的一天显示成「今日已无课」。
  // ---------------------------------------------------------------------------
  test('courses_json 的每一节都带 startMin/endMin（原生渲染依赖它）', () async {
    await SessionStore().save(CasClient(), username: 'A');
    final today = DateTime.now().weekday - 1; // 0 = 周一，和 Course.day 对齐
    await CourseRepository.save(
      CourseSnapshot(
        termLabel: '测试学期',
        xnm: '2026',
        xqm: '3',
        currentWeek: 1,
        updatedAt: DateTime.now(),
        courses: <Course>[
          Course(
            name: '高等数学',
            day: today,
            start: 0,
            span: 2,
            room: '一教101',
            weeks: List<int>.generate(20, (i) => i + 1),
            weeksText: '1-20周',
          ),
        ],
      ),
      username: 'A',
    );

    final writes = <String, Object?>{};
    final service = WidgetSyncService(
      weatherLoader: (_) async => WeatherSummary.fallback(),
      saveData: (key, value) async {
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    await service.syncTodayWidget();

    final items = jsonDecode(writes['courses_json'] as String) as List;
    expect(items, isNotEmpty, reason: '今天的课应该在列表里');
    for (final item in items.cast<Map<String, dynamic>>()) {
      expect(item['startMin'], isA<int>(), reason: '原生层读不到就开始不了状态现算');
      expect(item['endMin'], isA<int>());
      expect(item['endMin'], greaterThan(item['startMin'] as int));
    }
    // 第 1-2 节：08:00 – 09:25
    expect(items.first['startMin'], 8 * 60);
    expect(items.first['endMin'], 9 * 60 + 25);
  });

  test('computeCourseStatus 按 upcomingMinutes 与分钟边界生效', () {
    // 第 1-2 节：08:00 – 09:25
    final at730 = DateTime(2026, 11, 18, 7, 30);
    expect(
      WidgetSyncService.computeCourseStatus(
        at730,
        0,
        2,
        upcomingMinutes: 0,
      ).tag,
      '',
    );
    expect(
      WidgetSyncService.computeCourseStatus(
        at730,
        0,
        2,
        upcomingMinutes: 15,
      ).tag,
      '',
    );
    expect(
      WidgetSyncService.computeCourseStatus(
        at730,
        0,
        2,
        upcomingMinutes: 45,
      ).tag,
      '距上课30m',
    );
    final at705 = DateTime(2026, 11, 18, 7, 5);
    expect(
      WidgetSyncService.computeCourseStatus(
        at705,
        0,
        2,
        upcomingMinutes: 60,
      ).tag,
      '距上课55m',
    );
    // 整点开课 / 整点结课（与原生 WidgetData 左闭右闭分钟边界对齐）
    final at800 = DateTime(2026, 11, 18, 8, 0);
    expect(WidgetSyncService.computeCourseStatus(at800, 0, 2), (
      status: 'ongoing',
      tag: '进行中 (剩85m)',
    ));
    final at925 = DateTime(2026, 11, 18, 9, 25);
    expect(WidgetSyncService.computeCourseStatus(at925, 0, 2), (
      status: 'ongoing',
      tag: '进行中 (剩0m)',
    ));
    final at926 = DateTime(2026, 11, 18, 9, 26);
    expect(WidgetSyncService.computeCourseStatus(at926, 0, 2), (
      status: 'past',
      tag: '已结课',
    ));
  });

  test('未登录 / 退出登录后清空跨天推演课表快照，不残留旧账号数据', () async {
    final writes = <String, Object?>{
      'semester_week1_monday': '2026-09-07',
      'semester_all_courses_json': '[{"name":"旧账号课程"}]',
    };
    final service = WidgetSyncService(
      identityLoader: () async => '',
      weatherLoader: (_) async => WeatherSummary.fallback(),
      saveData: (key, value) async {
        writes[key] = value;
      },
      notifyWidget: () async {},
    );
    await service.syncTodayWidget();
    expect(writes['semester_week1_monday'], '');
    expect(writes['semester_all_courses_json'], '[]');
    expect(writes['courses_json'], '[]');
    expect(writes['todos_json'], '[]');
  });

  test('学期结束处于假期中时不按第 1 周兜底显示课表', () async {
    final prevCal = CalendarService.instance.calendar;
    CalendarService.instance.notifier.value = AcademicCalendar(
      schemaVersion: 1,
      academicYear: '2020-2021',
      currentTermId: '2020-1',
      terms: <AcademicTerm>[
        AcademicTerm(
          id: '2020-1',
          label: '2020秋',
          week1Monday: DateTime(2020, 9, 7),
          totalWeeks: 20,
          weekTypes: const <CalendarWeekType>[],
        ),
      ],
    );
    try {
      await SessionStore().save(CasClient(), username: 'A');
      final today = DateTime.now().weekday - 1;
      await CourseRepository.save(
        CourseSnapshot(
          termLabel: '测试学期',
          xnm: '2026',
          xqm: '3',
          currentWeek: 1,
          updatedAt: DateTime.now(),
          courses: <Course>[
            Course(
              name: '不该出现在假期的课',
              day: today,
              start: 0,
              span: 2,
              room: '一教101',
              weeks: List<int>.generate(20, (i) => i + 1),
              weeksText: '1-20周',
            ),
          ],
        ),
        username: 'A',
      );
      final writes = <String, Object?>{};
      final service = WidgetSyncService(
        weatherLoader: (_) async => WeatherSummary.fallback(),
        saveData: (key, value) async {
          writes[key] = value;
        },
        notifyWidget: () async {},
      );
      await service.syncTodayWidget();
      expect(writes['today_week_text'], '假期中');
      expect(writes['courses_json'], '[]');
    } finally {
      CalendarService.instance.notifier.value = prevCal;
    }
  });
}
