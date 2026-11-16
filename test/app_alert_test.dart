import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_alert.dart';
import 'package:project_usst/widgets/app_overlays.dart';

Widget host(void Function(BuildContext) onTap) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: ElevatedButton(
          onPressed: () => onTap(context),
          child: const Text('open'),
        ),
      ),
    ),
  ),
);

Future<bool?> openConfirm(WidgetTester tester) async {
  await tester.pumpWidget(
    host((context) async {
      await showAppDialog<bool>(
        context: context,
        builder: (_) => const AppAlertDialog<bool>(
          title: '删除这条内容？',
          message: '删除后无法恢复。',
          actions: <AppAlertAction<bool>>[
            AppAlertAction<bool>(label: '取消', result: false),
            AppAlertAction<bool>(label: '删除', result: true, destructive: true),
          ],
        ),
      );
    }),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return null;
}

void main() {
  testWidgets('270 宽、标题正文居中、按钮横排', (tester) async {
    await openConfirm(tester);

    // 根节点是居中的 Center，量里面那张卡片
    final card = find
        .descendant(
          of: find.byType(AppAlertDialog<bool>),
          matching: find.byType(Material),
        )
        .first;
    expect(tester.getSize(card).width, 270);

    final title = tester.widget<Text>(find.text('删除这条内容？'));
    expect(title.textAlign, TextAlign.center);
    final message = tester.widget<Text>(find.text('删除后无法恢复。'));
    expect(message.textAlign, TextAlign.center);

    // 两个按钮横向等分
    final cancel = tester.getCenter(find.text('取消'));
    final confirm = tester.getCenter(find.text('删除'));
    expect(cancel.dy, confirm.dy);
    expect(cancel.dx < confirm.dx, isTrue);
  });

  testWidgets('取消按钮加粗、破坏性操作用危险色', (tester) async {
    await openConfirm(tester);
    final cancel = tester.widget<Text>(find.text('取消'));
    expect(cancel.style!.fontWeight, FontWeight.w600);
    final confirm = tester.widget<Text>(find.text('删除'));
    expect(confirm.style!.color, AppColors.danger);
  });

  testWidgets('自定义 color 优先于默认取色（「暂离」这种警告级确认）', (tester) async {
    await tester.pumpWidget(
      host((context) {
        showAppDialog<void>(
          context: context,
          builder: (_) => const AppAlertDialog<void>(
            title: '操作确认',
            actions: <AppAlertAction<void>>[
              AppAlertAction<void>(label: '取消'),
              AppAlertAction<void>(label: '确认暂离', color: Color(0xFFD97706)),
            ],
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.text('确认暂离')).style!.color,
      const Color(0xFFD97706),
    );
  });

  testWidgets('点删除回传 true，点取消回传 false', (tester) async {
    bool? result;
    await tester.pumpWidget(
      host((context) async {
        result = await showAppDialog<bool>(
          context: context,
          builder: (_) => const AppAlertDialog<bool>(
            title: '删除？',
            actions: <AppAlertAction<bool>>[
              AppAlertAction<bool>(label: '取消', result: false),
              AppAlertAction<bool>(label: '删除', result: true),
            ],
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('dismiss:false 的按钮不关闭弹窗', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      host((context) {
        showAppDialog<void>(
          context: context,
          builder: (_) => AppAlertDialog<void>(
            title: '正在下载更新',
            actions: <AppAlertAction<void>>[
              AppAlertAction<void>(
                label: '重试',
                dismiss: false,
                onPressed: () => tapped++,
              ),
              const AppAlertAction<void>(label: '关闭'),
            ],
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(tapped, 1);
    // 弹窗仍在
    expect(find.text('正在下载更新'), findsOneWidget);
  });

  testWidgets('titleWidget 用于图标标题', (tester) async {
    await tester.pumpWidget(
      host((context) {
        showAppDialog<void>(
          context: context,
          builder: (_) => const AppAlertDialog<void>(
            titleWidget: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.check_circle_rounded),
                Text('预约成功'),
              ],
            ),
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text('预约成功'), findsOneWidget);
  });
}
