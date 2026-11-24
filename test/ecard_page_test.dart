import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
import 'package:project_usst/widgets/app_qr_code.dart';

class _FakeEcardApi extends EcardApi {
  _FakeEcardApi();

  Future<EcardQrData> Function(EcardQrMode mode)? onFetchQr;
  Future<EcardMonthlyTransactions> Function(String ym)? onFetchTx;

  @override
  Future<EcardQrData> fetchQrCode({EcardQrMode mode = EcardQrMode.offline}) {
    final fn = onFetchQr;
    if (fn != null) return fn(mode);
    return Future<EcardQrData>.value(
      EcardQrData(
        qrcode: 'TEST-QR-${mode.name}',
        mode: mode,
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

  testWidgets('EcardPage 三态：加载中 → 出码成功 → 模式切换与流水入口', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final completer = Completer<EcardQrData>();
    final api = _FakeEcardApi();
    var calls = 0;
    api.onFetchQr = (mode) {
      calls++;
      if (calls == 1) return completer.future;
      return Future<EcardQrData>.value(
        EcardQrData(
          qrcode: 'H5-CODE',
          mode: mode,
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

    completer.complete(
      EcardQrData(
        qrcode: 'OFFLINE-CODE',
        mode: EcardQrMode.offline,
        fetchedAt: DateTime(2026, 11, 24, 12, 30, 0),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AppQrCode), findsOneWidget);
    expect(find.text('查看月度消费流水'), findsOneWidget);

    await tester.tap(find.text('校园卡码'));
    await tester.pumpAndSettle();
    expect(calls, 2);
  });

  testWidgets('EcardPage 失败态：展示错误文案与统一认证按钮', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final api = _FakeEcardApi()
      ..onFetchQr = (_) async =>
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
}
