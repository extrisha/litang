import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/ecard/ecard_api.dart';
import 'package:project_usst/data/ecard/ecard_auth.dart';
import 'package:project_usst/data/ecard/ecard_models.dart';
import 'package:project_usst/data/widget_appearance.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/ecard/ecard_page.dart';
import 'package:project_usst/pages/ecard/ecard_transactions_page.dart';
import 'package:project_usst/pages/widget/widget_preview_card.dart';
import 'package:project_usst/services/screen_control.dart';
import 'package:project_usst/widgets/app_qr_code.dart';
import 'package:project_usst/widgets/app_refresh.dart';
import 'package:project_usst/widgets/app_routes.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

class _FakeEcardApi extends EcardApi {
  _FakeEcardApi();

  Future<EcardQrData> Function()? onFetchQr;
  Future<EcardMonthlyTransactions> Function(String ym)? onFetchTx;

  @override
  Future<EcardQrData> fetchQrCode() {
    final fn = onFetchQr;
    if (fn != null) return fn();
    return Future<EcardQrData>.value(
      EcardQrData(
        qrcode: 'TEST-QR-OFFLINE',
        fetchedAt: DateTime(2026, 11, 24, 12, 30, 0),
      ),
    );
  }

  @override
  Future<EcardMonthlyTransactions> fetchMonthlyTransactions(String yearMonth) {
    final fn = onFetchTx;
    if (fn != null) return fn(yearMonth);
    return Future<EcardMonthlyTransactions>.value(
      EcardMonthlyTransactions(month: yearMonth, count: 0, items: const []),
    );
  }
}

