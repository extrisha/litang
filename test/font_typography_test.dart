import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/data/campus_labels.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/widget_appearance.dart';
import 'package:project_usst/pages/about_page.dart';
import 'package:project_usst/pages/classroom/empty_classroom_tab.dart';
import 'package:project_usst/pages/life/widgets/life_course_card.dart';
import 'package:project_usst/pages/life/widgets/sign_number_dialog.dart';
import 'package:project_usst/pages/map/widgets/map_hud.dart';
import 'package:project_usst/pages/profile/widgets/profile_widgets.dart';
import 'package:project_usst/pages/widget/widget_preview_card.dart';
import 'package:project_usst/widgets/app_choice_chip.dart';
import 'package:project_usst/widgets/app_disclosure.dart';
import 'package:project_usst/widgets/app_segmented_control.dart';
import 'package:project_usst/widgets/desktop_title_bar.dart';
import 'package:project_usst/widgets/filter_panel.dart';

/// 模拟 Android 14+ 200% 非线性缩放曲线：小字（≤14）放大 2x，大字（≥28）压扁到 1.2x。
class _NonlinearTextScaler extends TextScaler {
  const _NonlinearTextScaler();

  @override
  double get textScaleFactor => 2.0;

  @override
  double scale(double fontSize) {
    if (fontSize <= 14) return fontSize * 2.0;
    if (fontSize >= 28) return fontSize * 1.2;
    final t = (fontSize - 14) / 14;
    return fontSize * (2.0 - 0.8 * t);
  }
}

Widget _hostWithDesktopFont(
  Widget child, {
  double textScale = 1,
  TextScaler? scaler,
}) {
  return MaterialApp(
    theme: AppTheme.light(),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: scaler ?? TextScaler.linear(textScale)),
      child: inner!,
    ),
    home: Scaffold(
      body: DefaultTextStyle(
        style: const TextStyle(
          fontFamily: 'TestDesktopSans',
          fontFamilyFallback: <String>['FallbackA'],
        ),
        child: Center(child: child),
      ),
    ),
  );
}

