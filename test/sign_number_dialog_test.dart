import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/pages/life/widgets/sign_number_dialog.dart';
import 'package:project_usst/widgets/app_overlays.dart';

void main() {
  testWidgets('默认四格验证码样式：输满 4 位自动提交并保留前导零', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showAppDialog<String>(
                  context: context,
                  builder: (_) => const SignNumberDialog(courseName: '高数'),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    // 不满 4 位不自动提交，点「签到」也不提交
    await tester.enterText(find.byType(TextField), '012');
    await tester.pump();
    expect(find.byType(SignNumberDialog), findsOneWidget);

    await tester.tap(find.text('签到'));
    await tester.pump();
    expect(find.byType(SignNumberDialog), findsOneWidget);

    // 输满 4 位自动关闭并回传结果
    await tester.enterText(find.byType(TextField), '0123');
    await tester.pumpAndSettle();
    expect(find.byType(SignNumberDialog), findsNothing);
    expect(result, '0123');
  });

  testWidgets('length 为 0 时退回普通输入框，点签到提交', (tester) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showAppDialog<String>(
                  context: context,
                  builder: (_) =>
                      const SignNumberDialog(courseName: '学习通', length: 0),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '889900');
    await tester.tap(find.text('签到'));
    await tester.pumpAndSettle();
    expect(result, '889900');
  });
}
