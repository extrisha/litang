import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/http/cancel_token.dart';
import 'package:project_usst/pages/homework_submit_page.dart';
import 'package:project_usst/widgets/app_tile.dart';

void main() {
  Widget host(Widget child) =>
      MaterialApp(theme: AppTheme.light(), home: child);

  void usePhoneViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  testWidgets('展示标题、说明、三个附件入口与大文件网页提交提示', (tester) async {
    usePhoneViewport(tester);
    await tester.pumpWidget(
      host(
        HomeworkSubmitPage(
          title: '第一次实验报告',
          subtitle: '大学物理实验',
          initialText: '已完成实验',
          onSubmit: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('提交作业'), findsOneWidget);
    expect(find.text('第一次实验报告'), findsOneWidget);
    expect(find.text('大学物理实验'), findsOneWidget);
    expect(find.text('已完成实验'), findsOneWidget);
    expect(find.text('添加图片'), findsOneWidget);
    expect(find.text('添加视频'), findsOneWidget);
    expect(find.text('添加文件'), findsOneWidget);
    expect(find.text('单个附件上限 50MB、总计 100MB；大视频或大文件建议在网页端提交'), findsOneWidget);

    await tester.tap(find.text('添加图片'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppTile, '拍照'), findsOneWidget);
    expect(find.widgetWithText(AppTile, '从相册选择'), findsOneWidget);
    Navigator.of(tester.element(find.text('拍照'))).pop();
    await tester.pumpAndSettle();
  });

  testWidgets('文字与附件都为空时阻止提交并弹轻提示', (tester) async {
    usePhoneViewport(tester);
    var submitCalls = 0;
    await tester.pumpWidget(
      host(
        HomeworkSubmitPage(
          title: '作业一',
          subtitle: '',
          onSubmit: (_) async => submitCalls++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pump();

    expect(submitCalls, 0);
    expect(find.text('请填写文字或添加附件'), findsOneWidget);

    // 清理 AppToast 定时器避免测试结束残留待触发 Timer
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('正常提交展示进度、确认态并回传 true', (tester) async {
    usePhoneViewport(tester);
    final gate = Completer<void>();
    SubmitPayload? received;
    bool? poppedResult;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async {
                  poppedResult = await Navigator.of(context).push<bool>(
                    MaterialPageRoute<bool>(
                      builder: (_) => HomeworkSubmitPage(
                        title: '作业二',
                        subtitle: '高等数学',
                        onSubmit: (payload) {
                          received = payload;
                          return gate.future;
                        },
                      ),
                    ),
                  );
                },
                child: const Text('去提交'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('去提交'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '  这是提交正文  ');
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pump();

    expect(received, isNotNull);
    expect(received!.text, '这是提交正文');
    expect(received!.attachments, isEmpty);

    received!.onProgress(0.5);
    await tester.pump();
    expect(find.text('正在上传 50%'), findsOneWidget);
    expect(find.text('取消上传'), findsOneWidget);

    received!.onSubmitting();
    await tester.pump();
    expect(find.text('正在确认提交结果…'), findsOneWidget);
    expect(find.text('取消上传'), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(poppedResult, isTrue);
  });

  testWidgets('上传中点击取消上传会触发 cancelToken 且停留在当前页', (tester) async {
    usePhoneViewport(tester);
    final gate = Completer<void>();
    var cancelledInCallback = false;

    await tester.pumpWidget(
      host(
        HomeworkSubmitPage(
          title: '作业三',
          subtitle: '程序设计',
          onSubmit: (payload) async {
            payload.cancelToken.onCancel((_) {
              cancelledInCallback = true;
              if (!gate.isCompleted) {
                gate.completeError(const RequestCancelledException('用户取消上传'));
              }
            });
            await gate.future;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '测试取消');
    await tester.tap(find.widgetWithText(FilledButton, '提交'));
    await tester.pump();

    expect(find.text('取消上传'), findsOneWidget);
    await tester.tap(find.text('取消上传'));
    await tester.pump();

    expect(cancelledInCallback, isTrue);
    expect(find.text('上传已取消，附件仍保留，可重新提交'), findsOneWidget);
    expect(find.byType(HomeworkSubmitPage), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
  });
}
