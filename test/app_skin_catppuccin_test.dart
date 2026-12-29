import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_skin.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_appearance.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/ext/ext_models.dart';
import 'package:project_usst/data/ext/ext_store.dart';
import 'package:project_usst/data/ext/ext_theme_spec.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/models.dart';
import 'package:project_usst/data/notice_source.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/pages/ext/ext_page.dart';
import 'package:project_usst/pages/home_page.dart';
import 'package:project_usst/pages/life/widgets/life_exam_card.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/pages/life/widgets/quick_tools_row.dart';
import 'package:project_usst/pages/life/widgets/rollcall_card.dart';
import 'package:project_usst/pages/profile/widgets/profile_widgets.dart';
import 'package:project_usst/pages/settings_page.dart';
import 'package:project_usst/pages/today/models/course_theme.dart';
import 'package:project_usst/services/ext/ext_host.dart';
import 'package:project_usst/services/webview_env.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

List<String> _findWhiteSurfaces(WidgetTester tester) {
  final found = <String>[];
  for (final element in find.byType(Material).evaluate()) {
    final material = element.widget as Material;
    if (material.color == Colors.white) {
      found.add('Material(color: Colors.white)');
    }
  }
  for (final element in find.byType(ColoredBox).evaluate()) {
    final box = element.widget as ColoredBox;
    if (box.color == Colors.white) {
      found.add('ColoredBox(color: Colors.white)');
    }
  }
  for (final element in find.byType(Container).evaluate()) {
    final container = element.widget as Container;
    final decoration = container.decoration;
    if (decoration is BoxDecoration && decoration.color == Colors.white) {
      found.add('Container(BoxDecoration(color: Colors.white))');
    }
    if (container.color == Colors.white) {
      found.add('Container(color: Colors.white)');
    }
  }
  return found;
}

