import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/pages/today/models/course_theme.dart';
import 'package:project_usst/pages/today/widgets/course_detail_sheet.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_overlays.dart';

const ValueKey<String> _dialogScaleKey = ValueKey<String>('app-dialog-scale');

double dialogScale(WidgetTester tester) =>
    tester.widget<ScaleTransition>(find.byKey(_dialogScaleKey)).scale.value;

void main() {
  Widget host({
    required void Function(BuildContext) onPressed,
    bool reduceMotion = false,
  }) {
    return MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child ?? const SizedBox.shrink(),
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => onPressed(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
  }

  group('showAppDialog', () {
    testWidgets('内容可用，且从 1.15 缩回原位', (tester) async {
      await tester.pumpWidget(
        host(
          onPressed: (context) => showAppDialog<void>(
            context: context,
            builder: (_) => const AlertDialog(title: Text('hi')),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(
        dialogScale(tester),
        greaterThan(1),
        reason: 'iOS alert 是从放大位置缩回来的',
      );

      await tester.pumpAndSettle();
      expect(find.text('hi'), findsOneWidget);
      expect(dialogScale(tester), 1);
    });

    testWidgets('pop 的值原样返回', (tester) async {
      String? result;
      await tester.pumpWidget(
        host(
          onPressed: (context) async {
            result = await showAppDialog<String>(
              context: context,
              builder: (dialogContext) => AlertDialog(
                title: const Text('pick'),
                actions: <Widget>[
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop('ok'),
                    child: const Text('确定'),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(result, 'ok');
    });

    testWidgets('startScale: 1 时只淡入（HUD 不该弹出来）', (tester) async {
      await tester.pumpWidget(
        host(
          onPressed: (context) => showAppDialog<void>(
            context: context,
            barrierDismissible: false,
            startScale: 1,
            builder: (_) => const Center(child: Text('loading')),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      expect(find.byKey(_dialogScaleKey), findsNothing);
      expect(find.byType(FadeTransition), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.text('loading'), findsOneWidget);
    });

    testWidgets('系统移除动画时立刻到位', (tester) async {
      await tester.pumpWidget(
        host(
          reduceMotion: true,
          onPressed: (context) => showAppDialog<void>(
            context: context,
            builder: (_) => const AlertDialog(title: Text('hi')),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump();
      expect(find.text('hi'), findsOneWidget);
      expect(find.byKey(_dialogScaleKey), findsNothing);
    });
  });

  group('showAppSheet', () {
    Widget sheetBody() =>
        const SizedBox(height: 240, child: Center(child: Text('sheet')));

    double sheetTop(WidgetTester tester) =>
        tester.getTopLeft(find.text('sheet')).dy;

    testWidgets('从底部上推到位', (tester) async {
      await tester.pumpWidget(
        host(
          onPressed: (context) =>
              showAppSheet<void>(context: context, builder: (_) => sheetBody()),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final early = sheetTop(tester);

      await tester.pump(const Duration(milliseconds: 120));
      final later = sheetTop(tester);
      expect(later, lessThan(early), reason: '面板整体在往上走');

      await tester.pumpAndSettle();
      expect(find.text('sheet'), findsOneWidget);
    });

    testWidgets('pop 的值原样返回', (tester) async {
      String? result;
      await tester.pumpWidget(
        host(
          onPressed: (context) async {
            result = await showAppSheet<String>(
              context: context,
              builder: (sheetContext) => SizedBox(
                height: 200,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop('picked'),
                  child: const Text('选它'),
                ),
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选它'));
      await tester.pumpAndSettle();
      expect(result, 'picked');
    });

    testWidgets('系统移除动画时立刻到位', (tester) async {
      await tester.pumpWidget(
        host(
          reduceMotion: true,
          onPressed: (context) =>
              showAppSheet<void>(context: context, builder: (_) => sheetBody()),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pump();
      final first = sheetTop(tester);
      await tester.pump(const Duration(milliseconds: 200));
      expect(sheetTop(tester), first);
      await tester.pumpAndSettle();
      expect(find.text('sheet'), findsOneWidget);
    });

    testWidgets('Windows 宽屏下改为居中限宽弹窗且隐藏抓手横条', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      String? result;
      await tester.pumpWidget(
        host(
          onPressed: (context) async {
            result = await showAppSheet<String>(
              context: context,
              builder: (sheetContext) => SizedBox(
                height: 200,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop('desktop'),
                  child: const Text('确认'),
                ),
              ),
            );
          },
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byType(AppSheetGrabber), findsNothing);
      expect(find.text('确认'), findsOneWidget);

      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(result, 'desktop');
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets(
      'Windows 宽屏下手动 AppSheetGrabber 也隐藏且 isDismissible:false 防 maybePop',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        late BuildContext rootCtx;
        await tester.pumpWidget(
          host(
            onPressed: (context) {
              rootCtx = context;
              showAppSheet<void>(
                context: context,
                isDismissible: false,
                showGrabber: false,
                builder: (sheetContext) => SizedBox(
                  height: 160,
                  child: Column(
                    children: <Widget>[
                      const AppSheetGrabber(),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('关闭'),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byType(AppSheetGrabber),
            matching: find.byType(Container),
          ),
          findsNothing,
        );

        final popped = await Navigator.of(
          rootCtx,
          rootNavigator: true,
        ).maybePop();
        await tester.pumpAndSettle();
        expect(popped, isTrue);
        expect(find.text('关闭'), findsOneWidget);

        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();
        expect(find.text('关闭'), findsNothing);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  });

  test('弹层的时长/曲线都来自 AppMotion，不在调用点写字面量', () {
    // 这里锁的是"入口只有一处参数"，避免以后有人偷偷传 250ms
    expect(AppMotion.base, const Duration(milliseconds: 300));
    expect(AppMotion.dialogScale, greaterThan(1));
  });

  testWidgets('桌面宽屏 showAppSheet 退场阶段走 AppMotion.exit 非对称曲线', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      host(
        onPressed: (context) => showAppSheet<void>(
          context: context,
          builder: (sheetCtx) => SizedBox(
            height: 160,
            child: TextButton(
              onPressed: () => Navigator.of(sheetCtx).pop(),
              child: const Text('关闭'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('关闭'));
    await tester.pump();
    // 200ms 时长过半（100ms）：AppMotion.exit (easeIn) 在 t=0.5 处远低于 0.5
    await tester.pump(const Duration(milliseconds: 100));
    final fade = tester.widget<FadeTransition>(
      find
          .ancestor(of: find.text('关闭'), matching: find.byType(FadeTransition))
          .first,
    );
    expect(fade.opacity.value, lessThan(0.5));
    await tester.pumpAndSettle();
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('Windows 宽屏下 showAppSheet 传自定义 constraints 仍强制 maxWidth <= 520', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      host(
        onPressed: (context) => showAppSheet<void>(
          context: context,
          constraints: const BoxConstraints(maxHeight: 300),
          builder: (_) => const SizedBox(
            width: 1000,
            height: 200,
            child: Center(child: Text('限宽内容')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    final box = tester.getSize(
      find
          .ancestor(of: find.text('限宽内容'), matching: find.byType(Material))
          .first,
    );
    expect(box.width, lessThanOrEqualTo(520));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  group('showCourseDetailModal 抓手条统一', () {
    const course = Course(
      name: '高等数学',
      room: '一教101',
      teacher: '张老师',
      day: 0,
      start: 0,
      span: 2,
      weeksText: '1-16周',
    );
    const courseTheme = CourseTheme(
      bg: Color(0xFFFEF2F2),
      border: Color(0xFFFCA5A5),
      accent: Color(0xFFA31C1C),
      text: Color(0xFF7F1D1D),
      subText: Color(0xFF991B1B),
    );

    testWidgets('移动端仅渲染单个 AppSheetGrabber', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(
          onPressed: (context) => showCourseDetailModal(
            context,
            course: course,
            theme: courseTheme,
            activeInThisWeek: true,
            onLocateOnMap: () {},
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(AppSheetGrabber), findsOneWidget);
      expect(find.text('高等数学'), findsOneWidget);
    });

    testWidgets('Windows 宽屏下隐藏抓手条', (tester) async {
      tester.view.physicalSize = const Size(1280, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        host(
          onPressed: (context) => showCourseDetailModal(
            context,
            course: course,
            theme: courseTheme,
            activeInThisWeek: true,
            onLocateOnMap: () {},
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(AppSheetGrabber), findsNothing);
      expect(find.text('高等数学'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
  });
}
