import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show immutable;

import 'ext_models.dart';

/// 主题插件 `displayName` 最大字符数。
const int kExtThemeMaxDisplayNameChars = 32;

/// 主题插件单风味 `noticeKind` 最大条目数。
const int kExtThemeMaxNoticeKinds = 32;

/// 主题插件单风味 `coursePalettes` 最大色板数。
const int kExtThemeMaxCoursePalettes = 32;

/// 主题插件 `previewSwatches` 最大预览色点数量。
const int kExtThemeMaxPreviewSwatches = 8;

/// 主题插件允许覆盖的多强调色语义角色白名单（与 `AppAccentRole.name` 对齐）。
const Set<String> kExtAllowedThemeRoles = <String>{
  'navNotice',
  'navLife',
  'navToday',
  'navMap',
  'navProfile',
  'space',
  'classroom',
  'rollcall',
  'exam',
  'todo',
  'course',
  'dorm',
  'grades',
  'academic',
  'rank',
  'sport',
  'xuegong',
  'jwgl',
  'scheduleToday',
};

/// 单个功能域的成对配色纯数据规格：前景色、柔和底色、微弱描边色。
@immutable
class ExtThemeRoleColorSpec {
  const ExtThemeRoleColorSpec({
    required this.fg,
    required this.bg,
    required this.border,
  });

  final Color fg;
  final Color bg;
  final Color border;
}

/// 课程块配色纯数据规格。
@immutable
class ExtThemeCourseColorSpec {
  const ExtThemeCourseColorSpec({
    required this.bg,
    required this.border,
    required this.text,
    required this.subText,
    required this.accent,
  });

  final Color bg;
  final Color border;
  final Color text;
  final Color subText;
  final Color accent;
}

/// `.ltplug` 主题插件的样式开关。
@immutable
class ExtThemeStyleSpec {
  const ExtThemeStyleSpec({
    this.usesMultiAccent = true,
    this.cardBordered = true,
    this.navPillIndicator = true,
    this.searchFilled = true,
  });

  final bool usesMultiAccent;
  final bool cardBordered;
  final bool navPillIndicator;
  final bool searchFilled;

  static ExtThemeStyleSpec fromJson(Object? raw) {
    if (raw == null) return const ExtThemeStyleSpec();
    if (raw is! Map) {
      throw const ExtException.parse('主题样式配置 style 必须为对象');
    }
    bool readBool(String key, bool fallback) {
      final val = raw[key];
      if (val == null) return fallback;
      if (val is bool) return val;
      throw ExtException.parse('主题样式配置 style.$key 必须为布尔值');
    }

    return ExtThemeStyleSpec(
      usesMultiAccent: readBool('usesMultiAccent', true),
      cardBordered: readBool('cardBordered', true),
      navPillIndicator: readBool('navPillIndicator', true),
      searchFilled: readBool('searchFilled', true),
    );
  }
}

/// 单一明暗风味（light 或 dark）的声明式色板规格（纯数据层）。
@immutable
class ExtThemeFlavorSpec {
  const ExtThemeFlavorSpec({
    this.paletteColors = const <String, Color>{},
    this.noticeKind = const <String, Color>{},
    this.roleAccents = const <String, ExtThemeRoleColorSpec>{},
    this.coursePalettes = const <ExtThemeCourseColorSpec>[],
  });

  final Map<String, Color> paletteColors;
  final Map<String, Color> noticeKind;
  final Map<String, ExtThemeRoleColorSpec> roleAccents;
  final List<ExtThemeCourseColorSpec> coursePalettes;

  bool get isEmpty =>
      paletteColors.isEmpty &&
      noticeKind.isEmpty &&
      roleAccents.isEmpty &&
      coursePalettes.isEmpty;

  static final RegExp _hexPattern = RegExp(
    r'^#(?:[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$',
  );

