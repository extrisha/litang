import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/today/widgets/schedule_grid.dart';
import 'package:project_usst/pages/today_page.dart';
import 'package:project_usst/widgets/filter_panel.dart';

const _account = '2400000001';
const _history = '2025-2026 第2学期';
const _uncached = '2025-2026 第1学期';
const _current = '2026-2027 第1学期';

class _Client extends CasClient {
  _Client() {
    studentId = _account;
  }

  bool offline = true;
  Completer<void>? gate;
  final requests = <Map<String, String>?>[];

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) async {
    requests.add(data);
    await gate?.future;
    final options = RequestOptions(path: uri.toString());
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    return Response<String>(
      requestOptions: options,
      statusCode: 200,
      data: '{"kbList":[]}',
    );
  }
}

class _Auth extends ChangeNotifier implements JwglAuth {
  @override
  final _Client client = _Client();

  @override
  String get activeAccount => _account;

  @override
  bool get isLoggedIn => true;

  @override
  int get generation => 1;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

CourseSnapshot _schedule({required bool current}) => CourseSnapshot(
  xnm: current ? '2026' : '2025',
  xqm: current ? '3' : '12',
  termLabel: current ? _current : _history,
  updatedAt: DateTime.now(),
  currentWeek: current ? 27 : null,
  courses: [
    Course(
      name: current ? '当前课程' : '历史课程',
      day: 0,
      start: 0,
      span: 2,
      room: '一教101',
      weeks: List.generate(24, (i) => i + 1),
      weeksText: '1-24周',
    ),
  ],
);

Future<_Auth> _mount(WidgetTester tester) async {
  FlutterSecureStorage.setMockInitialValues({});
  CacheStore.clearMemory();
  await CourseRepository.save(_schedule(current: true), username: _account);
  await CourseRepository.saveTermOptions(const [
    CourseTermOption(xnm: '2026', xqm: '12', label: '2026-2027 第2学期'),
    CourseTermOption(xnm: '2027', xqm: '3', label: '2027-2028 第1学期'),
  ], username: _account);
  await CourseRepository.saveTermCache(
    _schedule(current: false),
    username: _account,
  );
  final auth = _Auth();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: TodayPage(auth: auth),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

Future<void> _pick(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('选择学期'));
  await tester.pumpAndSettle();
  expect(find.text('2026-2027 第2学期'), findsNothing);
  expect(find.text('2027-2028 第1学期'), findsNothing);
  final item = find.text(label);
  await tester.ensureVisible(item);
  await tester.tap(item);
  await tester.pumpAndSettle();
}

ScheduleGrid _grid(WidgetTester tester) =>
    tester.widget<ScheduleGrid>(find.byType(ScheduleGrid));

void main() {
  testWidgets('切换缓存学期关闭本周与今天高亮，一键返回默认学期当前周', (tester) async {
    final auth = await _mount(tester);
    final before = CourseRepository.changes.value;
    final current = _grid(tester);
    expect(current.weekCount, 20);
    expect(current.currentWeek, 20);
    expect(current.displayedWeek, 20);
    final week = current.currentWeek;
    await _pick(tester, _history);
    expect(auth.client.requests, isEmpty);
    final grid = _grid(tester);
    expect(grid.weekCount, 20);
    expect(grid.displayedWeek, 1);
    expect(grid.currentWeek, -1);
    expect(grid.pageOf(1).courses.single.name, '历史课程');
    expect(grid.pageOf(week).isCurrentWeek, isFalse);
    expect(grid.activePeriod, isNull);
    expect(grid.isToday(DateTime.now().weekday - 1), isFalse);
    expect(find.textContaining('本周'), findsNothing);
    await tester.tap(find.byTooltip('选择周次'));
    await tester.pumpAndSettle();
    expect(find.textContaining('（本周）'), findsNothing);
    // 面板按需构建，直接检查全部选项，覆盖屏幕外的周次。
    final panel = tester.widget<FilterPanel>(find.byType(FilterPanel));
    final labels = panel.items.map((item) => item.label);
    expect(labels, hasLength(20));
    expect(labels.last, '第20周');
    expect(labels, isNot(contains('第21周')));
    await tester.tap(find.text('第2周'));
    await tester.pumpAndSettle();
    expect(_grid(tester).displayedWeek, 2);
    await tester.tap(find.text('回到本学期'));
    await tester.pumpAndSettle();
    expect(_grid(tester).displayedWeek, week);
    expect(_grid(tester).pageOf(week).isCurrentWeek, isTrue);
    expect(_grid(tester).pageOf(1).courses.single.name, '当前课程');
    expect(CourseRepository.changes.value, before);
  });

  testWidgets('未缓存学期离线失败保留历史视图，可从菜单返回本学期', (tester) async {
    final auth = await _mount(tester);
    await _pick(tester, _history);
    await _pick(tester, _uncached);
    expect(auth.client.requests.single?['xnm'], '2025');
    expect(auth.client.requests.single?['xqm'], '3');
    expect(find.text(_history), findsOneWidget);
    expect(_grid(tester).pageOf(1).courses.single.name, '历史课程');
    expect(_grid(tester).displayedWeek, 1);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await _pick(tester, '$_current（当前）');
    expect(find.text('回到本学期'), findsNothing);
    expect(_grid(tester).pageOf(1).courses.single.name, '当前课程');
  });

  testWidgets('复位后迟到的学期请求不能切走当前课表', (tester) async {
    final auth = await _mount(tester);
    await _pick(tester, _history);
    auth.client
      ..offline = false
      ..gate = Completer<void>();
    await _pick(tester, _uncached);
    expect(auth.client.requests, hasLength(1));
    await tester.tap(find.text('回到本学期'));
    await tester.pumpAndSettle();
    auth.client.gate!.complete();
    await tester.pumpAndSettle();
    expect(_grid(tester).pageOf(1).courses.single.name, '当前课程');
    expect(find.text('回到本学期'), findsNothing);
  });

  testWidgets('查看其他学期时刷新只更新指定缓存，空课表仍可切回', (tester) async {
    final auth = await _mount(tester);
    final before = CourseRepository.changes.value;
    await _pick(tester, _history);
    auth.client.offline = false;
    await _grid(tester).onRefresh();
    await tester.pumpAndSettle();
    expect(auth.client.requests.single, {
      'xnm': '2025',
      'xqm': '12',
      'kzlx': 'ck',
    });
    expect(_grid(tester).pageOf(1).courses, isEmpty);
    final cached = await CourseRepository.loadTermCache(
      '2025',
      '12',
      username: _account,
    );
    expect(cached!.courses, isEmpty);
    final active = await CourseRepository.loadCache(username: _account);
    expect(active!.courses.single.name, '当前课程');
    expect(CourseRepository.changes.value, before);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
