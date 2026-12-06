import 'package:flutter/material.dart';

import 'app_palette.dart';
import 'data/app_appearance.dart';
import 'data/ext/ext_models.dart';
import 'data/ext/ext_theme_spec.dart';
import 'pages/today/models/course_theme.dart';

export 'data/app_appearance.dart' show kDefaultSkinId;

/// 内置 Catppuccin（Latte 浅色 / Mocha 深色）多强调色皮肤标识。
const String kCatppuccinSkinId = 'builtin.catppuccin';

/// 由 `.ltplug` 主题插件 ID 生成的皮肤标识。
String extSkinId(String pluginId) => 'ext:$pluginId';

/// 若 [skinId] 为 `.ltplug` 主题插件标识，返回其插件 ID；否则返回 `null`。
String? parseExtSkinPluginId(String skinId) {
  if (!skinId.startsWith('ext:')) return null;
  final id = skinId.substring(4).trim();
  return id.isEmpty ? null : id;
}

/// 多强调色皮肤中的功能域语义角色。
///
/// 默认皮肤下不启用分色（全站收敛到品牌色）；启用 Catppuccin 或其他
/// 多色皮肤时，各功能域按角色取用各自的低饱和强调色，避免单色失焦。
enum AppAccentRole {
  navNotice,
  navLife,
  navToday,
  navMap,
  navProfile,
  space,
  classroom,
  rollcall,
  exam,
  todo,
  course,
  dorm,
  grades,
  academic,
  rank,
  sport,
  xuegong,
  jwgl,
  scheduleToday,
}

/// 单个功能域的成对配色：前景色（文字/图标）、柔和底色、微弱描边色。
@immutable
class AppRoleColors {
  const AppRoleColors({
    required this.fg,
    required this.bg,
    required this.border,
  });

  final Color fg;
  final Color bg;
  final Color border;
}

/// 皮肤视觉策略扩展（挂在 `ThemeData.extensions` 上，通过 `context.skin` 读取）。
@immutable
class AppSkin extends ThemeExtension<AppSkin> {
  const AppSkin({
    required this.id,
    required this.name,
    required this.usesMultiAccent,
    required this.cardBordered,
    required this.navPillIndicator,
    required this.searchFilled,
    required this.roleAccents,
    this.coursePalettes,
    this.previewSwatches = const <Color>[],
  });

  final String id;
  final String name;
  final bool usesMultiAccent;
  final bool cardBordered;
  final bool navPillIndicator;
  final bool searchFilled;
  final Map<AppAccentRole, AppRoleColors> roleAccents;
  final List<CourseTheme>? coursePalettes;
  final List<Color> previewSwatches;

  static const AppSkin standard = AppSkin(
    id: kDefaultSkinId,
    name: '理堂默认',
    usesMultiAccent: false,
    cardBordered: false,
    navPillIndicator: false,
    searchFilled: false,
    roleAccents: <AppAccentRole, AppRoleColors>{},
    coursePalettes: null,
    previewSwatches: <Color>[],
  );

  /// 仅当当前皮肤启用多强调色时返回对应角色色对；默认皮肤返回 `null`。
  AppRoleColors? roleOf(AppAccentRole? role) =>
      usesMultiAccent && role != null ? roleAccents[role] : null;

  @override
  AppSkin copyWith({
    String? id,
    String? name,
    bool? usesMultiAccent,
    bool? cardBordered,
    bool? navPillIndicator,
    bool? searchFilled,
    Map<AppAccentRole, AppRoleColors>? roleAccents,
    List<CourseTheme>? coursePalettes,
    List<Color>? previewSwatches,
  }) {
    return AppSkin(
      id: id ?? this.id,
      name: name ?? this.name,
      usesMultiAccent: usesMultiAccent ?? this.usesMultiAccent,
      cardBordered: cardBordered ?? this.cardBordered,
      navPillIndicator: navPillIndicator ?? this.navPillIndicator,
      searchFilled: searchFilled ?? this.searchFilled,
      roleAccents: roleAccents ?? this.roleAccents,
      coursePalettes: coursePalettes ?? this.coursePalettes,
      previewSwatches: previewSwatches ?? this.previewSwatches,
    );
  }

  /// 主题切换不做逐色插值，与 [AppPalette.lerp] 保持一致。
  @override
  AppSkin lerp(ThemeExtension<AppSkin>? other, double t) {
    if (other is! AppSkin) return this;
    return t < 0.5 ? this : other;
  }
}