void main() {
  setUp(() {
    ScreenControl.resetForTesting();
    ScreenControl.debugOverride = (_) async {};
  });

  tearDown(ScreenControl.resetForTesting);

  testWidgets('导航栏：非今日页显示「今日」，当前为今日页时变为「二维码」', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    int? tapped;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 0,
            onSelected: (i) => tapped = i,
          ),
        ),
      ),
    );
    expect(find.text('今日'), findsOneWidget);
    expect(find.text('二维码'), findsNothing);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          bottomNavigationBar: AppBottomNav(
            index: 2,
            onSelected: (i) => tapped = i,
          ),
        ),
      ),
    );
    expect(find.text('二维码'), findsOneWidget);
    expect(find.byIcon(Icons.qr_code_2), findsOneWidget);

    await tester.tap(find.text('二维码'));
    expect(tapped, 2);
  });

  testWidgets('EcardPage 三态：加载中 → 出码成功 → 下拉/点击刷新与无双码切换', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final completer = Completer<EcardQrData>();
    final api = _FakeEcardApi();
    var calls = 0;
    api.onFetchQr = () {
      calls++;
      if (calls == 1) return completer.future;
      return Future<EcardQrData>.value(
        EcardQrData(
          qrcode: 'OFFLINE-CODE-2',
          fetchedAt: DateTime(2026, 11, 24, 12, 31, 0),
        ),
      );
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EcardPage(api: api),
      ),
    );
    await tester.pump();
    expect(find.byType(AppQrCode), findsNothing);
    expect(find.byType(AppRefreshView), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
    expect(find.text('快速码'), findsNothing);
    expect(find.text('校园卡码'), findsNothing);

    completer.complete(
      EcardQrData(
        qrcode: 'OFFLINE-CODE',
        fetchedAt: DateTime(2026, 11, 24, 12, 30, 0),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppQrCode), findsOneWidget);
    expect(find.text('查看月度消费流水'), findsOneWidget);

    await tester.tap(find.byType(AppQrCode));
    await tester.pumpAndSettle();
    expect(calls, 2);

    await tester.drag(find.byType(AppScrollList), const Offset(0, 140));
    await tester.pumpAndSettle();
    expect(calls, 3);
  });

  testWidgets('EcardPage 失败态：展示错误文案与统一认证按钮', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final api = _FakeEcardApi()
      ..onFetchQr = () async =>
          throw const EcardException(AppFailure.auth, '请先完成统一身份认证');

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EcardPage(api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('请先完成统一身份认证'), findsOneWidget);
    expect(find.text('统一认证登录'), findsOneWidget);
  });

  testWidgets('EcardPage 亮度守卫：仅栈顶可见时拉亮，被覆盖或后台恢复不误拉亮', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    addTearDown(ScreenControl.resetForTesting);

    final events = <bool>[];
    ScreenControl.debugOverride = (max) async => events.add(max);
    final api = _FakeEcardApi();

    late NavigatorState nav;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorObservers: <NavigatorObserver>[appRouteObserver],
        home: Builder(
          builder: (context) {
            nav = Navigator.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    unawaited(nav.push(appRoute<void>((_) => EcardPage(api: api))));
    await tester.pumpAndSettle();
    expect(events.last, isTrue);

    unawaited(
      nav.push(appRoute<void>((_) => const Scaffold(body: Text('覆盖页')))),
    );
    await tester.pumpAndSettle();
    expect(events.last, isFalse);

    final countBeforeResume = events.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(events.sublist(countBeforeResume), everyElement(isFalse));
    expect(events.last, isFalse);

    nav.pop();
    await tester.pumpAndSettle();
    expect(events.last, isTrue);

    nav.pop();
    await tester.pumpAndSettle();
    expect(events.last, isFalse);
  });

  test('ScreenControl.setMaxBrightness 串行收敛：快速开后关必收敛为 false', () async {
    addTearDown(ScreenControl.resetForTesting);
    final gate = Completer<void>();
    final applied = <bool>[];
    ScreenControl.debugOverride = (max) async {
      applied.add(max);
      if (applied.length == 1) {
        await gate.future;
      }
    };

    final f1 = ScreenControl.setMaxBrightness(true);
    final f2 = ScreenControl.setMaxBrightness(false);
    gate.complete();
    await Future.wait<void>(<Future<void>>[f1, f2]);

    expect(applied, <bool>[true, false]);
  });

  test('ScreenControl.isSupported 仅放行 Android / iOS，桌面端跳过自动调亮', () {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);

    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect(ScreenControl.isSupported, isTrue);

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(ScreenControl.isSupported, isTrue);

    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    expect(ScreenControl.isSupported, isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(ScreenControl.isSupported, isFalse);

    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    expect(ScreenControl.isSupported, isFalse);
  });

  testWidgets('EcardTransactionsPage：数据展示、空态与失败态不混淆', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final api = _FakeEcardApi();
    var step = 0;
    api.onFetchTx = (ym) async {
      step++;
      if (step == 1) {
        return EcardMonthlyTransactions(
          month: ym,
          count: 1,
          items: const <EcardTransaction>[
            EcardTransaction(
              transName: '一食堂晚餐',
              tradeType: 2,
              amount: 15.0,
              termName: '二楼窗口',
              transTime: '2026-11-24 17:40:00',
            ),
          ],
        );
      }
      return EcardMonthlyTransactions(month: ym, count: 0, items: const []);
    };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EcardTransactionsPage(api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('一食堂晚餐'), findsOneWidget);
    expect(find.text('-15.00'), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();
    expect(find.text('本月暂无消费记录'), findsOneWidget);
  });

  test('EcardAuth.isPrewarmWindow 覆盖早中晚饭点前窗口', () {
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 7, 0)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 8, 30)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 9, 0)), isFalse);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 10, 30)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 12, 0)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 14, 0)), isFalse);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 16, 30)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 18, 0)), isTrue);
    expect(EcardAuth.isPrewarmWindow(DateTime(2026, 11, 24, 21, 0)), isFalse);
  });

  testWidgets('WidgetPreviewCard 4×2 预览卡左上角展示「消费码」胶囊', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: const Scaffold(
          body: SingleChildScrollView(
            child: WidgetPreviewCard(appearance: WidgetAppearance()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('消费码'), findsOneWidget);
    expect(find.text('查待办'), findsOneWidget);
  });

  testWidgets('EcardPage 已有旧码后刷新触发 AppFailure.auth 时展示统一认证登录入口', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var step = 0;
    final api = _FakeEcardApi()
      ..onFetchQr = () async {
        step++;
        if (step == 1) {
          return EcardQrData(
            qrcode: 'OLD-CODE-1',
            fetchedAt: DateTime(2026, 11, 24, 12, 30, 0),
          );
        }
        throw const EcardException(AppFailure.auth, '一卡通会话已过期，请重新认证');
      };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EcardPage(api: api),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppQrCode), findsOneWidget);
    expect(find.text('统一认证登录'), findsNothing);

    await tester.tap(find.byType(AppQrCode));
    await tester.pumpAndSettle();

    expect(find.text('一卡通会话已过期，请重新认证'), findsWidgets);
    expect(find.text('统一认证登录'), findsOneWidget);
  });

  testWidgets('EcardTransactionsPage 切月失败时清空旧月数据并展示错误态，不张冠李戴', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var step = 0;
    final api = _FakeEcardApi()
      ..onFetchTx = (ym) async {
        step++;
        if (step == 1) {
          return EcardMonthlyTransactions(
            month: ym,
            count: 1,
            items: const <EcardTransaction>[
              EcardTransaction(
                transName: '十一月专属消费',
                tradeType: 2,
                amount: 20.0,
                termName: '二食堂',
                transTime: '2026-11-24 12:00:00',
              ),
            ],
          );
        }
        throw const EcardException(AppFailure.network, '消费流水拉取失败，请检查网络连接');
      };

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: EcardTransactionsPage(api: api),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('十一月专属消费'), findsOneWidget);

    await tester.tap(find.byTooltip('上个月'));
    await tester.pumpAndSettle();

    expect(find.text('十一月专属消费'), findsNothing);
    expect(find.text('消费流水拉取失败，请检查网络连接'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('AppQrCode 传入超长不可编码字符串时不崩溃，展示降级提示', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(child: AppQrCode(data: 'X' * 5000)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('消费码渲染失败，请点击刷新'), findsOneWidget);
  });

  testWidgets('深色模式下 AppQrCode 正常码保持纯白静区，降级态切回深色底与高对比文字', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(
          body: Center(child: AppQrCode(data: 'DARK-QR')),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final normalBox = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(AppQrCode),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(normalBox.color, Colors.white);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: Scaffold(
          body: Center(child: AppQrCode(data: 'X' * 5000)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final fallbackBox = tester.widget<ColoredBox>(
      find
          .descendant(
            of: find.byType(AppQrCode),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    expect(fallbackBox.color, AppPalette.dark.surfaceSubtle);
    final fallbackText = tester.widget<Text>(find.text('消费码渲染失败，请点击刷新'));
    expect(fallbackText.style?.color, AppPalette.dark.textSecondary);
  });

  testWidgets('AppQrCode 在极窄/有限高度约束与空白输入下安全降级且无溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    for (final box in <Size>[
      const Size(20, 200),
      const Size(120, 200),
      const Size(260, 120),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: box.width,
                height: box.height,
                child: const AppQrCode(data: 'NARROW-TEST'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '约束 $box 下不应溢出');
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: AppQrCode(data: '   ', onTap: () {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('消费码渲染失败，请点击刷新'), findsOneWidget);
    expect(find.bySemanticsLabel('消费码渲染失败，点击刷新'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
