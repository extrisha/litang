import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/pages/login_page.dart';
import 'package:project_usst/pages/map/widgets/map_hud.dart';
import 'package:project_usst/pages/map_page.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/widgets/app_layout.dart';
import 'package:project_usst/widgets/app_overlays.dart';

const compactViewport = Size(390, 844);
const mediumViewport = Size(820, 900);
const expandedViewport = Size(1280, 800);

void main() {
  group('AppLayout', () {
    test('classifies compact, medium and expanded widths', () {
      expect(AppLayout.classForWidth(390), AppWidthClass.compact);
      expect(AppLayout.classForWidth(719), AppWidthClass.compact);
      expect(AppLayout.classForWidth(720), AppWidthClass.medium);
      expect(AppLayout.classForWidth(920), AppWidthClass.medium);
      expect(AppLayout.classForWidth(1079), AppWidthClass.medium);
      expect(AppLayout.classForWidth(1080), AppWidthClass.expanded);
    });

    test('treats widths from the rail breakpoint as wide', () {
      expect(AppLayout.isWideWidth(390), isFalse);
      expect(AppLayout.isWideWidth(719), isFalse);
      expect(AppLayout.isWideWidth(720), isTrue);
      expect(AppLayout.isWideWidth(1080), isTrue);
    });

    test('centers content while preserving the minimum horizontal inset', () {
      expect(AppLayout.horizontalInset(390, minHorizontal: 16), 16);
      expect(AppLayout.horizontalInset(860, minHorizontal: 16), 16);
      expect(AppLayout.horizontalInset(1280, minHorizontal: 16), 220);
      expect(
        AppLayout.horizontalInset(
          1280,
          maxContentWidth: AppContentWidth.form,
          minHorizontal: 16,
        ),
        400,
      );
    });
  });

  test('AppContentWidth tiers increase strictly by intended use', () {
    const widths = [
      AppContentWidth.mapOverlay,
      AppContentWidth.form,
      AppContentWidth.dialog,
      AppContentWidth.reading,
      AppContentWidth.standard,
      AppContentWidth.wide,
      AppContentWidth.dashboard,
    ];
    for (var index = 1; index < widths.length; index++) {
      expect(widths[index], greaterThan(widths[index - 1]));
    }
  });

  for (final viewport in [compactViewport, mediumViewport, expandedViewport]) {
    testWidgets('HomePage lays out at ${viewport.width.toInt()} dp', (
      tester,
    ) async {
      await _pumpPage(
        tester,
        viewport,
        HomePage(source: const DemoNoticeSource()),
      );

      expect(find.byType(HomePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('MapPage uses a full-width top bar at 390 dp', (tester) async {
    await _pumpPage(tester, compactViewport, MapPage());

    final topBar = find.byType(MapTopBar);
    expect(topBar, findsOneWidget);
    expect(tester.getSize(topBar).width, closeTo(compactViewport.width, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('MapPage limits the top bar width at 1280 dp', (tester) async {
    await _pumpPage(tester, expandedViewport, MapPage());

    final topBar = find.byType(MapTopBar);
    expect(topBar, findsOneWidget);
    expect(
      tester.getSize(topBar).width,
      lessThanOrEqualTo(AppContentWidth.mapOverlay),
    );
    expect(tester.takeException(), isNull);
  });

  for (final viewport in [compactViewport, expandedViewport]) {
    testWidgets('SettingsPage lays out at ${viewport.width.toInt()} dp', (
      tester,
    ) async {
      await _pumpPage(tester, viewport, SettingsPage());

      expect(find.byType(SettingsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('LoginPage constrains its form at 1280 dp', (tester) async {
    await _pumpPage(tester, expandedViewport, const LoginPage());

    final fieldRect = tester.getRect(find.byType(TextField).first);
    expect(fieldRect.width, lessThanOrEqualTo(AppContentWidth.form));
    expect(fieldRect.center.dx, closeTo(expandedViewport.width / 2, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('showAppSheet centers a modal dialog at 820 dp', (tester) async {
    const sheetKey = ValueKey('sheet content');
    await _pumpPage(
      tester,
      mediumViewport,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () {
              showAppSheet<void>(
                context: context,
                builder: (_) => const SizedBox(
                  key: sheetKey,
                  width: double.infinity,
                  height: 100,
                ),
              );
            },
            child: const Text('打开弹层'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开弹层'));
    await tester.pumpAndSettle();

    final content = find.byKey(sheetKey);
    expect(content, findsOneWidget);
    final route = ModalRoute.of(tester.element(content));
    expect(route, isA<PopupRoute<void>>());
    final surface = find.ancestor(of: content, matching: find.byType(Material));
    expect(surface, findsWidgets);
    final rect = tester.getRect(surface.first);
    expect(rect.width, lessThanOrEqualTo(AppContentWidth.dialog));
    expect(rect.center.dx, closeTo(mediumViewport.width / 2, 0.01));
    expect(rect.center.dy, closeTo(mediumViewport.height / 2, 0.01));
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpPage(WidgetTester tester, Size viewport, Widget page) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = viewport;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(MaterialApp(theme: AppTheme.light(), home: page));
  await tester.pump(const Duration(milliseconds: 400));
}