extension AppSkinContext on BuildContext {
  AppSkin get skin => Theme.of(this).extension<AppSkin>() ?? AppSkin.standard;
}

/// 内置 Catppuccin 双风味皮肤（浅色 Latte / 深色 Mocha）。
class CatppuccinSkin {
  CatppuccinSkin._();

  static const String displayName = 'Catppuccin';

  // ---------------------------------------------------------------------------
  // Catppuccin Latte (Light)
  // ---------------------------------------------------------------------------

  static const AppRoleColors _latteSapphire = AppRoleColors(
    fg: Color(0xFF116A7A),
    bg: Color(0xFFE6F4F7),
    border: Color(0xFFBCE0E8),
  );
  static const AppRoleColors _latteTeal = AppRoleColors(
    fg: Color(0xFF11747A),
    bg: Color(0xFFE5F5F5),
    border: Color(0xFFB8E1E3),
  );
  static const AppRoleColors _latteMauve = AppRoleColors(
    fg: Color(0xFF7B2FE0),
    bg: Color(0xFFF3ECFD),
    border: Color(0xFFD9C4F9),
  );
  static const AppRoleColors _latteGreen = AppRoleColors(
    fg: Color(0xFF257018),
    bg: Color(0xFFEAF6E7),
    border: Color(0xFFC2E5BC),
  );
  static const AppRoleColors _lattePeach = AppRoleColors(
    fg: Color(0xFFAE3E00),
    bg: Color(0xFFFFF0E5),
    border: Color(0xFFF9D1B3),
  );
  static const AppRoleColors _latteBlue = AppRoleColors(
    fg: Color(0xFF1A5BD9),
    bg: Color(0xFFEBF2FE),
    border: Color(0xFFC3D8FC),
  );
  static const AppRoleColors _latteRed = AppRoleColors(
    fg: Color(0xFFC81036),
    bg: Color(0xFFFDECEF),
    border: Color(0xFFF7C1CC),
  );
  static const AppRoleColors _latteYellow = AppRoleColors(
    fg: Color(0xFF8A5306),
    bg: Color(0xFFFDF5E4),
    border: Color(0xFFF2DAAC),
  );

  static const AppPalette lightPalette = AppPalette(
    usstRed: Color(0xFF8839EF),
    usstRedText: Color(0xFF7B2FE0),
    bg: Color(0xFFEFF1F5),
    card: Color(0xFFFAFBFE),
    textPrimary: Color(0xFF4C4F69),
    textSecondary: Color(0xFF5C5F77),
    textMuted: Color(0xFF62657D),
    border: Color(0xFFCCD0DA),
    borderStrong: Color(0xFFBCC0CC),
    divider: Color(0xFFDCE0E8),
    surfaceMuted: Color(0xFFE6E9EF),
    surfaceSubtle: Color(0xFFF3F5F9),
    surfaceFaint: Color(0xFFF6F7FB),
    redTint: Color(0x1F8839EF),
    redTintBg: Color(0xFFF3ECFD),
    redWash: Color(0xFFF5EFFD),
    fill: Color(0xFF7C7F93),
    label: Color(0xFF5C5F77),
    iconMuted: Color(0xFF6C6F85),
    scrim: Color(0x3311111B),
    pressOverlay: Color(0x144C4F69),
    shadow: Color(0x144C4F69),
    segmentSelected: Color(0xFFFAFBFE),
    hud: Color(0xF0303446),
    success: Color(0xFF40A02B),
    successText: Color(0xFF257018),
    successBg: Color(0xFFE2F4DF),
    successFaint: Color(0xFFEAF6E7),
    successBorder: Color(0xFFB3DFAA),
    successBorderSoft: Color(0xFFC2E5BC),
    warning: Color(0xFFDF8E1D),
    warningText: Color(0xFF8A5306),
    warningBg: Color(0xFFFBF0DA),
    warningFaint: Color(0xFFFDF5E4),
    warningBorder: Color(0xFFF2DAAC),
    danger: Color(0xFFC81036),
    dangerBg: Color(0xFFFDECEF),
    dangerBorder: Color(0xFFF7C1CC),
    info: Color(0xFF1A5BD9),
    infoBg: Color(0xFFEBF2FE),
    star: Color(0xFFDF8E1D),
    mapAccent: Color(0xFF1A5BD9),
    noticeKind: <String, Color>{
      '竞赛': Color(0xFFC81036),
      '教学': Color(0xFF1A5BD9),
      '通知': Color(0xFFAE3E00),
      '讲座': Color(0xFF7B2FE0),
      '学工': Color(0xFF11747A),
      '就业': Color(0xFF257018),
      '科研': Color(0xFF4B5AD6),
      '招生': Color(0xFF116A7A),
      '新闻': Color(0xFF5C5F77),
      '党群': Color(0xFF824E05),
    },
  );

