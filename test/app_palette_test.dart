import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_skin.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_appearance.dart';
import 'package:project_usst/pages/today/models/course_theme.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

Widget _host(Widget child, {required ThemeData theme}) {
  return MaterialApp(
    theme: theme,
    home: Scaffold(body: child),
  );
}

void main() {
  test('浅色 palette 就是 AppColors 的值（老代码不用改）', () {
    const p = AppPalette.light;
    expect(p.bg, AppColors.bg);
    expect(p.card, AppColors.card);
    expect(p.textPrimary, AppColors.textPrimary);
    expect(p.textSecondary, AppColors.textSecondary);
    expect(p.border, AppColors.border);
    expect(p.surfaceMuted, AppColors.surfaceMuted);
    expect(p.usstRed, AppColors.usstRed);
    expect(p.pressOverlay, AppColors.pressOverlay);
  });

  test('深色 palette 在面/字/线上与浅色相反', () {
    const light = AppPalette.light;
    const dark = AppPalette.dark;
    // 底色更暗、文字更亮
    expect(dark.bg.computeLuminance(), lessThan(light.bg.computeLuminance()));
    expect(
      dark.textPrimary.computeLuminance(),
      greaterThan(light.textPrimary.computeLuminance()),
    );
    // 卡片要比页面底色亮一档，否则卡片看不出边界
    expect(
      dark.card.computeLuminance(),
      greaterThan(dark.bg.computeLuminance()),
    );
    // 深色下按压反馈是"变亮"，浅色下是"变暗"
    expect(dark.pressOverlay, isNot(light.pressOverlay));
  });

  test('深色下正文与卡片的对比度够用（≥ 7:1，AAA 正文）', () {
    const p = AppPalette.dark;
    final l1 = p.textPrimary.computeLuminance();
    final l2 = p.card.computeLuminance();
    final contrast = (l1 > l2)
        ? (l1 + 0.05) / (l2 + 0.05)
        : (l2 + 0.05) / (l1 + 0.05);
    expect(contrast, greaterThan(7));
  });

  test('两套主题都把 palette 挂进 extensions', () {
    expect(AppTheme.light().extension<AppPalette>(), same(AppPalette.light));
    expect(AppTheme.dark().extension<AppPalette>(), same(AppPalette.dark));
  });

  test('浅色主题的输出与重构前等价（抽查框架组件）', () {
    final theme = AppTheme.light();
    expect(theme.scaffoldBackgroundColor, AppColors.bg);
    // 导航栏和页面同色（不是白卡）：白栏会在浅灰页面上浮一条，且 M3 的
    // primary tint 会让它下拉时泛红
    expect(theme.appBarTheme.backgroundColor, AppColors.bg);
    expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
    expect(theme.chipTheme.selectedColor, AppColors.usstRed);
    expect(theme.dividerTheme.color, AppColors.divider);
    // 按压高亮比 pressOverlay 再深一档（12%），裸 InkWell 行才看得出反馈
    expect(theme.highlightColor.a, closeTo(0.12, 0.001));
  });

  testWidgets('浅色主题下 context.palette 是浅色', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            expect(context.palette.bg, AppPalette.light.bg);
            return const SizedBox();
          },
        ),
        theme: AppTheme.light(),
      ),
    );
  });

  testWidgets('深色主题下 context.palette 是深色', (tester) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            expect(context.palette.bg, AppPalette.dark.bg);
            expect(context.palette.card, AppPalette.dark.card);
            return const SizedBox();
          },
        ),
        theme: AppTheme.dark(),
      ),
    );
  });

  // -------------------------------------------------------------------------
  // 对比度棘轮
  //
  // 起因：textMuted(#9CA3AF) 在白卡上只有 2.54:1、11pt 的 textSecondary
  // (#8A8A8E) 3.44:1，而它们正是占位/副标题这类**小字**的颜色。小字必须按
  // WCAG AA 正文的 4.5:1 来算（不是 18pt 以上才用的 3:1）。
  //
  // 这里把「容器色 × 文字色」的组合钉住，以后改色值会立刻失败，而不是等真机
  // 上看不出来才发现。
  // -------------------------------------------------------------------------
  double contrast(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final hi = la > lb ? la : lb;
    final lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  group('对比度 ≥ 4.5:1（AA 正文）', () {
    test('浅色：正文/次要/三级文字在各层底色上都达标', () {
      const p = AppPalette.light;
      final backgrounds = <String, Color>{
        '卡片': p.card,
        '页面底': p.bg,
        'chip 底': AppColors.surfaceMuted,
        '更浅的分组底': AppColors.surfaceFaint,
      };
      backgrounds.forEach((name, bg) {
        expect(
          contrast(p.textPrimary, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textPrimary / $name',
        );
        expect(
          contrast(p.textSecondary, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textSecondary / $name',
        );
        expect(
          contrast(p.textMuted, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textMuted / $name',
        );
      });
    });

    test('深色：正文/次要/三级文字在各层底色上都达标', () {
      const p = AppPalette.dark;
      final backgrounds = <String, Color>{
        '卡片': p.card,
        '页面底': p.bg,
        'chip 底': p.surfaceMuted,
        '更浅的分组底': p.surfaceSubtle,
      };
      backgrounds.forEach((name, bg) {
        expect(
          contrast(p.textPrimary, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textPrimary / $name',
        );
        expect(
          contrast(p.textSecondary, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textSecondary / $name',
        );
        expect(
          contrast(p.textMuted, bg),
          greaterThanOrEqualTo(4.5),
          reason: 'textMuted / $name',
        );
      });
    });

    test('主色当文字用：两套主题都达标（这就是 usstRedText 存在的理由）', () {
      expect(
        contrast(AppPalette.light.usstRedText, AppPalette.light.card),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(AppPalette.dark.usstRedText, AppPalette.dark.card),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(AppPalette.dark.usstRedText, AppPalette.dark.bg),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('实心底上的白字达标（红底按钮）', () {
      expect(
        contrast(const Color(0xFFFFFFFF), AppPalette.light.usstRed),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(const Color(0xFFFFFFFF), AppPalette.dark.usstRed),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('状态四族在小字上达标', () {
      expect(
        contrast(AppColors.danger, AppColors.dangerBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(AppColors.successText, AppColors.successBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(AppColors.warningText, AppColors.warningBg),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        contrast(AppColors.info, AppColors.infoBg),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('深色：状态浅底比卡片亮一档且不糊，上面文字全部 ≥ 4.5:1', () {
      const p = AppPalette.dark;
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
          reason: '${entry.key} 不能比 card 更暗，否则会糊进卡片里',
        );
      }
      final pairs = <String, (Color, Color)>{
        'success / successFaint': (p.success, p.successFaint),
        'successText / successFaint': (p.successText, p.successFaint),
        'successText / successBg': (p.successText, p.successBg),
        'warning / warningFaint': (p.warning, p.warningFaint),
        'warningText / warningFaint': (p.warningText, p.warningFaint),
        'warningText / warningBg': (p.warningText, p.warningBg),
        'danger / dangerBg': (p.danger, p.dangerBg),
        'info / infoBg': (p.info, p.infoBg),
        'usstRedText / redTintBg': (p.usstRedText, p.redTintBg),
      };
      pairs.forEach((name, pair) {
        expect(
          contrast(pair.$1, pair.$2),
          greaterThanOrEqualTo(4.5),
          reason: name,
        );
      });
    });

    test('深色：通知分类色在暗卡片上全部 ≥ 4.5:1', () {
      const p = AppPalette.dark;
      expect(p.noticeKind.keys, AppPalette.light.noticeKind.keys);
      p.noticeKind.forEach((kind, color) {
        expect(
          contrast(color, p.card),
          greaterThanOrEqualTo(4.5),
          reason: 'noticeKind[$kind]',
        );
      });
    });

    test('浅色与深色：通知分类色在 12% 叠加标签底上全部 ≥ 4.5:1', () {
      for (final (name, p) in <(String, AppPalette)>[
        ('light', AppPalette.light),
        ('dark', AppPalette.dark),
      ]) {
        p.noticeKind.forEach((kind, color) {
          final tagBg = Color.alphaBlend(color.withValues(alpha: 0.12), p.card);
          expect(
            contrast(color, p.card),
            greaterThanOrEqualTo(4.5),
            reason: '$name noticeKind[$kind] / card',
          );
          expect(
            contrast(color, tagBg),
            greaterThanOrEqualTo(4.5),
            reason: '$name noticeKind[$kind] / 12% tag',
          );
        });
      }
    });

    test('深色：usstRedText 在 redTint 叠加卡片底上 ≥ 4.5:1', () {
      const p = AppPalette.dark;
      final tintOverCard = Color.alphaBlend(p.redTint, p.card);
      expect(contrast(p.usstRedText, tintOverCard), greaterThanOrEqualTo(4.5));
    });
  });

  test('外观模式默认跟随系统', () {
    AppAppearance.instance.debugReset();
    expect(AppAppearance.instance.mode.value, AppearanceMode.system);
    expect(AppearanceMode.fromName(null), AppearanceMode.system);
    expect(AppearanceMode.fromName('unknown'), AppearanceMode.system);
    expect(AppearanceMode.fromName('dark'), AppearanceMode.dark);
    expect(AppearanceMode.fromName('light'), AppearanceMode.light);
    expect(AppAppearance.instance.lightAccent.value, isNull);
    expect(AppAppearance.instance.darkAccent.value, isNull);
  });

  group('自定义主题色对比度兜底', () {
    test('传 null 返回默认色板', () {
      expect(AppPalette.lightWithAccent(null), AppPalette.light);
      expect(AppPalette.darkWithAccent(null), AppPalette.dark);
    });

    test('浅色与深色在极端种子色下仍满足 AA (≥ 4.5:1)', () {
      const seeds = <Color>[
        Color(0xFFFFFF00), // 极亮黄
        Color(0xFF00FFFF), // 极亮青
        Color(0xFF0A1033), // 极暗蓝
        Color(0xFF2563EB), // 普通蓝
      ];
      for (final seed in seeds) {
        final light = AppPalette.lightWithAccent(seed);
        expect(
          contrast(Colors.white, light.usstRed),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(light.usstRedText, light.card),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(light.usstRedText, light.redTintBg),
          greaterThanOrEqualTo(4.5),
        );

        final dark = AppPalette.darkWithAccent(seed);
        expect(contrast(Colors.white, dark.usstRed), greaterThanOrEqualTo(4.5));
        expect(
          contrast(dark.usstRedText, dark.card),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          contrast(dark.usstRedText, dark.redTintBg),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  // -------------------------------------------------------------------------
  // 课程配色是「数据」，不能套 palette（套了所有课就同色了），
  // 深色变体是从浅色的 accent 色相派生的。
  // -------------------------------------------------------------------------
  group('课程配色的深色变体', () {
    test('与浅色一一对应，且保留了各自的色相', () {
      expect(coursePalettesDark.length, coursePalettes.length);
      final hues = <double>{};
      for (var i = 0; i < coursePalettes.length; i++) {
        final light = HSLColor.fromColor(coursePalettes[i].accent);
        final dark = HSLColor.fromColor(coursePalettesDark[i].accent);
        expect(dark.hue, closeTo(light.hue, 1), reason: '第 $i 套色相被改了');
        hues.add(dark.hue.roundToDouble());
      }
      // 16 套不该坍缩成少数几个色相
      expect(hues.length, greaterThan(10));
    });

    test('深色的课程块底暗、字亮，白字压上去可读', () {
      for (final theme in coursePalettesDark) {
        expect(theme.bg.computeLuminance(), lessThan(0.1), reason: '课块底色不够暗');
        expect(
          theme.text.computeLuminance(),
          greaterThan(0.4),
          reason: '课块文字不够亮',
        );
      }
    });

    test('按 brightness 取不同的色板', () {
      expect(coursePalettesFor(Brightness.light), same(coursePalettes));
      expect(coursePalettesFor(Brightness.dark), same(coursePalettesDark));
    });
  });

  group('方案 A 默认皮肤（standardLight / standardDark）', () {
    test('全部 19 个角色色齐全且满足 WCAG AA (≥ 4.5:1)，深色角色底高于卡片', () {
      final darkCardLum = AppPalette.dark.card.computeLuminance();
      for (final (name, palette, skin) in <(String, AppPalette, AppSkin)>[
        ('standardLight', AppPalette.light, AppSkin.standardLight),
        ('standardDark', AppPalette.dark, AppSkin.standardDark),
      ]) {
        expect(skin.usesMultiAccent, isTrue, reason: '$name 应启用多强调色');
        expect(skin.cardBordered, isTrue, reason: '$name 应启用卡片细描边');
        expect(skin.navPillIndicator, isTrue, reason: '$name 应启用导航胶囊指示器');
        for (final role in AppAccentRole.values) {
          final colors = skin.roleOf(role);
          expect(colors, isNotNull, reason: '$name 缺少角色 $role');
          expect(
            contrast(colors!.fg, colors.bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name $role fg/bg',
          );
          expect(
            contrast(colors.fg, palette.card),
            greaterThanOrEqualTo(4.5),
            reason: '$name $role fg/card',
          );
          if (identical(skin, AppSkin.standardDark)) {
            expect(
              colors.bg.computeLuminance(),
              greaterThan(darkCardLum),
              reason: '$name $role bg 亮度应高于深色卡片',
            );
          }
        }
      }
    });

    test('自定义主题色联动 navToday / rollcall / scheduleToday 并保持 AA 对比度', () {
      const seeds = <Color>[
        Color(0xFFFFFF00), // 极亮黄
        Color(0xFF00FFFF), // 极亮青
        Color(0xFF0A1033), // 极暗蓝
        Color(0xFF2563EB), // 普通蓝
      ];
      const anchorRoles = <AppAccentRole>[
        AppAccentRole.navToday,
        AppAccentRole.rollcall,
        AppAccentRole.scheduleToday,
      ];
      for (final brightness in Brightness.values) {
        for (final seed in seeds) {
          final (palette, skin) = AppSkinRegistry.resolve(
            skinId: kDefaultSkinId,
            brightness: brightness,
            customAccent: seed,
          );
          for (final role in anchorRoles) {
            final colors = skin.roleOf(role)!;
            expect(colors.fg, palette.usstRedText);
            expect(colors.bg, palette.redTintBg);
            expect(
              contrast(colors.fg, colors.bg),
              greaterThanOrEqualTo(4.5),
              reason: '$brightness $seed $role fg/bg',
            );
          }
        }
      }
    });

    testWidgets(
      'AppCard / AppListGroup 传 bordered: true 时在方案 A 下仍保持 palette.border',
      (tester) async {
        for (final (name, theme, expected) in <(String, ThemeData, Color)>[
          ('light', AppTheme.light(), AppPalette.light.border),
          ('dark', AppTheme.dark(), AppPalette.dark.border),
        ]) {
          await tester.pumpWidget(
            _host(
              const Column(
                children: <Widget>[
                  AppCard(bordered: true, child: Text('card')),
                  AppListGroup(bordered: true, children: <Widget>[Text('row')]),
                ],
              ),
              theme: theme,
            ),
          );
          await tester.pumpAndSettle();
          final cardMaterial = tester.widget<Material>(
            find
                .descendant(
                  of: find.byType(AppCard),
                  matching: find.byType(Material),
                )
                .first,
          );
          final cardShape = cardMaterial.shape as RoundedRectangleBorder;
          expect(
            cardShape.side.color,
            expected,
            reason: '$name AppCard 描边不应降级',
          );

          final groupMaterial = tester.widget<Material>(
            find
                .descendant(
                  of: find.byType(AppListGroup),
                  matching: find.byType(Material),
                )
                .first,
          );
          final groupShape = groupMaterial.shape as RoundedRectangleBorder;
          expect(
            groupShape.side.color,
            expected,
            reason: '$name AppListGroup 描边不应降级',
          );
        }
      },
    );

    testWidgets('未挂载 AppTheme 时，深色 context.skin 兜底为 standardDark', (
      tester,
    ) async {
      late AppSkin resolved;
      await tester.pumpWidget(
        _host(
          Builder(
            builder: (context) {
              resolved = context.skin;
              return const SizedBox();
            },
          ),
          theme: ThemeData.dark(),
        ),
      );
      expect(resolved, same(AppSkin.standardDark));
    });
  });
}
