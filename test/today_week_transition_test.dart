import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/calendar/calendar_service.dart';
import 'package:project_usst/data/jwc/course_api.dart';
import 'package:project_usst/data/jwc/course_repository.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/today/widgets/schedule_grid.dart';
import 'package:project_usst/pages/today_page.dart';

void main() {
  const channel = MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  final stored = <String, String>{};

  setUp(() async {
    stored.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final arguments =
              (call.arguments as Map?)?.cast<String, dynamic>() ??
              const <String, dynamic>{};
          final key = arguments['key'] as String?;
          switch (call.method) {
            case 'read':
              return stored[key];
            case 'write':
              stored[key!] = arguments['value'] as String;
              return null;
            case 'delete':
              stored.remove(key);
              return null;
            default:
              return null;
          }
        });
    CacheStore.clearMemory();
    CalendarService.instance.notifier.value = null;
    await CourseRepository.clear();
  });

  tearDown(() {
    CacheStore.clearMemory();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('从其他周通过「回到本周」切回本周时带平滑过渡动画且最终落位本周', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final auth = JwglAuth.forTesting(SessionStore());
    await auth.adopt(CasClient(), 'A', '', remember: false);
    await CourseRepository.save(
      CourseSnapshot(
        courses: const <Course>[
          Course(
            name: '本周离散数学',
            day: 0,
            start: 0,
            span: 2,
            room: '一教101',
            weeks: <int>[1],
          ),
          Course(
            name: '第5周概率论',
            day: 1,
            start: 2,
            span: 2,
            room: '一教202',
            weeks: <int>[5],
          ),
        ],
        currentWeek: 1,
        xnm: '2026',
        xqm: '3',
        termLabel: '2026-2027 第1学期',
        updatedAt: DateTime(2026, 11, 18),
      ),
      username: 'A',
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: TodayPage(auth: auth),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('本周离散数学'), findsOneWidget);
    expect(find.text('回到本周'), findsNothing);

    // 通过下拉跨周跳到第 5 周（distance = 4）
    await tester.tap(find.text('第1周 (本周)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第5周').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // 跨周过渡中同时存在滑入/滑出层（FractionalTranslation）
    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();

    expect(find.text('第5周概率论'), findsOneWidget);
    expect(find.text('回到本周'), findsOneWidget);

    // 点击「回到本周」从第 5 周切回第 1 周，同样触发平滑过渡动画
    await tester.tap(find.text('回到本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();

    expect(find.text('本周离散数学'), findsOneWidget);
    expect(find.text('第5周概率论'), findsNothing);
    expect(find.text('回到本周'), findsNothing);
    expect(tester.takeException(), isNull);

    // 相邻周（第1周 -> 第2周 -> 回到本周）也统一走同一套平滑过渡
    await tester.tap(find.text('第1周 (本周)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第2周').last);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();

    expect(find.text('回到本周'), findsOneWidget);
    await tester.tap(find.text('回到本周'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('本周离散数学'), findsOneWidget);
    expect(find.text('回到本周'), findsNothing);

    // 左右滑动切周同样走「回到本周」的方向性滑入淡入动画
    await tester.drag(find.byType(ScheduleGrid), const Offset(-200, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('第2周'), findsWidgets);
    expect(find.text('回到本周'), findsOneWidget);

    await tester.drag(find.byType(ScheduleGrid), const Offset(200, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(FractionalTranslation), findsWidgets);
    await tester.pumpAndSettle();
    expect(find.text('本周离散数学'), findsOneWidget);
    expect(find.text('回到本周'), findsNothing);
  });

  testWidgets('移除动画开启时跨周跳转不插播过渡动画，直接落位', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final auth = JwglAuth.forTesting(SessionStore());
    await auth.adopt(CasClient(), 'A', '', remember: false);
    await CourseRepository.save(
      CourseSnapshot(
        courses: const <Course>[
          Course(
            name: '第1周课',
            day: 0,
            start: 0,
            span: 2,
            room: '一教101',
            weeks: <int>[1],
          ),
          Course(
            name: '第4周课',
            day: 0,
            start: 2,
            span: 2,
            room: '一教202',
            weeks: <int>[4],
          ),
        ],
        currentWeek: 1,
        xnm: '2026',
        xqm: '3',
        termLabel: '2026-2027 第1学期',
        updatedAt: DateTime(2026, 11, 18),
      ),
      username: 'A',
    );

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: TodayPage(auth: auth),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('第1周 (本周)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('第4周').last);
    await tester.pump();

    expect(find.byType(FractionalTranslation), findsNothing);
    expect(find.text('第4周课'), findsOneWidget);

    await tester.tap(find.text('回到本周'));
    await tester.pump();
    expect(find.byType(FractionalTranslation), findsNothing);
    expect(find.text('第1周课'), findsOneWidget);
  });
}
