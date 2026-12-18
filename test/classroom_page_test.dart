import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/jwc/classroom_api.dart';
import 'package:project_usst/data/jwc/classroom_data.dart';
import 'package:project_usst/data/jwc/school_schedule_store.dart';
import 'package:project_usst/pages/classroom_query_page.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

class _StubClassroomApi extends ClassroomApi {
  _StubClassroomApi({
    this.items = const <LappScheduleItem>[],
    this.throwAuth = false,
  }) : super(CasClient());

  final List<LappScheduleItem> items;
  bool throwAuth;
  int fetchAllCalls = 0;

  @override
  Future<List<LappScheduleItem>> fetchAllSchedule({
    String xn = '',
    String xq = '',
    void Function(int loaded, int total)? onProgress,
  }) async {
    fetchAllCalls++;
    if (throwAuth) {
      throw const AppException(AppFailure.auth, '教务登录已失效，请在「我的」重新登录后重试');
    }
    onProgress?.call(items.length, items.length);
    return items;
  }

  @override
  Future<List<ClassroomInfo>> queryClassrooms({
    required String building,
    required int week,
    required int dayOfWeek,
    required (int, int)? sectionRange,
    String queryJc = '-1',
    String xn = '',
    String xq = '',
    bool forceRefresh = false,
  }) async {
    if (throwAuth) {
      throw const AppException(AppFailure.auth, '教务登录已失效，请在「我的」重新登录后重试');
    }
    return const <ClassroomInfo>[
      ClassroomInfo(name: '一教201', building: '第一教学楼', isFree: true),
    ];
  }
}

class _OffsetPagingClient extends CasClient {
  final List<String> requestedPages = <String>[];

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    if (uri.path.endsWith('index.html')) {
      return Response<String>(
        requestOptions: RequestOptions(path: uri.path),
        statusCode: 200,
        data: '<html>ok</html>',
      );
    }
    final pageStr = uri.queryParameters['page'] ?? '0';
    requestedPages.add(pageStr);
    final offset = int.parse(pageStr);
    final count = offset == 0 ? 1000 : 2;
    final data = List<Map<String, dynamic>>.generate(
      count,
      (i) => <String, dynamic>{
        'id': 'row-${offset + i}',
        'kcmc': '课程${offset + i}',
        'jsdd': '一教100',
        'zj': 1,
        'jc': 1,
        'jccd': 2,
      },
    );
    return Response<String>(
      requestOptions: RequestOptions(path: uri.path),
      statusCode: 200,
      data: jsonEncode(<String, dynamic>{
        'resultCode': 0,
        'result': <String, dynamic>{'total': 1002, 'data': data},
      }),
    );
  }
}

Widget _host(Widget child, {double width = 390, double textScale = 1}) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 844),
        textScaler: TextScaler.linear(textScale),
      ),
      child: child,
    ),
  );
}