void main() {
  const catppuccinPluginId = 'com.litang.theme.catppuccin';
  final catppuccinSkinId = extSkinId(catppuccinPluginId);
  final catppuccinThemeJson = jsonDecode(
    File('tools/plugin/examples/catppuccin-theme/theme.json')
        .readAsStringSync(),
  );
  final catppuccinSpec = ExtThemeSpec.fromJson(catppuccinThemeJson);
  final (lightPalette, lightSkin) = catppuccinSpec.toPaletteAndSkin(
    brightness: Brightness.light,
    skinId: catppuccinSkinId,
    fallbackName: 'Catppuccin',
  );
  final (darkPalette, darkSkin) = catppuccinSpec.toPaletteAndSkin(
    brightness: Brightness.dark,
    skinId: catppuccinSkinId,
    fallbackName: 'Catppuccin',
  );

  setUp(() {
    AppAppearance.instance.debugReset();
  });

  group('Catppuccin Latte / Mocha 对比度与色板门禁', () {
    test('Latte 与 Mocha 的文字/状态/分类/角色色全部满足 WCAG AA (≥ 4.5:1)', () {
      for (final (name, p, skin) in <(String, AppPalette, AppSkin)>[
        ('Latte', lightPalette, lightSkin),
        ('Mocha', darkPalette, darkSkin),
      ]) {
        final backgrounds = <String, Color>{
          'card': p.card,
          'bg': p.bg,
          'surfaceMuted': p.surfaceMuted,
          'surfaceSubtle': p.surfaceSubtle,
        };
        backgrounds.forEach((bgName, bg) {
          expect(
            _contrast(p.textPrimary, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name textPrimary / $bgName',
          );
          expect(
            _contrast(p.textSecondary, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name textSecondary / $bgName',
          );
          expect(
            _contrast(p.textMuted, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name textMuted / $bgName',
          );
        });

        expect(
          _contrast(Colors.white, p.usstRed),
          greaterThanOrEqualTo(4.5),
          reason: '$name white / usstRed',
        );
        expect(
          _contrast(p.usstRedText, p.card),
          greaterThanOrEqualTo(4.5),
          reason: '$name usstRedText / card',
        );
        expect(
          _contrast(p.usstRedText, p.bg),
          greaterThanOrEqualTo(4.5),
          reason: '$name usstRedText / bg',
        );
        expect(
          _contrast(p.usstRedText, p.redTintBg),
          greaterThanOrEqualTo(4.5),
          reason: '$name usstRedText / redTintBg',
        );

        expect(
          _contrast(p.successText, p.successBg),
          greaterThanOrEqualTo(4.5),
          reason: '$name successText / successBg',
        );
        expect(
          _contrast(p.successText, p.successFaint),
          greaterThanOrEqualTo(4.5),
          reason: '$name successText / successFaint',
        );
        expect(
          _contrast(p.warningText, p.warningBg),
          greaterThanOrEqualTo(4.5),
          reason: '$name warningText / warningBg',
        );
        expect(
          _contrast(p.warningText, p.warningFaint),
          greaterThanOrEqualTo(4.5),
          reason: '$name warningText / warningFaint',
        );
        expect(
          _contrast(p.danger, p.dangerBg),
          greaterThanOrEqualTo(4.5),
          reason: '$name danger / dangerBg',
        );
        expect(
          _contrast(p.info, p.infoBg),
          greaterThanOrEqualTo(4.5),
          reason: '$name info / infoBg',
        );

        expect(p.noticeKind.keys, AppPalette.light.noticeKind.keys);
        p.noticeKind.forEach((kind, color) {
          final tagBg = Color.alphaBlend(color.withValues(alpha: 0.12), p.card);
          expect(
            _contrast(color, p.card),
            greaterThanOrEqualTo(4.5),
            reason: '$name noticeKind[$kind] / card',
          );
          expect(
            _contrast(color, tagBg),
            greaterThanOrEqualTo(4.5),
            reason: '$name noticeKind[$kind] / 12% tag',
          );
        });

        for (final role in AppAccentRole.values) {
          final colors = skin.roleOf(role);
          expect(colors, isNotNull, reason: '$name 缺少角色 $role');
          expect(
            _contrast(colors!.fg, colors.bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name role[$role] fg / bg',
          );
          expect(
            _contrast(colors.fg, p.card),
            greaterThanOrEqualTo(4.5),
            reason: '$name role[$role] fg / card',
          );
        }
      }
    });

    test('Mocha 状态浅底比 card 亮一档，避免糊进卡片', () {
      final p = darkPalette;
      final cardLum = p.card.computeLuminance();
      for (final entry in <String, Color>{
        'successFaint': p.successFaint,
        'successBg': p.successBg,
        'warningFaint': p.warningFaint,
        'warningBg': p.warningBg,
        'dangerBg': p.dangerBg,
        'infoBg': p.infoBg,
        'redTintBg': p.redTintBg,
      }.entries) {
        expect(
          entry.value.computeLuminance(),
          greaterThan(cardLum),
          reason: 'Mocha ${entry.key} 比 card 更暗',
        );
      }
    });

    test('Catppuccin 课程配色具备足够色相区分度且深色底暗字亮', () {
      final darkCoursePalettes = darkSkin.coursePalettes!;
      expect(lightSkin.coursePalettes, hasLength(greaterThanOrEqualTo(12)));
      expect(darkCoursePalettes, hasLength(greaterThanOrEqualTo(12)));

      for (final theme in darkCoursePalettes) {
        expect(theme.bg.computeLuminance(), lessThan(0.1));
        expect(theme.text.computeLuminance(), greaterThan(0.4));
      }

      final courses = <Course>[
        for (var i = 0; i < 6; i++)
          Course(
            name: '课程$i',
            room: '一教10$i',
            teacher: '老师$i',
            day: i % 5,
            start: 0,
            span: 2,
            weeks: const <int>[1],
          ),
      ];
      final map = buildCourseThemeMap(
        courses,
        brightness: Brightness.dark,
        overridePalettes: darkCoursePalettes,
      );
      expect(map.values.map((e) => e.accent).toSet().length, 6);
    });
  });

  group('Catppuccin Mocha 深色无白板漏网', () {
    testWidgets('Settings / Home / Life 卡片 / Profile 入口在 Mocha 下零纯白表面', (
      tester,
    ) async {
      final mochaTheme = AppTheme.dark(palette: darkPalette, skin: darkSkin);

      await tester.pumpWidget(
        MaterialApp(theme: mochaTheme, home: const SettingsPage()),
      );
      await tester.pumpAndSettle();
      expect(_findWhiteSurfaces(tester), isEmpty);

      await tester.pumpWidget(
        MaterialApp(
          theme: mochaTheme,
          home: const HomePage(source: DemoNoticeSource()),
        ),
      );
      await tester.pumpAndSettle();
      expect(_findWhiteSurfaces(tester), isEmpty);

      await tester.pumpWidget(
        MaterialApp(
          theme: mochaTheme,
          home: Scaffold(
            backgroundColor: darkPalette.bg,
            body: ListView(
              children: <Widget>[
                const QuickToolsRow(),
                RollcallCard(
                  targets: const <SignTarget>[],
                  error: null,
                  refreshing: false,
                  onRetry: () {},
                  onSign: (_) {},
                ),
                LifeExamCard(
                  now: () => DateTime(2026, 1, 1),
                  exams: const <LmsExam>[
                    LmsExam(
                      courseName: '线性代数',
                      examName: '期末考试',
                      termLabel: '2026-1',
                      timeText: '2026-01-10 09:00',
                      location: '一教 101',
                      teacher: '张老师',
                    ),
                  ],
                ),
                LifeTodoCard(
                  todos: const <LmsTodo>[],
                  cxWorks: const [],
                  onOpenTodo: (_) {},
                  onOpenCxWork: (_) {},
                ),
                const ProfileEntryRow(
                  children: <Widget>[
                    ProfileEntryCard(
                      icon: Icons.assessment_outlined,
                      label: '成绩总览',
                      role: AppAccentRole.grades,
                    ),
                    ProfileEntryCard(
                      icon: Icons.school_outlined,
                      label: '学业情况',
                      role: AppAccentRole.academic,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(_findWhiteSurfaces(tester), isEmpty);
    });
  });

  group('.ltplug v5 主题扩展协议', () {
    ExtPackage parsePayload(Map<String, dynamic> payload) =>
        ExtPackage.fromPayloadMap(
          payload,
          keyId: 'test-2026',
          rawEnvelopeJson: '{}',
          sha256Fingerprint: '0' * 64,
        );

    test('支持解析 tools/plugin/examples/catppuccin-theme 示例', () {
      final manifest = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/manifest.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final theme = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/theme.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final payload = <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        ...manifest,
        'theme': theme,
      };

      final pkg = parsePayload(payload);
      expect(pkg.isTheme, isTrue);
      expect(pkg.hasUi, isFalse);
      expect(pkg.hasWorker, isFalse);
      expect(pkg.minHostApi, kExtMinHostApiForSchema2);

      final (lightP, lightS) = pkg.themeSpec!.toPaletteAndSkin(
        brightness: Brightness.light,
        skinId: extSkinId(pkg.id),
        fallbackName: pkg.name,
      );
      expect(lightP.bg, lightPalette.bg);
      expect(lightP.usstRed, lightPalette.usstRed);
      expect(lightS.usesMultiAccent, isTrue);
      expect(
        lightS.roleOf(AppAccentRole.navToday)?.fg,
        lightSkin.roleOf(AppAccentRole.navToday)?.fg,
      );
    });

    test('theme 模式非法配置（缺 theme、非法色值、声明 navSlot）均拒绝', () {
      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.theme.missing',
          'name': 'Missing',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
        }),
        throwsA(isA<ExtException>()),
      );

      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.theme.badhex',
          'name': 'BadHex',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
          'theme': <String, dynamic>{
            'light': <String, dynamic>{'bg': 'not-a-color'},
          },
        }),
        throwsA(isA<ExtException>()),
      );

      expect(
        () => parsePayload(<String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.theme.badslot',
          'name': 'BadSlot',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
          'navSlot': <String, dynamic>{
            'slot': kExtNavSlot3,
            'label': '覆盖',
            'icon': 'apps',
          },
          'theme': <String, dynamic>{
            'light': <String, dynamic>{'bg': '#EFF1F5'},
          },
        }),
        throwsA(isA<ExtException>()),
      );
    });

    test('AppSkinRegistry 在主题插件启用/停用时自动切换与回退', () {
      final themeJson = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/theme.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final pkg = parsePayload(<String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.theme.custom',
        'name': '自定义皮肤',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
        'uiMode': 'theme',
        'theme': themeJson,
      });

      final enabledRec = ExtRecord(
        package: pkg,
        enabled: true,
        installedAt: DateTime(2026, 1, 1),
      );
      final (p1, s1) = AppSkinRegistry.resolve(
        skinId: extSkinId(pkg.id),
        brightness: Brightness.dark,
        extRecords: <ExtRecord>[enabledRec],
      );
      expect(s1.id, extSkinId(pkg.id));
      expect(p1.bg, darkPalette.bg);

      final disabledRec = enabledRec.copyWith(enabled: false);
      final (p2, s2) = AppSkinRegistry.resolve(
        skinId: extSkinId(pkg.id),
        brightness: Brightness.dark,
        extRecords: <ExtRecord>[disabledRec],
      );
      expect(s2.id, kDefaultSkinId);
      expect(p2, AppPalette.dark);
    });
  });

  group('Settings / ExtPage / 导航与组件集成', () {
    testWidgets('SettingsPage 可在理堂默认与 Catppuccin 之间切换', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      addTearDown(ExtHost.instance.debugReset);

      final pkg = ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': catppuccinPluginId,
          'name': 'Catppuccin 主题',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
          'theme': catppuccinThemeJson,
        },
        keyId: 'test-2026',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: '0' * 64,
      );
      ExtHost.instance.records.value = <ExtRecord>[
        ExtRecord(
          package: pkg,
          enabled: true,
          installedAt: DateTime(2026, 1, 1),
        ),
      ];

      await tester.pumpWidget(
        ListenableBuilder(
          listenable: AppAppearance.instance.skinId,
          builder: (context, _) {
            final (p, s) = AppSkinRegistry.resolve(
              skinId: AppAppearance.instance.skinId.value,
              brightness: Brightness.light,
              extRecords: ExtHost.instance.records.value,
            );
            return MaterialApp(
              theme: AppTheme.light(palette: p, skin: s),
              home: const SettingsPage(),
            );
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('界面风格'), findsOneWidget);
      expect(find.text('理堂默认'), findsOneWidget);
      expect(find.text('浅色主题色'), findsOneWidget);

      await tester.tap(find.text('界面风格'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Catppuccin（扩展）'));
      await tester.pumpAndSettle();

      expect(AppAppearance.instance.skinId.value, catppuccinSkinId);
      expect(find.text('当前配色色板'), findsOneWidget);
      expect(find.text('浅色主题色'), findsNothing);

      await tester.tap(find.text('界面风格'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('理堂默认'));
      await tester.pumpAndSettle();

      expect(AppAppearance.instance.skinId.value, kDefaultSkinId);
      expect(find.text('浅色主题色'), findsOneWidget);

      AppAppearance.instance.skinId.value = 'builtin.catppuccin';
      await tester.pumpAndSettle();

      expect(tester.element(find.byType(SettingsPage)).skin.id, kDefaultSkinId);
      expect(find.text('理堂默认'), findsOneWidget);
      expect(find.text('浅色主题色'), findsOneWidget);
    });

    testWidgets('Catppuccin 下 AppBottomNav 与 AppIconBadge 启用分域强调色', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      final theme = AppTheme.light(palette: lightPalette, skin: lightSkin);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: const Center(
              child: AppIconBadge(
                icon: Icons.bolt_outlined,
                role: AppAccentRole.dorm,
              ),
            ),
            bottomNavigationBar: AppBottomNav(index: 1, onSelected: (_) {}),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final badgeIcon = tester.widget<Icon>(
        find.descendant(
          of: find.byType(AppIconBadge),
          matching: find.byType(Icon),
        ),
      );
      expect(badgeIcon.color, lightSkin.roleOf(AppAccentRole.dorm)!.fg);

      final navTheme = tester.widget<NavigationBarTheme>(
        find.byType(NavigationBarTheme).last,
      );
      expect(
        navTheme.data.indicatorColor,
        lightSkin.roleOf(AppAccentRole.navLife)!.bg,
      );
    });

    testWidgets('ExtPage 可展示并一键启用主题扩展包', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('ext_theme_page_');
      ExtStore.directoryOverride = () async => tempDir;
      AppWebViewEnv.skipPlatformInitForTest = true;
      addTearDown(() async {
        await ExtHost.instance.debugReset();
        AppWebViewEnv.debugReset();
        ExtStore.directoryOverride = null;
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await ExtHost.instance.debugReset();
      await tester.runAsync(() => ExtHost.instance.bootstrap());

      final themeJson = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/theme.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final pkg = ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.theme.catppuccin',
          'name': 'Catppuccin 主题',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
          'theme': themeJson,
        },
        keyId: 'test-2026',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'abcd',
      );
      ExtHost.instance.records.value = <ExtRecord>[
        ExtRecord(
          package: pkg,
          enabled: true,
          installedAt: DateTime(2026, 1, 1),
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const ExtPage()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Catppuccin 主题'), findsOneWidget);
      await tester.tap(find.text('Catppuccin 主题'));
      await tester.pumpAndSettle();

      expect(
        AppAppearance.instance.skinId.value,
        extSkinId('com.litang.theme.catppuccin'),
      );
      expect(find.text('使用中'), findsOneWidget);
    });

    test('theme 模式严格拒绝 workerHtml/uiHtml/permissions/allowedHosts 及超限配置', () {
      ExtPackage parsePayload(Map<String, dynamic> payload) =>
          ExtPackage.fromPayloadMap(
            payload,
            keyId: 'test-2026',
            rawEnvelopeJson: '{}',
            sha256Fingerprint: '0' * 64,
          );

      Map<String, dynamic> baseThemePayload() => <String, dynamic>{
        'schemaVersion': kExtSchemaVersion,
        'id': 'com.litang.theme.strict',
        'name': 'Strict',
        'version': '1.0.0',
        'minHostApi': kExtHostApiVersion,
        'uiMode': 'theme',
        'theme': <String, dynamic>{
          'light': <String, dynamic>{'bg': '#EFF1F5'},
        },
      };

      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'uiHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'permissions': <String>['storage'],
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'allowedHosts': <String>['api.example.com'],
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'uiMode': 'webview',
          'workerHtml': '<html></html>',
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'theme': <String, dynamic>{
            'displayName': 'a' * 33,
            'light': <String, dynamic>{'bg': '#EFF1F5'},
          },
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'theme': <String, dynamic>{
            'previewSwatches': List<String>.filled(9, '#112233'),
            'light': <String, dynamic>{'bg': '#EFF1F5'},
          },
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'theme': <String, dynamic>{
            'light': <String, dynamic>{'palette': 'not-a-map'},
          },
        }),
        throwsA(isA<ExtException>()),
      );
      expect(
        () => parsePayload(<String, dynamic>{
          ...baseThemePayload(),
          'theme': <String, dynamic>{
            'light': <String, dynamic>{
              'coursePalettes': List<Map<String, String>>.filled(
                33,
                <String, String>{
                  'bg': '#FFFFFF',
                  'border': '#CCCCCC',
                  'text': '#111111',
                  'subText': '#222222',
                  'accent': '#333333',
                },
              ),
            },
          },
        }),
        throwsA(isA<ExtException>()),
      );
    });

    test('AppSkinRegistry 缓存并在指纹变化时自动失效', () {
      AppSkinRegistry.clearCache();
      final themeJson = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/theme.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;

      ExtRecord makeRec(String fp) => ExtRecord(
        package: ExtPackage.fromPayloadMap(
          <String, dynamic>{
            'schemaVersion': kExtSchemaVersion,
            'id': 'com.litang.theme.cached',
            'name': '缓存皮肤',
            'version': '1.0.0',
            'minHostApi': kExtHostApiVersion,
            'uiMode': 'theme',
            'theme': themeJson,
          },
          keyId: 'test-2026',
          rawEnvelopeJson: '{}',
          sha256Fingerprint: fp,
        ),
        enabled: true,
        installedAt: DateTime(2026, 1, 1),
      );

      final rec1 = makeRec('fp-1');
      final (p1, s1) = AppSkinRegistry.resolve(
        skinId: extSkinId(rec1.id),
        brightness: Brightness.light,
        extRecords: <ExtRecord>[rec1],
      );
      final (p2, s2) = AppSkinRegistry.resolve(
        skinId: extSkinId(rec1.id),
        brightness: Brightness.light,
        extRecords: <ExtRecord>[rec1],
      );
      expect(identical(p1, p2), isTrue);
      expect(identical(s1, s2), isTrue);

      final rec2 = makeRec('fp-2');
      final (p3, s3) = AppSkinRegistry.resolve(
        skinId: extSkinId(rec2.id),
        brightness: Brightness.light,
        extRecords: <ExtRecord>[rec2],
      );
      expect(identical(p1, p3), isFalse);
      expect(identical(s1, s3), isFalse);
    });

    testWidgets('停用正在使用的主题插件会回退默认皮肤，SettingsPage 同步回落', (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('ext_theme_disable_');
      ExtStore.directoryOverride = () async => tempDir;
      AppWebViewEnv.skipPlatformInitForTest = true;
      addTearDown(() async {
        await ExtHost.instance.debugReset();
        AppWebViewEnv.debugReset();
        ExtStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await ExtHost.instance.debugReset();
      await tester.runAsync(() => ExtHost.instance.bootstrap());

      final themeJson = jsonDecode(
        File('tools/plugin/examples/catppuccin-theme/theme.json')
            .readAsStringSync(),
      ) as Map<String, dynamic>;
      final pkg = ExtPackage.fromPayloadMap(
        <String, dynamic>{
          'schemaVersion': kExtSchemaVersion,
          'id': 'com.litang.theme.catppuccin',
          'name': 'Catppuccin 主题',
          'version': '1.0.0',
          'minHostApi': kExtHostApiVersion,
          'uiMode': 'theme',
          'theme': themeJson,
        },
        keyId: 'test-2026',
        rawEnvelopeJson: '{}',
        sha256Fingerprint: 'abcd',
      );
      ExtHost.instance.records.value = <ExtRecord>[
        ExtRecord(
          package: pkg,
          enabled: true,
          installedAt: DateTime(2026, 1, 1),
        ),
      ];
      AppAppearance.instance.skinId.value = extSkinId(pkg.id);

      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const ExtPage()),
      );
      await tester.pump();

      final previousCacheDirectory = CacheStore.directoryOverride;
      CacheStore.directoryOverride = () async => tempDir;
      try {
        await tester.tap(find.byType(Switch));
        await tester.pump();
        for (
          var i = 0;
          i < 50 &&
              (ExtHost.instance.records.value.single.enabled ||
                  AppAppearance.instance.skinId.value != kDefaultSkinId);
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      } finally {
        CacheStore.directoryOverride = previousCacheDirectory;
      }
      await tester.pumpAndSettle();

      expect(ExtHost.instance.records.value.single.enabled, isFalse);
      expect(AppAppearance.instance.skinId.value, kDefaultSkinId);

      // 若持久化指向不存在的插件 ID，SettingsPage 应干净回退到默认外观项
      AppAppearance.instance.skinId.value = 'ext:com.litang.theme.missing';
      await tester.pumpWidget(
        MaterialApp(theme: AppTheme.light(), home: const SettingsPage()),
      );
      await tester.pumpAndSettle();
      expect(find.text('界面风格'), findsNothing);
      expect(find.text('浅色主题色'), findsOneWidget);
    });

    test('lib/data/ext 全部文件与外观配置不依赖 material、widgets 或 pages', () {
      final extFiles = Directory('lib/data/ext')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .map((f) => f.path);
      final targets = <String>[...extFiles, 'lib/data/app_appearance.dart'];
      expect(targets.length, greaterThanOrEqualTo(5));
      for (final path in targets) {
        final directiveLines = File(path)
            .readAsLinesSync()
            .where(
              (l) =>
                  l.trimLeft().startsWith('import ') ||
                  l.trimLeft().startsWith('export '),
            )
            .join('\n');
        expect(
          directiveLines.contains('package:flutter/material.dart'),
          isFalse,
          reason: '$path 不应依赖 material.dart',
        );
        expect(
          directiveLines.contains('package:flutter/widgets.dart'),
          isFalse,
          reason: '$path 不应依赖 widgets.dart',
        );
        expect(
          directiveLines.contains('pages/'),
          isFalse,
          reason: '$path 不应依赖 pages/',
        );
        expect(
          directiveLines.contains('widgets/'),
          isFalse,
          reason: '$path 不应依赖 widgets/',
        );
      }
      for (final path in <String>[
        'lib/data/ext/ext_theme_spec.dart',
        'lib/data/app_appearance.dart',
      ]) {
        final src = File(path).readAsStringSync();
        expect(src.contains('app_skin.dart'), isFalse);
        expect(src.contains('app_palette.dart'), isFalse);
      }
    });
  });
}
