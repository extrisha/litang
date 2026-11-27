import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/internal/widgets/monitor_log_card.dart';
import 'package:project_usst/widgets/app_scroll_list.dart';

void main() {
  testWidgets('MonitorLogCard 内嵌日志滑到顶/底后将多余位移交接给外层页面列表', (tester) async {
    final pageScroll = ScrollController();
    final lines = ValueNotifier<List<String>>(<String>[
      for (var i = 0; i < 30; i++) '日志条目 $i',
    ]);
    addTearDown(pageScroll.dispose);
    addTearDown(lines.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: AppScrollList.children(
            controller: pageScroll,
            physics: kAppListPhysics,
            children: <Widget>[
              const SizedBox(height: 120),
              MonitorLogCard(lines: lines),
              const SizedBox(height: 1200),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(pageScroll.offset, 0);

    // 从日志卡片内部向上推：先滚完卡片内日志，再把多余位移交接给外层页面滚动
    await tester.drag(find.text('日志条目 0'), const Offset(0, -1600));
    await tester.pumpAndSettle();

    expect(pageScroll.offset, greaterThan(0));
  });
}