void main() {
  group('字体继承与 RichText 缩放', () {
    testWidgets('AppChoiceChip / AppSegmentedControl / MapLabelChip 保留祖先字体', (
      tester,
    ) async {
      await tester.pumpWidget(
        _hostWithDesktopFont(
          Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              AppChoiceChip(label: '筛选芯片', selected: true, onTap: () {}),
              AppSegmentedControl<int>(
                segments: const <({int value, String label})>[
                  (value: 0, label: '分段一'),
                  (value: 1, label: '分段二'),
                ],
                selected: 0,
                onChanged: (_) {},
              ),
              MapLabelChip(
                label: const CampusLabel(
                  name: '思晏堂',
                  anchor: Offset(0.5, 0.5),
                  lat: 31.29,
                  lng: 121.55,
                ),
                selected: false,
                onTap: () {},
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      for (final text in <String>['筛选芯片', '分段一', '思晏堂']) {
        final rich = tester.widget<RichText>(
          find
              .descendant(of: find.text(text), matching: find.byType(RichText))
              .first,
        );
        expect(rich.text.style?.fontFamily, 'TestDesktopSans', reason: text);
        expect(
          rich.text.style?.fontFamilyFallback,
          contains('FallbackA'),
          reason: text,
        );
      }
    });

    testWidgets('EmptyClassroomTab 检索统计行继承字体与系统缩放', (tester) async {
      await tester.pumpWidget(
        _hostWithDesktopFont(const EmptyClassroomTab(), textScale: 2),
      );
      await tester.pumpAndSettle();

      final richFinder = find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText().contains('本地教室清单'),
      );
      expect(richFinder, findsOneWidget);
      final rich = tester.widget<RichText>(richFinder);
      expect(rich.text.style?.fontFamily, 'TestDesktopSans');
      expect(rich.textScaler, const TextScaler.linear(2));
    });
  });

  group('大字号下固定容器不裁切', () {
    testWidgets('AboutPage 图标、ProfileUserCard 头像与 DesktopTitleBar 2.5x 不溢出', (
      tester,
    ) async {
      PackageInfo.setMockInitialValues(
        appName: '理堂',
        packageName: 'com.example.project_usst',
        version: '1.0.0',
        buildNumber: '1',
        buildSignature: '',
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _hostWithDesktopFont(
          Column(
            children: <Widget>[
              const DesktopTitleBar(),
              ProfileUserCard(
                loggedIn: true,
                nickname: '测试同学',
                studentId: '20250001',
                avatar: '🎓',
                collegeLine: '光电学院',
                onTap: () {},
              ),
              const Expanded(child: AboutPage()),
            ],
          ),
          textScale: 2.5,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('理堂'), findsAtLeastNWidgets(1));
    });

    testWidgets('可搜索 FilterPanel 在 2x 字号下高度自适应且无溢出', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final key = GlobalKey();
      await tester.pumpWidget(
        _hostWithDesktopFont(
          Builder(
            builder: (context) => Align(
              alignment: Alignment.topLeft,
              child: ElevatedButton(
                key: key,
                onPressed: () => showFilterPanel(
                  context: context,
                  anchorKey: key,
                  searchable: true,
                  items: const <FilterOption>[
                    FilterOption(value: 'a', label: '选项一'),
                    FilterOption(value: 'b', label: '选项二'),
                  ],
                ),
                child: const Text('打开'),
              ),
            ),
          ),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();

      expect(find.byType(FilterPanel), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('SignNumberDialog 4 位/6 位在 2.5x 字号下包 FittedBox 且无溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      for (final length in <int>[4, 6]) {
        await tester.pumpWidget(
          _hostWithDesktopFont(
            SignNumberDialog(courseName: '高等数学', length: length),
            textScale: 2.5,
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '12');
        await tester.pump();

        expect(
          find.descendant(
            of: find.byType(SignNumberDialog),
            matching: find.byType(FittedBox),
          ),
          findsNWidgets(length),
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('MapLabelChip 在 20px 固定高度容器 + 2.5x 字号下保留字体且不裁切', (
      tester,
    ) async {
      await tester.pumpWidget(
        _hostWithDesktopFont(
          SizedBox(
            width: 72,
            height: 20,
            child: MapLabelChip(
              label: const CampusLabel(
                name: '图文信息中心',
                anchor: Offset(0.5, 0.5),
                lat: 31.29,
                lng: 121.55,
              ),
              selected: false,
              onTap: () {},
            ),
          ),
          textScale: 2.5,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byType(MapLabelChip),
          matching: find.byType(FittedBox),
        ),
        findsOneWidget,
      );
      final rich = tester.widget<RichText>(
        find
            .descendant(
              of: find.text('图文信息中心'),
              matching: find.byType(RichText),
            )
            .first,
      );
      expect(rich.text.style?.fontFamily, 'TestDesktopSans');
      expect(tester.takeException(), isNull);
    });

    testWidgets('SpaceBookingPage 同款带图标 TabBar 在 2.5x 字号下不溢出', (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final source = File('lib/pages/space/space_booking_page.dart')
          .readAsStringSync();
      expect(source, contains('FittedBox'));

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          builder: (context, inner) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2.5)),
            child: inner!,
          ),
          home: DefaultTabController(
            length: 2,
            child: Scaffold(
              appBar: AppBar(
                title: const Text('空间预约'),
                bottom: TabBar(
                  indicatorWeight: 3,
                  labelStyle: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: AppType.body,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontWeight: FontWeight.normal,
                    fontSize: AppType.body,
                  ),
                  tabs: <Widget>[
                    Tab(
                      icon: const Icon(Icons.meeting_room_outlined, size: 20),
                      iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 44),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('研修空间', maxLines: 1, softWrap: false),
                        ),
                      ),
                    ),
                    Tab(
                      icon: const Icon(Icons.calendar_today_outlined, size: 20),
                      iconMargin: const EdgeInsets.only(bottom: AppSpace.xs),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 44),
                        child: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('我的预约', maxLines: 1, softWrap: false),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              body: const TabBarView(
                children: <Widget>[SizedBox(), SizedBox()],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('LifeCourseCard 与 AppDisclosureSection 在非线性 TextScaler 下无溢出', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _hostWithDesktopFont(
          SingleChildScrollView(
            child: Column(
              children: <Widget>[
                LifeCourseCard(
                  courseInfos: const <LmsCourseInfo>[
                    LmsCourseInfo(
                      id: '1',
                      name: '高等数学（下）长课程名称测试换行',
                      teacher: '张老师',
                      termCode: '2025-2026-1',
                    ),
                  ],
                  onOpenCourse: (_) {},
                  coursesLoading: false,
                  coursesError: null,
                  showChaoxingCourses: false,
                  onToggleSource: () {},
                  onRetry: () {},
                  onLoginChaoxing: () {},
                ),
                const SizedBox(height: AppSpace.md),
                const AppDisclosureSection(
                  index: 12,
                  title: '第一章 极限与连续',
                  countLabel: '5 个章节',
                  children: <Widget>[],
                ),
              ],
            ),
          ),
          scaler: const _NonlinearTextScaler(),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final badgeBox = tester.getSize(
        find
            .ancestor(of: find.text('12'), matching: find.byType(Container))
            .first,
      );
      // 11 * 2.0 / 11 * 28 = 56（而不是 scale(28) = 33.6）
      expect(badgeBox.height, greaterThanOrEqualTo(56));
    });
  });

  group('Windows 字体与小组件预览对齐', () {
    int readOtfWeightClass(File file) {
      final bytes = file.readAsBytesSync();
      final data = ByteData.sublistView(bytes);
      final numTables = data.getUint16(4);
      for (var i = 0; i < numTables; i++) {
        final offset = 12 + i * 16;
        final tag = String.fromCharCodes(bytes.sublist(offset, offset + 4));
        if (tag == 'OS/2') {
          final tableOffset = data.getUint32(offset + 8);
          return data.getUint16(tableOffset + 4);
        }
      }
      fail('${file.path} 缺少 OS/2 表');
    }

    test('Windows 桌面字体包含 400 / 600 / 700 且构建脚本指向 SemiBold', () {
      const fontsDir = 'windows/runner/resources/fonts';
      expect(File('$fontsDir/NotoSansSC-Medium.otf').existsSync(), isFalse);
      expect(readOtfWeightClass(File('$fontsDir/NotoSansSC-Regular.otf')), 400);
      expect(
        readOtfWeightClass(File('$fontsDir/NotoSansSC-SemiBold.otf')),
        600,
      );
      expect(readOtfWeightClass(File('$fontsDir/NotoSansSC-Bold.otf')), 700);
      final buildScript = File('tools/release/build_windows.mjs')
          .readAsStringSync();
      expect(buildScript, contains('NotoSansSC-SemiBold.otf'));
    });

    testWidgets('WidgetPreviewCard 与原生字号对齐且 2x 字号钳制在 1.15x', (tester) async {
      await tester.pumpWidget(
        _hostWithDesktopFont(
          const SizedBox(
            width: 360,
            child: WidgetPreviewCard(appearance: WidgetAppearance.defaults),
          ),
          textScale: 2,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final courseText = tester.widget<Text>(find.text('高等数学 (下)'));
      expect(courseText.style?.fontSize, AppType.footnote);
      expect(
        MediaQuery.textScalerOf(tester.element(find.text('高等数学 (下)')))
            .scale(12),
        closeTo(12 * 1.15, 0.01),
      );

      final source = File('lib/pages/widget/widget_preview_card.dart')
          .readAsStringSync();
      expect(source, isNot(contains('AppType.micro')));
    });
  });
}