  static Color parseColor(Object? raw, String fieldPath) {
    final s = (raw ?? '').toString().trim();
    if (!_hexPattern.hasMatch(s)) {
      throw ExtException.parse('主题颜色格式不合法（$fieldPath）：$raw');
    }
    final hex = s.substring(1);
    final argb = hex.length == 6
        ? int.parse('FF$hex', radix: 16)
        : int.parse(hex, radix: 16);
    return Color(argb);
  }

  static ExtThemeFlavorSpec fromJson(Object? raw, String flavorName) {
    if (raw == null) return const ExtThemeFlavorSpec();
    if (raw is! Map) {
      throw ExtException.parse('主题风味 $flavorName 必须为对象');
    }

    const paletteKeys = <String>{
      'usstRed',
      'usstRedText',
      'bg',
      'card',
      'textPrimary',
      'textSecondary',
      'textMuted',
      'border',
      'borderStrong',
      'divider',
      'surfaceMuted',
      'surfaceSubtle',
      'surfaceFaint',
      'redTint',
      'redTintBg',
      'redWash',
      'fill',
      'label',
      'iconMuted',
      'scrim',
      'pressOverlay',
      'shadow',
      'segmentSelected',
      'hud',
      'success',
      'successText',
      'successBg',
      'successFaint',
      'successBorder',
      'successBorderSoft',
      'warning',
      'warningText',
      'warningBg',
      'warningFaint',
      'warningBorder',
      'danger',
      'dangerBg',
      'dangerBorder',
      'info',
      'infoBg',
      'star',
      'mapAccent',
    };

    if (raw.containsKey('palette') &&
        raw['palette'] != null &&
        raw['palette'] is! Map) {
      throw ExtException.parse('$flavorName.palette 必须为对象');
    }

    final paletteColors = <String, Color>{};
    final rawPalette = raw['palette'] is Map ? raw['palette'] as Map : raw;
    for (final key in paletteKeys) {
      if (rawPalette[key] != null) {
        paletteColors[key] = parseColor(rawPalette[key], '$flavorName.$key');
      }
    }

    final noticeKind = <String, Color>{};
    final rawNotice = raw['noticeKind'];
    if (rawNotice != null) {
      if (rawNotice is! Map) {
        throw ExtException.parse('$flavorName.noticeKind 必须为对象');
      }
      if (rawNotice.length > kExtThemeMaxNoticeKinds) {
        throw ExtException.parse(
          '$flavorName.noticeKind 数量超过上限（最多 $kExtThemeMaxNoticeKinds 项）',
        );
      }
      for (final entry in rawNotice.entries) {
        final k = entry.key.toString().trim();
        if (k.isEmpty) continue;
        noticeKind[k] = parseColor(entry.value, '$flavorName.noticeKind.$k');
      }
    }

    final roleAccents = <String, ExtThemeRoleColorSpec>{};
    final rawRoles = raw['roleAccents'];
    if (rawRoles != null) {
      if (rawRoles is! Map) {
        throw ExtException.parse('$flavorName.roleAccents 必须为对象');
      }
      for (final entry in rawRoles.entries) {
        final roleName = entry.key.toString().trim();
        if (!kExtAllowedThemeRoles.contains(roleName)) {
          throw ExtException.parse('未知主题角色 $flavorName.roleAccents.$roleName');
        }
        final val = entry.value;
        if (val is! Map) {
          throw ExtException.parse('$flavorName.roleAccents.$roleName 必须为对象');
        }
        final fg = parseColor(
          val['fg'],
          '$flavorName.roleAccents.$roleName.fg',
        );
        final bg = parseColor(
          val['bg'],
          '$flavorName.roleAccents.$roleName.bg',
        );
        final border = val['border'] != null
            ? parseColor(
                val['border'],
                '$flavorName.roleAccents.$roleName.border',
              )
            : fg.withValues(alpha: 0.28);
        roleAccents[roleName] = ExtThemeRoleColorSpec(
          fg: fg,
          bg: bg,
          border: border,
        );
      }
    }

    final coursePalettes = <ExtThemeCourseColorSpec>[];
    final rawCourses = raw['coursePalettes'];
    if (rawCourses != null) {
      if (rawCourses is! List) {
        throw ExtException.parse('$flavorName.coursePalettes 必须为数组');
      }
      if (rawCourses.length > kExtThemeMaxCoursePalettes) {
        throw ExtException.parse(
          '$flavorName.coursePalettes 数量超过上限（最多 $kExtThemeMaxCoursePalettes 项）',
        );
      }
      for (var i = 0; i < rawCourses.length; i++) {
        final item = rawCourses[i];
        if (item is! Map) {
          throw ExtException.parse('$flavorName.coursePalettes[$i] 必须为对象');
        }
        coursePalettes.add(
          ExtThemeCourseColorSpec(
            bg: parseColor(item['bg'], '$flavorName.coursePalettes[$i].bg'),
            border: parseColor(
              item['border'],
              '$flavorName.coursePalettes[$i].border',
            ),
            text: parseColor(
              item['text'],
              '$flavorName.coursePalettes[$i].text',
            ),
            subText: parseColor(
              item['subText'],
              '$flavorName.coursePalettes[$i].subText',
            ),
            accent: parseColor(
              item['accent'],
              '$flavorName.coursePalettes[$i].accent',
            ),
          ),
        );
      }
    }

    return ExtThemeFlavorSpec(
      paletteColors: Map<String, Color>.unmodifiable(paletteColors),
      noticeKind: Map<String, Color>.unmodifiable(noticeKind),
      roleAccents: Map<String, ExtThemeRoleColorSpec>.unmodifiable(roleAccents),
      coursePalettes: List<ExtThemeCourseColorSpec>.unmodifiable(
        coursePalettes,
      ),
    );
  }
}