  static const List<CourseTheme> lightCoursePalettes = <CourseTheme>[
    CourseTheme(
      bg: Color(0xFFF3ECFD), // Mauve
      border: Color(0xFFD9C4F9),
      text: Color(0xFF531CA6),
      subText: Color(0xFF7B2FE0),
      accent: Color(0xFF8839EF),
    ),
    CourseTheme(
      bg: Color(0xFFEBF2FE), // Blue
      border: Color(0xFFC3D8FC),
      text: Color(0xFF123F9C),
      subText: Color(0xFF1A5BD9),
      accent: Color(0xFF1E66F5),
    ),
    CourseTheme(
      bg: Color(0xFFEAF6E7), // Green
      border: Color(0xFFC2E5BC),
      text: Color(0xFF1B5212),
      subText: Color(0xFF257018),
      accent: Color(0xFF40A02B),
    ),
    CourseTheme(
      bg: Color(0xFFFFF0E5), // Peach
      border: Color(0xFFF9D1B3),
      text: Color(0xFF842F00),
      subText: Color(0xFFB84300),
      accent: Color(0xFFFE640B),
    ),
    CourseTheme(
      bg: Color(0xFFE6F4F7), // Sapphire
      border: Color(0xFFBCE0E8),
      text: Color(0xFF0D4E59),
      subText: Color(0xFF116A7A),
      accent: Color(0xFF209FB5),
    ),
    CourseTheme(
      bg: Color(0xFFFCEEF8), // Pink
      border: Color(0xFFF3C4E8),
      text: Color(0xFF8B1A6F),
      subText: Color(0xFFB52B92),
      accent: Color(0xFFEA76CB),
    ),
    CourseTheme(
      bg: Color(0xFFE5F5F5), // Teal
      border: Color(0xFFB8E1E3),
      text: Color(0xFF0D5559),
      subText: Color(0xFF11747A),
      accent: Color(0xFF179299),
    ),
    CourseTheme(
      bg: Color(0xFFFDF5E4), // Yellow
      border: Color(0xFFF2DAAC),
      text: Color(0xFF663D04),
      subText: Color(0xFF8A5306),
      accent: Color(0xFFDF8E1D),
    ),
    CourseTheme(
      bg: Color(0xFFEEF1FD), // Lavender
      border: Color(0xFFC9D2FA),
      text: Color(0xFF2E3B9E),
      subText: Color(0xFF4B5AD6),
      accent: Color(0xFF7287FD),
    ),
    CourseTheme(
      bg: Color(0xFFFCEEEE), // Flamingo
      border: Color(0xFFF3C6C6),
      text: Color(0xFF8A2929),
      subText: Color(0xFFB53B3B),
      accent: Color(0xFFDD7878),
    ),
    CourseTheme(
      bg: Color(0xFFE6F5FA), // Sky
      border: Color(0xFFB9E0EE),
      text: Color(0xFF065671),
      subText: Color(0xFF04759A),
      accent: Color(0xFF04A5E5),
    ),
    CourseTheme(
      bg: Color(0xFFFCECED), // Maroon
      border: Color(0xFFF5C1C4),
      text: Color(0xFF8D1D24),
      subText: Color(0xFFB82B35),
      accent: Color(0xFFE64553),
    ),
    CourseTheme(
      bg: Color(0xFFFDECEF), // Red
      border: Color(0xFFF7C1CC),
      text: Color(0xFF8F0B27),
      subText: Color(0xFFC81036),
      accent: Color(0xFFD20F39),
    ),
    CourseTheme(
      bg: Color(0xFFFBF0EE), // Rosewater
      border: Color(0xFFF0CBC5),
      text: Color(0xFF7E3A30),
      subText: Color(0xFFA85145),
      accent: Color(0xFFDC8A78),
    ),
  ];

