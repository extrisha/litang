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
/// 默认皮肤使用统一的品牌色。启用多强调色主题插件时，各功能域按角色取用强调色。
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
    return (palette, AppSkin.standard);
  }
}
