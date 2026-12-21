import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_skin.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_tile.dart';

Widget host(Widget tile) => MaterialApp(
  theme: AppTheme.light(),
  home: Scaffold(body: Column(children: <Widget>[tile])),
);

/// 找 AppTile 里的柔光层：`DecoratedBox(position: foreground)`。
Finder tintFinder() => find.descendant(
  of: find.byType(AppTile),
  matching: find.byWidgetPredicate(
    (w) => w is DecoratedBox && w.position == DecorationPosition.foreground,
  ),
);

void main() {
  testWidgets('按下时整行叠跟着手指的柔光 + 只缩内容（柔光层必须铺满，否则露白边）', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              child: ColoredBox(
                color: Colors.white,
                child: AppTile(
                  icon: Icons.settings,
                  title: '设置项',
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final scaleFinder = find
        .descendant(
          of: find.byType(AppTile),
          matching: find.byType(AnimatedScale),
        )
        .first;
    double scale() => tester.widget<AnimatedScale>(scaleFinder).scale;

    expect(tintFinder(), findsNothing, reason: '没按下时不该有柔光层');
    expect(scale(), 1);

    // 在行的左四分之一处按下：圆心跟着手指
    final rowRect = tester.getRect(find.byType(AppTile));
    final gesture = await tester.startGesture(
      Offset(rowRect.left + 80, rowRect.center.dy),
    );
    // 先一帧让 Ticker 记下起点，再推进时长
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    final decoration =
        tester.widget<DecoratedBox>(tintFinder()).decoration as BoxDecoration;
    final gradient = decoration.gradient! as RadialGradient;
    expect(
      (gradient.center as Alignment).x,
      closeTo(80 / 300 * 2 - 1, 0.02),
      reason: '圆心要落在按下的位置',
    );
    expect(gradient.colors.first.a, closeTo(AppMotion.pressTintStrong, 0.001));
    expect(gradient.colors.last.a, closeTo(AppMotion.pressTintWeak, 0.001));
    expect(gradient.colors.length, AppMotion.pressTintStops);
    // 内容缩到可见的程度（0.985 那种看不见的不算）
    expect(scale(), AppMotion.pressScaleRow);
    // 柔光层在缩放层外面，且铺满整行——露白边的根因就在这条
    expect(
      find.ancestor(of: scaleFinder, matching: find.byType(DecoratedBox)),
      findsWidgets,
      reason: '柔光层要包住缩放层，否则缩小时边缘露出卡片白底',
    );
    expect(tester.getSize(tintFinder()).width, 300, reason: '柔光层必须铺满整行');

    await gesture.up();
    await tester.pumpAndSettle();
    expect(tintFinder(), findsNothing);
    expect(scale(), 1);
  });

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

  testWidgets('点击由 AppPressable 单层接管，内层 ListTile 不重复绑回调', (tester) async {
    await tester.pumpWidget(
      host(
        AppTile(
          icon: Icons.dark_mode_outlined,
          title: '深色模式',
          onTap: () {},
          onLongPress: () {},
        ),
      ),
    );
    final tile = tester.widget<ListTile>(find.byType(ListTile));
    expect(tile.onTap, isNull);
    expect(tile.onLongPress, isNull);
  });

  testWidgets('传入 role 时行前小图标使用皮肤语义色而非默认红', (tester) async {
    await tester.pumpWidget(
      host(
        AppTile(
          icon: Icons.dark_mode_outlined,
          title: '深色模式',
          role: AppAccentRole.academic,
          onTap: () {},
        ),
      ),
    );
    final icon = tester.widget<Icon>(find.byIcon(Icons.dark_mode_outlined));
    expect(
      icon.color,
      AppSkin.standardLight.roleOf(AppAccentRole.academic)!.fg,
    );
    expect(icon.color, isNot(AppColors.usstRedText));
  });
}
