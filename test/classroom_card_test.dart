import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/jwc/classroom_api.dart';
import 'package:project_usst/pages/classroom/widgets/classroom_card.dart';

/// 教室卡片的文案要跟着**当前筛选的时段**走：
/// 以前固定写「当前时段空闲」，换个节次筛完，"当前"就变成错的。
void main() {
  Future<void> host(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(16), child: child),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('空闲行写「{时段}空闲」，默认全天', (tester) async {
    await host(
      tester,
      const ClassroomCard(
        room: ClassroomInfo(name: '302', building: '一教', isFree: true),
      ),
    );
    expect(find.textContaining('全天空闲'), findsOneWidget);
    expect(find.text('可自习'), findsOneWidget);
  });

  testWidgets('选中具体节次时，文案跟着变成「第1-2节空闲」', (tester) async {
    await host(
      tester,
      const ClassroomCard(
        room: ClassroomInfo(name: '302', building: '一教', isFree: true),
        slotLabel: '第1-2节',
      ),
    );
    expect(find.textContaining('第1-2节空闲'), findsOneWidget);
    expect(find.textContaining('当前时段'), findsNothing);
  });

  testWidgets('占用与待确认两态不受时段文案影响', (tester) async {
    await host(
      tester,
      const ClassroomCard(
        room: ClassroomInfo(
          name: '302',
          building: '一教',
          isFree: false,
          occupiedCourse: '高等数学',
          occupiedTeacher: '张老师',
          timeRange: '08:00-09:35',
        ),
        slotLabel: '第1-2节',
      ),
    );
    expect(find.text('有课'), findsOneWidget);
    expect(find.textContaining('占用：高等数学'), findsOneWidget);

    await host(
      tester,
      const ClassroomCard(
        room: ClassroomInfo(name: '302', building: '一教', isFree: null),
        slotLabel: '第1-2节',
      ),
    );
    expect(find.text('待确认'), findsOneWidget);
  });
}
