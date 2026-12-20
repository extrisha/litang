import 'package:flutter/material.dart';

import 'app_palette.dart';
import 'data/app_appearance.dart';
import 'data/ext/ext_models.dart';
import 'data/ext/ext_theme_spec.dart';
import 'pages/today/models/course_theme.dart';

export 'data/app_appearance.dart' show kDefaultSkinId;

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
/// 启用多强调色皮肤（含理堂默认方案 A 及主题插件）时，各功能域按角色取用强调色。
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

  /// 浅色默认皮肤（方向 1 · 冰瓷微蓝：冷蓝底 + 冰瓷卡 + 细框控件 + 多色域导航胶囊）。
  static const AppSkin standardLight = AppSkin(
    id: kDefaultSkinId,
    name: '理堂默认',
    usesMultiAccent: true,
    cardBordered: true,
    navPillIndicator: true,
    searchFilled: true,
    roleAccents: <AppAccentRole, AppRoleColors>{
      AppAccentRole.navNotice: AppRoleColors(
        fg: Color(0xFF1D56C6),
        bg: Color(0xFFE8F0FE),
        border: Color(0xFFC0D6FB),
      ),
      AppAccentRole.navLife: AppRoleColors(
        fg: Color(0xFF0A6C63),
        bg: Color(0xFFE3F6F3),
        border: Color(0xFFB3E5DE),
      ),
      AppAccentRole.navToday: AppRoleColors(
        fg: Color(0xFFB01828),
        bg: Color(0xFFFCE9ED),
        border: Color(0xFFF8C2CB),
      ),
      AppAccentRole.navMap: AppRoleColors(
        fg: Color(0xFF126E3E),
        bg: Color(0xFFE5F7EE),
        border: Color(0xFFB3E6CC),
      ),
      AppAccentRole.navProfile: AppRoleColors(
        fg: Color(0xFF9E4800),
        bg: Color(0xFFFEF1E2),
        border: Color(0xFFFAD1A8),
      ),
      AppAccentRole.space: AppRoleColors(
        fg: Color(0xFF006A80),
        bg: Color(0xFFE4F5F9),
        border: Color(0xFFB5E1EC),
      ),
      AppAccentRole.classroom: AppRoleColors(
        fg: Color(0xFF1D56C6),
        bg: Color(0xFFE8F0FE),
        border: Color(0xFFC0D6FB),
      ),
      AppAccentRole.rollcall: AppRoleColors(
        fg: Color(0xFFB01828),
        bg: Color(0xFFFCE9ED),
        border: Color(0xFFF8C2CB),
      ),
      AppAccentRole.exam: AppRoleColors(
        fg: Color(0xFF9E4800),
        bg: Color(0xFFFEF1E2),
        border: Color(0xFFFAD1A8),
      ),
      AppAccentRole.todo: AppRoleColors(
        fg: Color(0xFF6D28D9),
        bg: Color(0xFFF2ECFE),
        border: Color(0xFFD9C4FA),
      ),
      AppAccentRole.course: AppRoleColors(
        fg: Color(0xFF1D56C6),
        bg: Color(0xFFE8F0FE),
        border: Color(0xFFC0D6FB),
      ),
      AppAccentRole.dorm: AppRoleColors(
        fg: Color(0xFF0A6C63),
        bg: Color(0xFFE3F6F3),
        border: Color(0xFFB3E5DE),
      ),
      AppAccentRole.grades: AppRoleColors(
        fg: Color(0xFF6D28D9),
        bg: Color(0xFFF2ECFE),
        border: Color(0xFFD9C4FA),
      ),
      AppAccentRole.academic: AppRoleColors(
        fg: Color(0xFF1D56C6),
        bg: Color(0xFFE8F0FE),
        border: Color(0xFFC0D6FB),
      ),
      AppAccentRole.rank: AppRoleColors(
        fg: Color(0xFF9A4D00),
        bg: Color(0xFFFEF5DF),
        border: Color(0xFFF6DB99),
      ),
      AppAccentRole.sport: AppRoleColors(
        fg: Color(0xFF126E3E),
        bg: Color(0xFFE5F7EE),
        border: Color(0xFFB3E6CC),
      ),
      AppAccentRole.xuegong: AppRoleColors(
        fg: Color(0xFF0A6C63),
        bg: Color(0xFFE3F6F3),
        border: Color(0xFFB3E5DE),
      ),
      AppAccentRole.jwgl: AppRoleColors(
        fg: Color(0xFF9E4800),
        bg: Color(0xFFFEF1E2),
        border: Color(0xFFFAD1A8),
      ),
      AppAccentRole.scheduleToday: AppRoleColors(
        fg: Color(0xFFB01828),
        bg: Color(0xFFFCE9ED),
        border: Color(0xFFF8C2CB),
      ),
    },
    coursePalettes: null,
    previewSwatches: <Color>[
      Color(0xFFC41E2E),
      Color(0xFF1D56C6),
      Color(0xFF0A6C63),
      Color(0xFF6D28D9),
      Color(0xFF126E3E),
      Color(0xFF9E4800),
    ],
  );

  /// 深色默认皮肤（方案 A：深石板蓝黑 + 高对比多色域 + 细描边）。
  static const AppSkin standardDark = AppSkin(
    id: kDefaultSkinId,
    name: '理堂默认',
    usesMultiAccent: true,
    cardBordered: true,
    navPillIndicator: true,
    searchFilled: false,
    roleAccents: <AppAccentRole, AppRoleColors>{
      AppAccentRole.navNotice: AppRoleColors(
        fg: Color(0xFF6FA6FF),
        bg: Color(0xFF1E2C47),
        border: Color(0xFF334E7D),
      ),
      AppAccentRole.navLife: AppRoleColors(
        fg: Color(0xFF47DFCE),
        bg: Color(0xFF173335),
        border: Color(0xFF285C5E),
      ),
      AppAccentRole.navToday: AppRoleColors(
        fg: Color(0xFFFF7885),
        bg: Color(0xFF361E2A),
        border: Color(0xFF633447),
      ),
      AppAccentRole.navMap: AppRoleColors(
        fg: Color(0xFF5FE0A4),
        bg: Color(0xFF1A362C),
        border: Color(0xFF2C5E4D),
      ),
      AppAccentRole.navProfile: AppRoleColors(
        fg: Color(0xFFFFB257),
        bg: Color(0xFF38281C),
        border: Color(0xFF66472E),
      ),
      AppAccentRole.space: AppRoleColors(
        fg: Color(0xFF4DD8EE),
        bg: Color(0xFF18303D),
        border: Color(0xFF29556B),
      ),
      AppAccentRole.classroom: AppRoleColors(
        fg: Color(0xFF6FA6FF),
        bg: Color(0xFF1E2C47),
        border: Color(0xFF334E7D),
      ),
      AppAccentRole.rollcall: AppRoleColors(
        fg: Color(0xFFFF7885),
        bg: Color(0xFF361E2A),
        border: Color(0xFF633447),
      ),
      AppAccentRole.exam: AppRoleColors(
        fg: Color(0xFFFFB257),
        bg: Color(0xFF38281C),
        border: Color(0xFF66472E),
      ),
      AppAccentRole.todo: AppRoleColors(
        fg: Color(0xFFC096FF),
        bg: Color(0xFF292244),
        border: Color(0xFF4B3C7A),
      ),
      AppAccentRole.course: AppRoleColors(
        fg: Color(0xFF6FA6FF),
        bg: Color(0xFF1E2C47),
        border: Color(0xFF334E7D),
      ),
      AppAccentRole.dorm: AppRoleColors(
        fg: Color(0xFF47DFCE),
        bg: Color(0xFF173335),
        border: Color(0xFF285C5E),
      ),
      AppAccentRole.grades: AppRoleColors(
        fg: Color(0xFFC096FF),
        bg: Color(0xFF292244),
        border: Color(0xFF4B3C7A),
      ),
      AppAccentRole.academic: AppRoleColors(
        fg: Color(0xFF6FA6FF),
        bg: Color(0xFF1E2C47),
        border: Color(0xFF334E7D),
      ),
      AppAccentRole.rank: AppRoleColors(
        fg: Color(0xFFF7C66E),
        bg: Color(0xFF362B1A),
        border: Color(0xFF614C2B),
      ),
      AppAccentRole.sport: AppRoleColors(
        fg: Color(0xFF5FE0A4),
        bg: Color(0xFF1A362C),
        border: Color(0xFF2C5E4D),
      ),
      AppAccentRole.xuegong: AppRoleColors(
        fg: Color(0xFF47DFCE),
        bg: Color(0xFF173335),
        border: Color(0xFF285C5E),
      ),
      AppAccentRole.jwgl: AppRoleColors(
        fg: Color(0xFFFFB257),
        bg: Color(0xFF38281C),
        border: Color(0xFF66472E),
      ),
      AppAccentRole.scheduleToday: AppRoleColors(
        fg: Color(0xFFFF7885),
        bg: Color(0xFF361E2A),
        border: Color(0xFF633447),
      ),
    },
    coursePalettes: null,
    previewSwatches: <Color>[
      Color(0xFFFF7885),
      Color(0xFF6FA6FF),
      Color(0xFF47DFCE),
      Color(0xFFC096FF),
      Color(0xFF5FE0A4),
      Color(0xFFFFB257),
    ],
  );

  /// 浅色默认皮肤别名（供未挂载 ThemeExtension 时的安全兜底）。
  static const AppSkin standard = standardLight;

  static AppSkin standardFor(Brightness brightness) =>
      brightness == Brightness.dark ? standardDark : standardLight;

  /// 仅当当前皮肤启用多强调色时返回对应角色色对；未启用时返回 `null`。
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
  AppSkin get skin =>
      Theme.of(this).extension<AppSkin>() ??
      AppSkin.standardFor(Theme.of(this).brightness);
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
    var skin = AppSkin.standardFor(brightness);
    if (customAccent != null) {
      final brandRole = AppRoleColors(
        fg: palette.usstRedText,
        bg: palette.redTintBg,
        border: palette.usstRed.withValues(alpha: isDark ? 0.45 : 0.28),
      );
      skin = skin.copyWith(
        roleAccents: Map<AppAccentRole, AppRoleColors>.unmodifiable(
          <AppAccentRole, AppRoleColors>{
            ...skin.roleAccents,
            AppAccentRole.navToday: brandRole,
            AppAccentRole.rollcall: brandRole,
            AppAccentRole.scheduleToday: brandRole,
          },
        ),
      );
    }
    return (palette, skin);
  }
}