/// `.ltplug` 主题插件（`uiMode: "theme"`）的完整声明式主题规格。
@immutable
class ExtThemeSpec {
  const ExtThemeSpec({
    this.displayName,
    this.style = const ExtThemeStyleSpec(),
    this.light = const ExtThemeFlavorSpec(),
    this.dark = const ExtThemeFlavorSpec(),
    this.previewSwatches = const <Color>[],
  });

  final String? displayName;
  final ExtThemeStyleSpec style;
  final ExtThemeFlavorSpec light;
  final ExtThemeFlavorSpec dark;
  final List<Color> previewSwatches;

  static ExtThemeSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('主题插件缺少合法的 theme 对象');
    }
    final displayNameRaw = raw['displayName']?.toString().trim();
    final displayName = (displayNameRaw != null && displayNameRaw.isNotEmpty)
        ? displayNameRaw
        : null;
    if (displayName != null &&
        displayName.runes.length > kExtThemeMaxDisplayNameChars) {
      throw const ExtException.parse(
        '主题名称 displayName 长度超过上限（最多 $kExtThemeMaxDisplayNameChars 个字符）',
      );
    }
    final style = ExtThemeStyleSpec.fromJson(raw['style']);
    final light = ExtThemeFlavorSpec.fromJson(raw['light'], 'light');
    final dark = ExtThemeFlavorSpec.fromJson(raw['dark'], 'dark');
    if (light.isEmpty && dark.isEmpty) {
      throw const ExtException.parse('theme 至少需要定义 light 或 dark 配色');
    }

    final swatches = <Color>[];
    final rawSwatches = raw['previewSwatches'];
    if (rawSwatches != null) {
      if (rawSwatches is! List) {
        throw const ExtException.parse('theme.previewSwatches 必须为数组');
      }
      if (rawSwatches.length > kExtThemeMaxPreviewSwatches) {
        throw const ExtException.parse(
          'theme.previewSwatches 数量超过上限（最多 $kExtThemeMaxPreviewSwatches 项）',
        );
      }
      for (var i = 0; i < rawSwatches.length; i++) {
        swatches.add(
          ExtThemeFlavorSpec.parseColor(rawSwatches[i], 'previewSwatches[$i]'),
        );
      }
    }

    return ExtThemeSpec(
      displayName: displayName,
      style: style,
      light: light,
      dark: dark,
      previewSwatches: List<Color>.unmodifiable(swatches),
    );
  }
}
