import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/download_prefs.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/about_page.dart';
import 'package:project_usst/pages/home/widgets/notice_row.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/pages/life/widgets/quick_tools_row.dart';
import 'package:project_usst/pages/life_page.dart';
import 'package:project_usst/pages/profile_page.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/widgets/app_layout.dart';
import 'package:project_usst/widgets/app_surfaces.dart';
import 'package:project_usst/widgets/desktop_title_bar.dart';

void main() {
  testWidgets('桌面端宽屏下 AppDesktopNavRail 常驻：切到设置/关于及二级页时侧栏不消失，Esc 可返回', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        navigatorKey: appNavigatorKey,
        home: const RootScaffold(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AppDesktopNavRail), findsOneWidget);

    await tester.tap(find.byTooltip('设置'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    expect(find.byType(AppDesktopNavRail), findsOneWidget);

    await tester.tap(find.byTooltip('关于'));
    await tester.pumpAndSettle();
    expect(find.byType(AppDesktopNavRail), findsOneWidget);

    final contentNav = tester.state<NavigatorState>(
      find.byType(Navigator).last,
    );
    contentNav.push(
      MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Center(child: Text('子详情页'))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('子详情页'), findsOneWidget);
    expect(find.byType(AppDesktopNavRail), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('子详情页'), findsNothing);
    expect(find.byType(AppDesktopNavRail), findsOneWidget);

    await tester.tap(find.byTooltip('信息'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(HomePage), findsOneWidget);

    // 推进 21 秒以清理 RootScaffold.initState 里 JwglAuth.restore() 的超时定时器
    await tester.pump(const Duration(seconds: 21));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('LifePage 在 1200px 宽屏下为双栏布局，在 600px 窄屏下退回单列', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const LifePage()),
    );
    await tester.pump(const Duration(milliseconds: 300));

    final todoLeft = tester.getTopLeft(find.byType(LifeTodoCard)).dx;
    final toolsLeft = tester.getTopLeft(find.byType(QuickToolsRow)).dx;
    expect(toolsLeft, greaterThan(todoLeft + 200));

    tester.view.physicalSize = const Size(600, 800);
    await tester.pump(const Duration(milliseconds: 300));

    final todoLeftNarrow = tester.getTopLeft(find.byType(LifeTodoCard)).dx;
    final toolsLeftNarrow = tester.getTopLeft(find.byType(QuickToolsRow)).dx;
    expect((toolsLeftNarrow - todoLeftNarrow).abs(), lessThan(4));
  });

  testWidgets('HomePage 桌面端右键 NoticeRow 弹出上下文菜单并支持复制标题', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: HomePage(source: _SingleUrlNoticeSource()),
      ),
    );
    await tester.pumpAndSettle();

    final firstRow = find.byType(NoticeRow).first;
    final expectedTitle = tester.widget<NoticeRow>(firstRow).notice.title;
    final center = tester.getCenter(firstRow);

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.addPointer(location: center);
    await gesture.down(center);
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('打开原文'), findsOneWidget);
    expect(find.text('复制标题'), findsOneWidget);
    expect(find.text('复制链接'), findsOneWidget);
    expect(find.text('在浏览器打开'), findsOneWidget);

    await tester.tap(find.text('复制标题'));
    await tester.pumpAndSettle();
    expect(copied, expectedTitle);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('SettingsPage 在 Windows 下展示「打开系统下载目录」并触发打开回调', (tester) async {
    var opened = 0;
    openSystemDownloadsFolderOverride = () async {
      opened++;
      return true;
    };
    addTearDown(() => openSystemDownloadsFolderOverride = null);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
    );
    await tester.pumpAndSettle();

    final tile = find.text('打开系统下载目录');
    expect(tile, findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(opened, 1);
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('完整桌面壳下右键 NoticeRow 菜单紧贴光标位置，不发生 (56, 38) 偏移', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        builder: (_, child) =>
            DesktopWindowFrame(child: child ?? const SizedBox.shrink()),
        home: Scaffold(
          body: Row(
            children: <Widget>[
              AppDesktopNavRail(index: 0, onSelected: (_) {}),
              Expanded(
                child: Navigator(
                  onGenerateRoute: (_) => MaterialPageRoute<void>(
                    builder: (_) => HomePage(source: const DemoNoticeSource()),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final firstRow = find.byType(NoticeRow).first;
    final clickPos = tester.getCenter(firstRow);

    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.addPointer(location: clickPos);
    await gesture.down(clickPos);
    await gesture.up();
    await tester.pumpAndSettle();

    final menuItemFinder = find.text('打开原文');
    expect(menuItemFinder, findsOneWidget);
    final menuRect = tester.getRect(menuItemFinder);
    expect((menuRect.left - clickPos.dx).abs(), lessThan(24));
    expect((menuRect.top - clickPos.dy).abs(), lessThan(40));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('宽屏下 ProfilePage 自动隐藏设置/关于分组，窄屏下正常展示', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const ProfilePage()),
    );
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsNothing);
    expect(find.text('关于'), findsNothing);

    tester.view.physicalSize = const Size(360, 800);
    await tester.pumpAndSettle();
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('关于'), findsOneWidget);
  });

  testWidgets('SettingsPage 在 Windows 下隐藏桌面小组件分组且内容列限宽 <= 840dp', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
    );
    await tester.pumpAndSettle();

    expect(find.text('桌面小组件'), findsNothing);
    final groupWidth = tester.getSize(find.byType(AppListGroup).first).width;
    expect(groupWidth, lessThanOrEqualTo(AppContentWidth.standard));
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets(
    '宽屏切到设置后窗口缩窄至 520x600 时自动归一化回「我的」并压入 SettingsPage',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          navigatorKey: appNavigatorKey,
          home: const RootScaffold(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byTooltip('设置'));
      await tester.pumpAndSettle();
      expect(find.byType(SettingsPage), findsOneWidget);

      tester.view.physicalSize = const Size(520, 600);
      await tester.pumpAndSettle();

      expect(find.byType(AppBottomNav, skipOffstage: false), findsOneWidget);
      expect(find.byType(SettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pump(const Duration(seconds: 21));
    },
    variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.windows,
      TargetPlatform.android,
    }),
  );

  testWidgets('360x640 窄屏与 520x600 桌面最小窗口下主要页面无 RenderFlex overflow', (
    tester,
  ) async {
    for (final size in <Size>[const Size(360, 640), const Size(520, 600)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final page in <Widget>[
        HomePage(source: const DemoNoticeSource()),
        const LifePage(),
        const ProfilePage(),
        const SettingsPage(),
        const AboutPage(),
      ]) {
        await tester.pumpWidget(
          MaterialApp(theme: AppTheme.light(), home: page),
        );
        await tester.pump(const Duration(milliseconds: 300));
        expect(
          tester.takeException(),
          isNull,
          reason: '${page.runtimeType} 在 $size 下不应溢出',
        );
      }
    }
  });
}

class _SingleUrlNoticeSource implements NoticeSource {
  @override
  Future<NoticeFeed> fetch({bool force = false}) async {
    return NoticeFeed(
      notices: <Notice>[
        Notice(
          dept: '教务处',
          title: '关于 2026 年春季学期选课的通知',
          kind: '教务通知',
          publishedAt: DateTime(2026, 3, 1),
          url: 'https://www.usst.edu.cn/notice/1',
        ),
      ],
      fetchedAt: DateTime(2026, 3, 1, 8),
    );
  }
}