  static const AppSkin lightSkin = AppSkin(
    id: kCatppuccinSkinId,
    name: displayName,
    usesMultiAccent: true,
    cardBordered: true,
    navPillIndicator: true,
    searchFilled: true,
    roleAccents: <AppAccentRole, AppRoleColors>{
      AppAccentRole.navNotice: _latteSapphire,
      AppAccentRole.navLife: _latteTeal,
      AppAccentRole.navToday: _latteMauve,
      AppAccentRole.navMap: _latteGreen,
      AppAccentRole.navProfile: _lattePeach,
      AppAccentRole.space: _latteSapphire,
      AppAccentRole.classroom: _latteBlue,
      AppAccentRole.rollcall: _latteRed,
      AppAccentRole.exam: _lattePeach,
      AppAccentRole.todo: _latteMauve,
      AppAccentRole.course: _latteBlue,
      AppAccentRole.dorm: _latteTeal,
      AppAccentRole.grades: _latteMauve,
      AppAccentRole.academic: _latteBlue,
      AppAccentRole.rank: _latteYellow,
      AppAccentRole.sport: _latteGreen,
      AppAccentRole.xuegong: _latteTeal,
      AppAccentRole.jwgl: _lattePeach,
      AppAccentRole.scheduleToday: _latteMauve,
    },
    coursePalettes: lightCoursePalettes,
    previewSwatches: <Color>[
      Color(0xFF8839EF),
      Color(0xFF1E66F5),
      Color(0xFF179299),
      Color(0xFF40A02B),
      Color(0xFFFE640B),
      Color(0xFFD20F39),
      Color(0xFFDF8E1D),
    ],
  );

  // ---------------------------------------------------------------------------
  // Catppuccin Mocha (Dark)
  // ---------------------------------------------------------------------------

  static const AppRoleColors _mochaSapphire = AppRoleColors(
    fg: Color(0xFF74C7EC),
    bg: Color(0xFF233344),
    border: Color(0xFF395670),
  );
  static const AppRoleColors _mochaTeal = AppRoleColors(
    fg: Color(0xFF94E2D5),
    bg: Color(0xFF233539),
    border: Color(0xFF3C5C62),
  );
  static const AppRoleColors _mochaMauve = AppRoleColors(
    fg: Color(0xFFCBA6F7),
    bg: Color(0xFF2C2640),
    border: Color(0xFF4E4074),
  );
  static const AppRoleColors _mochaGreen = AppRoleColors(
    fg: Color(0xFFA6E3A1),
    bg: Color(0xFF23342E),
    border: Color(0xFF3C5E50),
  );
  static const AppRoleColors _mochaPeach = AppRoleColors(
    fg: Color(0xFFFAB387),
    bg: Color(0xFF362928),
    border: Color(0xFF634743),
  );
  static const AppRoleColors _mochaBlue = AppRoleColors(
    fg: Color(0xFF89B4FA),
    bg: Color(0xFF232C42),
    border: Color(0xFF3B4D76),
  );
  static const AppRoleColors _mochaRed = AppRoleColors(
    fg: Color(0xFFF38BA8),
    bg: Color(0xFF362430),
    border: Color(0xFF633A50),
  );
  static const AppRoleColors _mochaYellow = AppRoleColors(
    fg: Color(0xFFF9E2AF),
    bg: Color(0xFF35312A),
    border: Color(0xFF615747),
  );