void main() {
  setUp(() {
    SchoolScheduleRepository.instance.resetForTesting();
    CacheStore.clearMemory();
  });

  test('defaultSectionOptions 的 queryJc 与本地 range 一致', () {
    for (final opt in defaultSectionOptions) {
      if (opt.range == null) {
        expect(opt.queryJc, '-1');
      } else {
        expect(opt.queryJc, '${opt.range!.$1}-${opt.range!.$2}');
      }
    }
  });

  test('CourseTimeSlot.formattedWeeks 清洗乱序逗号周次串并合并连续区间', () {
    expect(
      CourseTimeSlot.formatWeeksText(',10,11,12,13,3,4,5,6,7,8,9,', 1, 16),
      '3-13',
    );
    expect(
      CourseTimeSlot.formatWeeksText('1,2,3, 5, 7,8', 1, 16),
      '1-3, 5, 7-8',
    );
    expect(CourseTimeSlot.formatWeeksText('', 1, 16), '1-16');
  });

  test('fetchSchedule 按偏移量翻页（0 -> 1000），避免 1 行递增导致重叠报错', () async {
    final client = _OffsetPagingClient();
    final api = ClassroomApi(client);
    final items = await api.fetchSchedule();
    expect(items.length, 1002);
    expect(client.requestedPages, <String>['0', '1000']);
  });

  test('SchoolScheduleRepository 并发去重、磁盘持久化恢复与刷新失败保底旧快照', () async {
    final tmp = await Directory.systemTemp.createTemp('usst_sched_test_');
    addTearDown(() async {
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });
    CacheStore.directoryOverride = () async => tmp;

    final api = _StubClassroomApi(
      items: const <LappScheduleItem>[
        LappScheduleItem(
          id: '1',
          courseName: '高等数学',
          teacherName: '张老师',
          dayOfWeek: 1,
          startPeriod: 1,
          periodLength: 8,
          classroom: '一教201',
          startWeek: 1,
          endWeek: 16,
          weeksText: ',1,2,3,',
          startTime: '08:00',
          endTime: '16:00',
          college: '理学院',
          classCode: 'B1',
        ),
      ],
    );

    final repo1 = SchoolScheduleRepository(apiFactory: () => api);
    // 并发调用只发一次全量请求
    await Future.wait(<Future<String?>>[
      repo1.ensureLoaded(),
      repo1.ensureLoaded(),
    ]);
    expect(api.fetchAllCalls, 1);
    expect(repo1.hasData, isTrue);

    // 第二个仓库实例（模拟杀进程重启）：从磁盘秒级恢复，不打网络
    final repo2 = SchoolScheduleRepository(apiFactory: () => api);
    await repo2.ensureLoaded();
    expect(api.fetchAllCalls, 1);
    expect(repo2.items.single.courseName, '高等数学');

    // 强制刷新遇到失败：保留旧快照，并返回错误文案供页面提示
    api.throwAuth = true;
    final err = await repo2.ensureLoaded(forceRefresh: true);
    expect(err, isNotNull);
    expect(repo2.hasData, isTrue);
    expect(repo2.items.single.courseName, '高等数学');

    // isStale 判定：同天 12h 内不过期，跨天或超过 maxAge 才判过期
    final saved = repo2.savedAt!;
    final nextDay = DateTime(saved.year, saved.month, saved.day + 1);
    var sameDayFresh = saved.add(const Duration(minutes: 30));
    if (!sameDayFresh.isBefore(nextDay)) {
      sameDayFresh = nextDay.subtract(const Duration(microseconds: 1));
    }
    expect(repo2.isStale(now: sameDayFresh), isFalse);
    final nextDayCheck = DateTime(
      saved.year,
      saved.month,
      saved.day + 1,
      0,
      0,
      1,
    );
    expect(repo2.isStale(now: nextDayCheck), isTrue);
    expect(repo2.isStale(now: saved.add(const Duration(hours: 25))), isTrue);
  });

  test('computeClassrooms 全天多门课占用取首节、统计课次数且保留全部课程检索词', () {
    expect(knownClassroomsByBuilding['博学楼'], contains('博学楼508'));
    expect(knownClassroomsByBuilding['国合楼'], contains('国合楼605'));

    final rooms = ClassroomApi.computeClassrooms(
      const <LappScheduleItem>[
        LappScheduleItem(
          id: 'late',
          courseName: '线性代数',
          teacherName: '李老师',
          dayOfWeek: 1,
          startPeriod: 8,
          periodLength: 2,
          classroom: '一教201',
          startWeek: 1,
          endWeek: 16,
          weeksText: '',
          startTime: '14:45',
          endTime: '16:10',
        ),
        LappScheduleItem(
          id: 'early',
          courseName: '高等数学',
          teacherName: '张老师',
          dayOfWeek: 1,
          startPeriod: 1,
          periodLength: 2,
          classroom: '一教201',
          startWeek: 1,
          endWeek: 16,
          weeksText: '',
          startTime: '08:00',
          endTime: '09:25',
        ),
      ],
      building: '第一教学楼',
      week: 1,
      dayOfWeek: 1,
      sectionRange: null,
    );

    final room = rooms.firstWhere((r) => r.name == '一教201');
    expect(room.occupiedCount, 2);
    expect(room.occupiedCourse, '高等数学');
    expect(room.timeRange, '08:00-09:25');
    expect(room.occupiedSearchText, contains('线性代数'));
  });

  testWidgets('320px 窄屏 + 2x 字号下，两张卡片均无溢出（含超长逗号周次与双标签）', (tester) async {
    const course = SchoolCourse(
      courseCode: '22000210',
      courseName: '计算机视觉与模式识别综合实验课程',
      className: '(2026-2027-1)-22000210-01',
      classCode: 'B22000210-01',
      teacherName: '欧阳老师',
      teacherCode: '001',
      teacherTitle: '教授',
      college: '光电信息与计算机工程学院',
      credit: '3.5',
      hours: '56',
      courseType: '专业核心必修课',
      academicYear: '2026-2027',
      semester: '1',
      slots: <CourseTimeSlot>[
        CourseTimeSlot(
          dayOfWeek: 3,
          startPeriod: 11,
          periodLength: 3,
          classroom: '光电学院实验中心卓越楼A405室',
          classroomCode: 'ZYL405',
          weeksText: '1,3,5,7,9,11,13,15,17,19',
          startWeek: 1,
          endWeek: 19,
          startTime: '18:00',
          endTime: '20:15',
        ),
      ],
    );

    await tester.pumpWidget(
      _host(
        Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: const <Widget>[
              ClassroomCard(
                room: ClassroomInfo(
                  name: '综合楼A区多媒体阶梯教室301',
                  building: '第一教学楼',
                  isFree: null,
                ),
              ),
              SchoolCourseCard(course: course, currentWeek: 5),
            ],
          ),
        ),
        width: 320,
        textScale: 2,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('本周'), findsOneWidget);
  });

  testWidgets('ClassroomQueryPage 在 2x 字号下 TabBar 无溢出，且切 Tab 保留状态', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const ClassroomQueryPage(), textScale: 2));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.enterText(find.byType(TextField).first, '201');
    await tester.pump();
    expect(find.text('201'), findsOneWidget);

    await tester.tap(find.text('全校课表'));
    await tester.pumpAndSettle();
    expect(find.text('仅看本周'), findsOneWidget);
    expect(find.text('全校课表搜索说明'), findsNothing);
    expect(find.text('快捷热门检索'), findsNothing);

    await tester.tap(find.text('空教室'));
    await tester.pumpAndSettle();
    expect(find.text('201'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('EmptyClassroomTab 未登录显示去登录引导与本地清单提示，跨时段长课按本地快照准确判占用', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const Scaffold(body: EmptyClassroomTab())));
    await tester.pumpAndSettle();

    expect(find.text('去登录'), findsOneWidget);
    expect(
      find.textContaining('登录后确认空闲状态', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('0 间空闲', findRichText: true), findsNothing);
    expect(find.text('重置筛选'), findsNothing);

    // 切到共享仓库模式：1-8 节跨时段课在筛「8-10节」时必须判为占用
    final todayWeekday = DateTime.now().weekday;
    final api = _StubClassroomApi(
      items: <LappScheduleItem>[
        LappScheduleItem(
          id: 'span-1-8',
          courseName: '工程实训',
          teacherName: '王老师',
          dayOfWeek: todayWeekday,
          startPeriod: 1,
          periodLength: 8,
          classroom: '一教201',
          startWeek: 1,
          endWeek: 20,
          weeksText: '',
          startTime: '08:00',
          endTime: '16:00',
        ),
      ],
    );
    final repo = SchoolScheduleRepository(
      apiFactory: () => api,
      persist: false,
    );
    await tester.pumpWidget(
      _host(Scaffold(body: EmptyClassroomTab(repository: repo))),
    );
    await tester.pumpAndSettle();

    // 切节次为「8-10节」并关闭「隐藏占用」，应看到「一教201」显示「有课」
    await tester.tap(find.text('全部节次'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第8-10节'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('隐藏占用'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '一教201');
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(ClassroomCard),
        matching: find.text('一教201'),
      ),
      findsOneWidget,
    );
    expect(find.text('有课'), findsOneWidget);
    expect(find.textContaining('工程实训'), findsOneWidget);
  });

  testWidgets('SchoolCourseTab 无查询按钮、输入/开关/筛选均即时过滤，重置回说明页且两行胶囊对齐', (
    tester,
  ) async {
    final api = _StubClassroomApi(
      items: const <LappScheduleItem>[
        LappScheduleItem(
          id: 'c1',
          courseCode: '10000001',
          courseName: '大学物理',
          className: 'B01',
          classCode: 'B01',
          teacherName: '李老师',
          teacherTitle: '副教授',
          college: '机械工程学院',
          credit: '3',
          hours: '48',
          courseType: '必修',
          dayOfWeek: 1,
          startPeriod: 1,
          periodLength: 2,
          classroom: '一教201',
          startWeek: 1,
          endWeek: 16,
          weeksText: '1-16',
          startTime: '08:00',
          endTime: '09:25',
        ),
        LappScheduleItem(
          id: 'c2',
          courseCode: '10000002',
          courseName: '线性代数',
          className: 'B02',
          classCode: 'B02',
          teacherName: '赵老师',
          teacherTitle: '讲师',
          college: '理学院',
          credit: '3',
          hours: '48',
          courseType: '必修',
          dayOfWeek: 2,
          startPeriod: 3,
          periodLength: 2,
          classroom: '一教305',
          startWeek: 18,
          endWeek: 20,
          weeksText: '18,19,20',
          startTime: '09:45',
          endTime: '11:10',
        ),
      ],
    );

    await tester.pumpWidget(_host(Scaffold(body: SchoolCourseTab(api: api))));
    await tester.pumpAndSettle();

    // 不再有「查询」按钮，右侧为「仅看本周」开关；且同步只调用 1 次全量接口
    expect(find.text('查询'), findsNothing);
    expect(find.text('仅看本周'), findsOneWidget);
    expect(api.fetchAllCalls, 1);

    // 输入关键词立即过滤（不额外发网络请求）
    await tester.enterText(find.byType(TextField), '线性代数');
    await tester.pump();
    expect(find.byType(SchoolCourseCard), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SchoolCourseCard),
        matching: find.text('线性代数'),
      ),
      findsOneWidget,
    );
    expect(api.fetchAllCalls, 1);

    // 打开「仅看本周」：第 1 周时 18-20 周的线性代数被过滤掉
    await tester.tap(find.text('仅看本周'));
    await tester.pump();
    expect(find.byType(SchoolCourseCard), findsNothing);
    expect(find.text('本周（第1周）'), findsOneWidget);

    // 清空关键词后通过学院下拉筛选「机械工程学院」
    await tester.tap(find.text('仅看本周'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    await tester.tap(find.text('全部学院'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('机械工程学院').last);
    await tester.pumpAndSettle();
    expect(find.byType(SchoolCourseCard), findsOneWidget);
    expect(find.text('大学物理'), findsOneWidget);

    // 验证 2×2 四个筛选胶囊宽度完全一致
    final pills = tester
        .widgetList<AppFilterPill>(find.byType(AppFilterPill))
        .toList();
    expect(pills.length, 4);
    final widths = [
      for (final p in pills) tester.getSize(find.byWidget(p)).width,
    ];
    expect(widths[0], closeTo(widths[2], 0.1));
    expect(widths[1], closeTo(widths[3], 0.1));

    // 点重置筛选：清空结果，不额外请求网络，也不再展示说明页
    await tester.tap(find.text('重置筛选'));
    await tester.pumpAndSettle();
    expect(api.fetchAllCalls, 1);
    expect(find.text('全校课表搜索说明'), findsNothing);
    expect(find.byType(SchoolCourseCard), findsNothing);
  });

  testWidgets('鉴权失效时两个 Tab 均展示「去登录」而非仅普通重试', (tester) async {
    final api = _StubClassroomApi(throwAuth: true);

    await tester.pumpWidget(_host(Scaffold(body: EmptyClassroomTab(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('去登录'), findsOneWidget);

    await tester.pumpWidget(_host(Scaffold(body: SchoolCourseTab(api: api))));
    await tester.pumpAndSettle();
    expect(find.text('去登录'), findsOneWidget);
  });

  testWidgets('空教室与全校排课 Tab 均使用 kAppListPhysics 支持短列表下拉刷新', (tester) async {
    final api = _StubClassroomApi();

    await tester.pumpWidget(_host(Scaffold(body: EmptyClassroomTab(api: api))));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AppScrollView>(find.byType(AppScrollView)).physics,
      kAppListPhysics,
    );

    await tester.pumpWidget(_host(Scaffold(body: SchoolCourseTab(api: api))));
    await tester.pumpAndSettle();
    expect(
      tester.widget<AppScrollView>(find.byType(AppScrollView)).physics,
      kAppListPhysics,
    );
  });
}
