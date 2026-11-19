import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_prefs.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/pages/map_page.dart';
import 'package:project_usst/pages/profile_page.dart';
import 'package:project_usst/pages/search_page.dart';

Widget _wrap(Widget child) => MaterialApp(theme: AppTheme.light(), home: child);

void main() {
  test('主题主色是上理红', () {
    expect(AppTheme.light().colorScheme.primary, AppColors.usstRed);
  });

  testWidgets('首页用演示数据源渲染通知流', (tester) async {
    await tester.pumpWidget(_wrap(const HomePage(source: DemoNoticeSource())));
    await tester.pumpAndSettle();

    // 搜索框统一使用 AppSearchField，默认展示「搜索」提示语
    expect(find.byType(TextField), findsWidgets);
    expect(find.text('搜索'), findsOneWidget);
    expect(find.text('关于调整校园上下课铃声的通知'), findsOneWidget);
    expect(find.byType(ListView), findsWidgets);
  });

  testWidgets('搜索框就地过滤，不跳转搜索页', (tester) async {
    await tester.pumpWidget(_wrap(const HomePage(source: DemoNoticeSource())));
    await tester.pumpAndSettle();

    // 输入关键词 → 直接过滤当前列表
    await tester.enterText(find.byType(TextField), '统计建模');
    await tester.pumpAndSettle();
    expect(find.text('热门搜索'), findsNothing); // 没有跳转到搜索页
    expect(find.textContaining('统计建模'), findsWidgets);

    // 搜不到时给明确提示，并能一键清空
    await tester.enterText(find.byType(TextField), '不存在的关键词xyz');
    await tester.pumpAndSettle();
    expect(find.text('没有找到「不存在的关键词xyz」相关的通知'), findsOneWidget);

    await tester.tap(find.text('清除搜索与筛选'));
    await tester.pumpAndSettle();
    expect(find.textContaining('统计建模'), findsWidgets);
  });

  testWidgets('搜索空结果提示换个关键词', (tester) async {
    await tester.pumpWidget(
      _wrap(
        SearchPage(
          source: const DemoNoticeSource(),
          initialNotices: const <Notice>[
            Notice(dept: '教务处', kind: '通知', title: '关于2026年寒假安排的通知'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), '空教室');
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();

    expect(find.text('换个关键词试试'), findsOneWidget);
  });

  testWidgets('地图页可用：渲染底图与搜索框', (tester) async {
    await tester.pumpWidget(_wrap(const MapPage()));

    expect(find.text('校园地图'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('校园地图功能维护中'), findsNothing);
  });

  testWidgets('我的页展示学业入口与网页入口', (tester) async {
    await tester.pumpWidget(_wrap(const ProfilePage()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('学业'), findsOneWidget);
    // 课表已单独抽取为「今日」独立Tab，我的页不再保留课表区块
    expect(find.textContaining('课表'), findsNothing);
    // 网页入口：上理体育 / 学工一体化 / 教务网页版；空间预约已挪到「生活」页
    expect(find.text('网页入口'), findsOneWidget);
    expect(find.text('上理体育'), findsOneWidget);
    expect(find.text('空间预约'), findsNothing);
    expect(find.text('教室查询'), findsNothing);
    expect(find.text('学工一体化'), findsOneWidget);
    expect(find.text('我的课表'), findsNothing);
    // 个人信息卡：默认头像 + 昵称
    expect(find.text('🎓'), findsOneWidget);
    expect(find.text('同学'), findsOneWidget);
  });

  group('首页 + 真实产物', () {
    final file = File('tools/notice-sync/out/notices.json');
    if (!file.existsSync()) {
      test('跳过：本地没有 notices.json', () {}, skip: true);
      return;
    }

    testWidgets('7000+ 条真实数据不溢出，筛选条能用', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(_wrap(HomePage(source: _FileSource(file))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // 筛选条：左「学院」右「类型」，默认都是未选状态
      expect(find.text('全部'), findsOneWidget);
      expect(find.text('学院'), findsOneWidget);

      // 打开类型下拉 → 选「竞赛」
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('竞赛').last);
      await tester.pumpAndSettle();
      expect(find.text('竞赛'), findsWidgets); // 胶囊上显示当前类型（列表里也有标签）
      expect(tester.takeException(), isNull);

      // 往下滚几屏，确认懒加载不会崩
      for (var i = 0; i < 3; i++) {
        await tester.drag(find.byType(ListView).last, const Offset(0, -1200));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('首页筛选', () {
    Notice notice(String dept, String kind, String title, DateTime at) =>
        Notice(
          dept: dept,
          kind: kind,
          scope: 'college',
          title: title,
          publishedAt: at,
        );

    NoticeSource source() => _FixedSource(<Notice>[
      notice('A学院', '竞赛', 'A学院的竞赛通知', DateTime.now()),
      notice('B学院', '通知', 'B学院的通知', DateTime.now()),
    ]);

    setUp(() {
      NoticePrefs.debugSkipStorage = true;
    });
    tearDown(() async {
      await NoticePrefs.setSelected(null);
      NoticePrefs.debugReset();
      NoticePrefs.debugSkipStorage = false;
    });

    testWidgets('选了学院就筛选，筛出空结果时筛选条还在', (tester) async {
      await NoticePrefs.setSelected('B学院');
      await tester.pumpWidget(_wrap(HomePage(source: source())));
      await tester.pumpAndSettle();

      // 选了学院之后按钮上显示的就是学院名
      expect(find.text('B学院'), findsWidgets);
      expect(find.text('B学院的通知'), findsOneWidget);
      expect(find.text('A学院的竞赛通知'), findsNothing);

      // 再筛「竞赛」→ 空：打开类型下拉
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('竞赛').last);
      await tester.pumpAndSettle();
      expect(find.text('B学院的通知'), findsNothing);

      // 关键：筛选条不能跟着消失，否则回不去
      expect(find.text('竞赛'), findsOneWidget);
      expect(find.text('B学院'), findsWidgets);
      expect(find.text('清除搜索与筛选'), findsOneWidget);

      // 清除后恢复
      await tester.tap(find.text('清除搜索与筛选'));
      await tester.pumpAndSettle();
      expect(find.text('B学院的通知'), findsOneWidget);
      expect(find.text('A学院的竞赛通知'), findsOneWidget);
    });

    testWidgets('学院和类型是两个独立筛选项，两块能同时高亮', (tester) async {
      await tester.pumpWidget(_wrap(HomePage(source: source())));
      await tester.pumpAndSettle();

      Color? chipColor(String label) {
        final chip = find
            .ancestor(
              of: find.text(label).first,
              matching: find.byType(AnimatedContainer),
            )
            .first;
        final container = tester.widget<AnimatedContainer>(chip);
        return (container.decoration as BoxDecoration?)?.color;
      }

      // 初始都没选
      expect(chipColor('学院'), Colors.white);
      expect(chipColor('全部'), Colors.white);

      // 选学院 → 只有学院那块变（选中色 = redTintBg，全站 chip 统一这一档）
      await tester.tap(find.text('学院'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('A学院').last);
      await tester.pumpAndSettle();
      expect(chipColor('A学院'), AppPalette.light.redTintBg);
      expect(chipColor('全部'), Colors.white);

      // 再选类型 → 两块都亮（它们是叠加关系，不是二选一）
      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('竞赛').last);
      await tester.pumpAndSettle();
      expect(chipColor('A学院'), AppPalette.light.redTintBg);
      expect(chipColor('竞赛'), AppPalette.light.redTintBg);
    });

    testWidgets('学院可以反复选，选完标签变成学院名', (tester) async {
      await tester.pumpWidget(_wrap(HomePage(source: source())));
      await tester.pumpAndSettle();

      // 没选的时候按钮写「学院」
      expect(find.text('学院'), findsOneWidget);
      expect(find.text('A学院的竞赛通知'), findsOneWidget);

      // 打开学院下拉 → 选 A学院
      await tester.tap(find.text('学院'));
      await tester.pumpAndSettle();
      expect(find.text('全部学院'), findsOneWidget);

      await tester.tap(find.text('A学院').last);
      await tester.pumpAndSettle();
      expect(find.text('A学院的竞赛通知'), findsOneWidget);
      expect(find.text('B学院的通知'), findsNothing);

      // 再改回「全部学院」
      await tester.tap(find.text('A学院').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('全部学院').last);
      await tester.pumpAndSettle();
      expect(find.text('学院'), findsOneWidget);
      expect(find.text('A学院的竞赛通知'), findsOneWidget);
      expect(find.text('B学院的通知'), findsOneWidget);
    });
  });
}

/// 用本地产物当数据源，避免 widget 测试里发网络请求。
class _FileSource implements NoticeSource {
  _FileSource(this.file);

  final File file;

  @override
  Future<NoticeFeed> fetch({bool force = false}) async =>
      RemoteNoticeSource.parseFeed(file.readAsStringSync())!;
}

/// 固定几条数据，用来构造边界场景（比如筛出空结果）。
class _FixedSource implements NoticeSource {
  _FixedSource(this.notices);

  final List<Notice> notices;

  @override
  Future<NoticeFeed> fetch({bool force = false}) async =>
      NoticeFeed(notices: notices);
}