  static const AppPalette darkPalette = AppPalette(
    usstRed: Color(0xFF7E52C6),
    usstRedText: Color(0xFFCBA6F7),
    bg: Color(0xFF181825),
    card: Color(0xFF1E1E2E),
    textPrimary: Color(0xFFCDD6F4),
    textSecondary: Color(0xFFBAC2DE),
    textMuted: Color(0xFFA6ADC8),
    border: Color(0xFF313244),
    borderStrong: Color(0xFF45475A),
    divider: Color(0xFF2A2B3D),
    surfaceMuted: Color(0xFF313244),
    surfaceSubtle: Color(0xFF262637),
    surfaceFaint: Color(0xFF232334),
    redTint: Color(0x26CBA6F7),
    redTintBg: Color(0xFF2C2640),
    redWash: Color(0xFF272239),
    fill: Color(0xFF6C7086),
    label: Color(0xFFBAC2DE),
    iconMuted: Color(0xFF9399B2),
    scrim: Color(0x66000000),
    pressOverlay: Color(0x1FCDD6F4),
    shadow: Color(0x66000000),
    segmentSelected: Color(0xFF313244),
    hud: Color(0xF011111B),
    success: Color(0xFF4A9E69),
    successText: Color(0xFFA6E3A1),
    successBg: Color(0xFF263B32),
    successFaint: Color(0xFF23342E),
    successBorder: Color(0xFF3C5E50),
    successBorderSoft: Color(0xFF476F5E),
    warning: Color(0xFFE5B567),
    warningText: Color(0xFFF9E2AF),
    warningBg: Color(0xFF3B3429),
    warningFaint: Color(0xFF35312A),
    warningBorder: Color(0xFF615747),
    danger: Color(0xFFF38BA8),
    dangerBg: Color(0xFF362430),
    dangerBorder: Color(0xFF633A50),
    info: Color(0xFF89B4FA),
    infoBg: Color(0xFF232C42),
    star: Color(0xFFF9E2AF),
    mapAccent: Color(0xFF89B4FA),
    noticeKind: <String, Color>{
      '竞赛': Color(0xFFF38BA8),
      '教学': Color(0xFF89B4FA),
      '通知': Color(0xFFFAB387),
      '讲座': Color(0xFFCBA6F7),
      '学工': Color(0xFF94E2D5),
      '就业': Color(0xFFA6E3A1),
      '科研': Color(0xFFB4BEFE),
      '招生': Color(0xFF89DCEB),
      '新闻': Color(0xFFBAC2DE),
      '党群': Color(0xFFF9E2AF),
    },
  );

  static const List<CourseTheme> darkCoursePalettes = <CourseTheme>[
    CourseTheme(
      bg: Color(0xFF2C2640), // Mauve
      border: Color(0xFF5D4B8A),
      text: Color(0xFFE3CEFA),
      subText: Color(0xFFCBA6F7),
      accent: Color(0xFFCBA6F7),
    ),
    CourseTheme(
      bg: Color(0xFF232C42), // Blue
      border: Color(0xFF455C91),
      text: Color(0xFFC2DAFD),
      subText: Color(0xFF89B4FA),
      accent: Color(0xFF89B4FA),
    ),
    CourseTheme(
      bg: Color(0xFF23342E), // Green
      border: Color(0xFF466E5B),
      text: Color(0xFFD0F2CD),
      subText: Color(0xFFA6E3A1),
      accent: Color(0xFFA6E3A1),
    ),
    CourseTheme(
      bg: Color(0xFF362928), // Peach
      border: Color(0xFF735049),
      text: Color(0xFFFDD6BE),
      subText: Color(0xFFFAB387),
      accent: Color(0xFFFAB387),
    ),
    CourseTheme(
      bg: Color(0xFF233344), // Sapphire
      border: Color(0xFF416483),
      text: Color(0xFFBBE3F7),
      subText: Color(0xFF74C7EC),
      accent: Color(0xFF74C7EC),
    ),
    CourseTheme(
      bg: Color(0xFF36263A), // Pink
      border: Color(0xFF73487C),
      text: Color(0xFFFADBF4),
      subText: Color(0xFFF5C2E7),
      accent: Color(0xFFF5C2E7),
    ),
    CourseTheme(
      bg: Color(0xFF233539), // Teal
      border: Color(0xFF446E75),
      text: Color(0xFFC7F2EA),
      subText: Color(0xFF94E2D5),
      accent: Color(0xFF94E2D5),
    ),
    CourseTheme(
      bg: Color(0xFF35312A), // Yellow
      border: Color(0xFF6F634D),
      text: Color(0xFFFDF0D4),
      subText: Color(0xFFF9E2AF),
      accent: Color(0xFFF9E2AF),
    ),
    CourseTheme(
      bg: Color(0xFF262A42), // Lavender
      border: Color(0xFF4E5792),
      text: Color(0xFFD7DCFE),
      subText: Color(0xFFB4BEFE),
      accent: Color(0xFFB4BEFE),
    ),
    CourseTheme(
      bg: Color(0xFF36272F), // Flamingo
      border: Color(0xFF70495B),
      text: Color(0xFFF9DDE4),
      subText: Color(0xFFF2CDCD),
      accent: Color(0xFFF2CDCD),
    ),
    CourseTheme(
      bg: Color(0xFF23343E), // Sky
      border: Color(0xFF446B80),
      text: Color(0xFFC3EFF6),
      subText: Color(0xFF89DCEB),
      accent: Color(0xFF89DCEB),
    ),
    CourseTheme(
      bg: Color(0xFF35262E), // Maroon
      border: Color(0xFF6E4757),
      text: Color(0xFFF6CCD6),
      subText: Color(0xFFEBA0AC),
      accent: Color(0xFFEBA0AC),
    ),
    CourseTheme(
      bg: Color(0xFF362430), // Red
      border: Color(0xFF72425C),
      text: Color(0xFFFAC2D3),
      subText: Color(0xFFF38BA8),
      accent: Color(0xFFF38BA8),
    ),
    CourseTheme(
      bg: Color(0xFF35292E), // Rosewater
      border: Color(0xFF6E4E59),
      text: Color(0xFFFAE6E5),
      subText: Color(0xFFF5E0DC),
      accent: Color(0xFFF5E0DC),
    ),
  ];

