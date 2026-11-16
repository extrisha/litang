import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_alert.dart';
import 'package:project_usst/widgets/app_tile.dart';

/// 大字体回归。
///
/// 为什么不能用「没抛异常」当断言：`Text` 被父级的固定高度压住时**不会**抛
/// overflow（那只发生在 RenderFlex 上），它只是把字形裁掉——测试全绿、真机上
/// 半个字没了。所以这里量的是「文字实际高度 vs 按字号换算的期望高度」。
///
/// 起因：`AppAlertDialog` 的按钮行写死 `height: 44`，2.5x 字号下文案换行后被裁
/// 掉一半（实测 55 → 44）。同类固定高度在 lib/ 里还有三十来处，风险最高的一批
/// 已经改成 `BoxConstraints(minHeight: …)`。

Widget _host(Widget child, double scale) {
  return MaterialApp(
    theme: AppTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(scale)),
      child: inner!,
    ),
    home: Scaffold(body: Center(child: child)),
  );
}

/// 一行文字在给定字号下的期望高度下限（字体行高约 1.46×字号）。
double _expectedLineHeight(double fontSize) => fontSize * 1.40;

void main() {
  testWidgets('弹窗双按钮：2.5x 字号下文字不被 44 的行高裁掉', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        const AppAlertDialog<Never>(
          title: '操作确认',
          message: '使用中暂离最长 30 分钟。',
          actions: <AppAlertAction<Never>>[
            AppAlertAction<Never>(label: '取消'),
            AppAlertAction<Never>(label: '确认暂离'),
          ],
        ),
        2.5,
      ),
    );
    await tester.pump();

    final cancel = tester.getRect(find.text('取消'));
    final confirm = tester.getRect(find.text('确认暂离'));
    // 15pt × 2.5 = 37.5px 字号，单行至少 52px 高
    expect(cancel.height, greaterThanOrEqualTo(_expectedLineHeight(37.5)));
    // 「确认暂离」在 270 宽的弹窗里会折成两行，高度必须是两行而不是被裁到一行
    expect(
      confirm.height,
      greaterThanOrEqualTo(_expectedLineHeight(37.5) * 1.8),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('弹窗三按钮（竖排）：2.5x 字号下每行都不被裁', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        const AppAlertDialog<Never>(
          title: '选择操作',
          message: '这条记录要删除还是仅隐藏？',
          actions: <AppAlertAction<Never>>[
            AppAlertAction<Never>(label: '仅隐藏'),
            AppAlertAction<Never>(label: '永久删除', destructive: true),
            AppAlertAction<Never>(label: '取消'),
          ],
        ),
        2.5,
      ),
    );
    await tester.pump();

    for (final label in <String>['仅隐藏', '永久删除', '取消']) {
      expect(
        tester.getRect(find.text(label)).height,
        greaterThanOrEqualTo(_expectedLineHeight(37.5)),
        reason: '「$label」被固定高度裁掉了',
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('设置行：2x 字号下副标题完整显示、不溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      _host(
        AppTile(
          icon: Icons.delete_outline,
          title: '清理已下载的附件缓存',
          subtitle: '当前已占用 128.4 MB，清理后需要重新下载',
          trailing: const Icon(Icons.chevron_right, size: 18),
          onTap: () {},
        ),
        2,
      ),
    );
    await tester.pump();

    final subtitle = tester.getRect(find.text('当前已占用 128.4 MB，清理后需要重新下载'));
    expect(subtitle.height, greaterThanOrEqualTo(_expectedLineHeight(11 * 2)));
    expect(tester.takeException(), isNull);
  });
}
