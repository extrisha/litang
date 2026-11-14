import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_tile.dart';

Widget host(Widget tile) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: Column(children: <Widget>[tile])),
);

void main() {
  testWidgets('整行可点，点右侧 trailing 也会触发（不再是只有小按钮能点）', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      host(
        AppTile(
          icon: Icons.cleaning_services_outlined,
          title: '清理下载文件',
          subtitle: '下载文件夹：2.1 MB',
          onTap: () => taps++,
          trailing: const Text('清理'),
        ),
      ),
    );

    await tester.tap(find.text('清理下载文件'));
    await tester.pumpAndSettle();
    expect(taps, 1);

    await tester.tap(find.text('清理'));
    await tester.pumpAndSettle();
    expect(taps, 2);
  });

  testWidgets('长按单独触发 onLongPress，不会误触发 onTap', (tester) async {
    var taps = 0;
    var longPresses = 0;
    await tester.pumpWidget(
      host(
        AppTile(
          icon: Icons.system_update_alt,
          title: '检查更新',
          onTap: () => taps++,
          onLongPress: () => longPresses++,
        ),
      ),
    );

    await tester.longPress(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(longPresses, 1);
    expect(taps, 0);

    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('没有回调时不可点（视觉也是禁用色）', (tester) async {
    await tester.pumpWidget(
      host(const AppTile(icon: Icons.info_outline, title: '仅展示')),
    );
    final tile = tester.widget<ListTile>(find.byType(ListTile));
    expect(tile.onTap, isNull);
    expect(tile.onLongPress, isNull);
  });

  testWidgets('破坏性操作用危险色', (tester) async {
    await tester.pumpWidget(
      host(
        AppTile(
          icon: Icons.delete_outline,
          title: '清空全部数据',
          destructive: true,
          onTap: () {},
        ),
      ),
    );
    final text = tester.widget<Text>(find.text('清空全部数据'));
    expect(text.style!.color, AppColors.danger);
  });
}