  static const AppSkin darkSkin = AppSkin(
    id: kCatppuccinSkinId,
    name: displayName,
    usesMultiAccent: true,
    cardBordered: true,
    navPillIndicator: true,
    searchFilled: true,
    roleAccents: <AppAccentRole, AppRoleColors>{
      AppAccentRole.navNotice: _mochaSapphire,
      AppAccentRole.navLife: _mochaTeal,
      AppAccentRole.navToday: _mochaMauve,
      AppAccentRole.navMap: _mochaGreen,
      AppAccentRole.navProfile: _mochaPeach,
      AppAccentRole.space: _mochaSapphire,
      AppAccentRole.classroom: _mochaBlue,
      AppAccentRole.rollcall: _mochaRed,
      AppAccentRole.exam: _mochaPeach,
      AppAccentRole.todo: _mochaMauve,
      AppAccentRole.course: _mochaBlue,
      AppAccentRole.dorm: _mochaTeal,
      AppAccentRole.grades: _mochaMauve,
      AppAccentRole.academic: _mochaBlue,
      AppAccentRole.rank: _mochaYellow,
      AppAccentRole.sport: _mochaGreen,
      AppAccentRole.xuegong: _mochaTeal,
      AppAccentRole.jwgl: _mochaPeach,
      AppAccentRole.scheduleToday: _mochaMauve,
    },
    coursePalettes: darkCoursePalettes,
    previewSwatches: <Color>[
      Color(0xFFCBA6F7),
      Color(0xFF89B4FA),
      Color(0xFF94E2D5),
      Color(0xFFA6E3A1),
      Color(0xFFFAB387),
      Color(0xFFF38BA8),
      Color(0xFFF9E2AF),
    ],
  );
}

/// 将纯数据层的 [ExtThemeSpec] 映射为 UI 层使用的 `(AppPalette, AppSkin)`。
extension ExtThemeSpecSkin on ExtThemeSpec {
  (AppPalette, AppSkin) toPaletteAndSkin({
    required Brightness brightness,
    required String skinId,
    required String fallbackName,
  }) {
    final isDark = brightness == Brightness.dark;
    final basePalette = isDark ? AppPalette.dark : AppPalette.light;
    final flavor = isDark ? dark : light;
    final palette = _applyFlavorToPalette(basePalette, flavor);
    final roleAccents = Map<AppAccentRole, AppRoleColors>.unmodifiable(
      <AppAccentRole, AppRoleColors>{
        for (final entry in flavor.roleAccents.entries)
          AppAccentRole.values.byName(entry.key): AppRoleColors(
            fg: entry.value.fg,
            bg: entry.value.bg,
            border: entry.value.border,
          ),
      },
    );
    final coursePalettes = flavor.coursePalettes.isEmpty
        ? null
        : List<CourseTheme>.unmodifiable(<CourseTheme>[
            for (final c in flavor.coursePalettes)
              CourseTheme(
                bg: c.bg,
                border: c.border,
                text: c.text,
                subText: c.subText,
                accent: c.accent,
              ),
          ]);
    final swatches = previewSwatches.isNotEmpty
        ? previewSwatches
        : List<Color>.unmodifiable(<Color>[
            palette.usstRed,
            for (final role in roleAccents.values.take(6)) role.fg,
          ]);
    final skin = AppSkin(
      id: skinId,
      name: displayName ?? fallbackName,
      usesMultiAccent: style.usesMultiAccent && roleAccents.isNotEmpty,
      cardBordered: style.cardBordered,
      navPillIndicator: style.navPillIndicator,
      searchFilled: style.searchFilled,
      roleAccents: roleAccents,
      coursePalettes: coursePalettes,
      previewSwatches: swatches,
    );
    return (palette, skin);
  }

