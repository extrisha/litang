import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/lms/rollcall_api.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';
import 'package:project_usst/widgets/app_spinner.dart';

Widget host(Widget child) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

RollcallCard card({
  String? error,
  bool refreshing = false,
  VoidCallback? onRetry,
}) {
  return RollcallCard(
    rollcalls: const <Rollcall>[],
    cxActivities: const <ChaoxingActivity>[],
    error: error,
    refreshing: refreshing,
    onRetry: onRetry ?? () {},
    onSignRollcall: (_) {},
    onSignChaoxing: (_) {},
  );
}

void main() {
  testWidgets('卡片不再自带刷新按钮：刷新统一交给页面下拉', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.refresh), findsNothing);
    // 空态文案还在，说明卡片本身没被删成空壳
    expect(find.text('暂无进行中的签到'), findsOneWidget);
  });

  testWidgets('页面下拉刷新期间，卡片显示统一的菊花反馈', (tester) async {
    await tester.pumpWidget(host(card(refreshing: true)));
    await tester.pump();

    expect(find.byType(AppSpinner), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsNothing);
  });

  testWidgets('失败态保留最短重试路径', (tester) async {
    var retries = 0;
    await tester.pumpWidget(
      host(
        card(
          error: '签到信息拉取失败，请稍后重试',
          onRetry: () => retries++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('签到信息拉取失败，请稍后重试'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(retries, 1);
  });

  testWidgets('空态只留事实，不再写引导语', (tester) async {
    await tester.pumpWidget(host(card()));
    await tester.pumpAndSettle();

    expect(find.text('暂无进行中的签到'), findsOneWidget);
    expect(find.textContaining('下拉刷新'), findsNothing);
    expect(find.textContaining('右上角'), findsNothing);
  });
}