  static AppPalette _applyFlavorToPalette(
    AppPalette base,
    ExtThemeFlavorSpec flavor,
  ) {
    final colors = flavor.paletteColors;
    final noticeKind = flavor.noticeKind;
    if (colors.isEmpty && noticeKind.isEmpty) return base;
    final mergedNotice = noticeKind.isEmpty
        ? base.noticeKind
        : Map<String, Color>.unmodifiable(<String, Color>{
            ...base.noticeKind,
            ...noticeKind,
          });
    return base.copyWith(
      usstRed: colors['usstRed'],
      usstRedText: colors['usstRedText'],
      bg: colors['bg'],
      card: colors['card'],
      textPrimary: colors['textPrimary'],
      textSecondary: colors['textSecondary'],
      textMuted: colors['textMuted'],
      border: colors['border'],
      borderStrong: colors['borderStrong'],
      divider: colors['divider'],
      surfaceMuted: colors['surfaceMuted'],
      surfaceSubtle: colors['surfaceSubtle'],
      surfaceFaint: colors['surfaceFaint'],
      redTint: colors['redTint'],
      redTintBg: colors['redTintBg'],
      redWash: colors['redWash'],
      fill: colors['fill'],
      label: colors['label'],
      iconMuted: colors['iconMuted'],
      scrim: colors['scrim'],
      pressOverlay: colors['pressOverlay'],
      shadow: colors['shadow'],
      segmentSelected: colors['segmentSelected'],
      hud: colors['hud'],
      success: colors['success'],
      successText: colors['successText'],
      successBg: colors['successBg'],
      successFaint: colors['successFaint'],
      successBorder: colors['successBorder'],
      successBorderSoft: colors['successBorderSoft'],
      warning: colors['warning'],
      warningText: colors['warningText'],
      warningBg: colors['warningBg'],
      warningFaint: colors['warningFaint'],
      warningBorder: colors['warningBorder'],
      danger: colors['danger'],
      dangerBg: colors['dangerBg'],
      dangerBorder: colors['dangerBorder'],
      info: colors['info'],
      infoBg: colors['infoBg'],
      star: colors['star'],
      mapAccent: colors['mapAccent'],
      noticeKind: mergedNotice,
    );
  }
}

/// 根据当前选择的皮肤 ID、自定义主色及已启用主题插件解析 `(AppPalette, AppSkin)`。
class AppSkinRegistry {
  AppSkinRegistry._();

  static const int _maxCacheEntries = 8;
  static final Map<(String, String, Brightness), (AppPalette, AppSkin)>
  _extCache = <(String, String, Brightness), (AppPalette, AppSkin)>{};

  @visibleForTesting
  static void clearCache() => _extCache.clear();

  static (AppPalette, AppSkin) resolve({
    required String skinId,
    required Brightness brightness,
    Color? customAccent,
    List<ExtRecord> extRecords = const <ExtRecord>[],
  }) {
    final isDark = brightness == Brightness.dark;
    if (skinId == kCatppuccinSkinId) {
      return isDark
          ? (CatppuccinSkin.darkPalette, CatppuccinSkin.darkSkin)
          : (CatppuccinSkin.lightPalette, CatppuccinSkin.lightSkin);
    }

    final pluginId = parseExtSkinPluginId(skinId);
    if (pluginId != null) {
      for (final record in extRecords) {
        if (record.enabled &&
            record.id == pluginId &&
            record.package.isTheme &&
            record.package.themeSpec != null) {
          final cacheKey = (
            record.id,
            record.package.sha256Fingerprint,
            brightness,
          );
          final cached = _extCache.remove(cacheKey);
          if (cached != null) {
            _extCache[cacheKey] = cached;
            return cached;
          }
          final resolved = record.package.themeSpec!.toPaletteAndSkin(
            brightness: brightness,
            skinId: skinId,
            fallbackName: record.package.name,
          );
          if (_extCache.length >= _maxCacheEntries) {
            _extCache.remove(_extCache.keys.first);
          }
          _extCache[cacheKey] = resolved;
          return resolved;
        }
      }
    }

    final palette = isDark
        ? AppPalette.darkWithAccent(customAccent)
        : AppPalette.lightWithAccent(customAccent);
    return (palette, AppSkin.standard);
  }
}
