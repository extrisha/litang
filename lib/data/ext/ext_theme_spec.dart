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

Map<dynamic, dynamic> _requireThemeObject(Object? raw, String message) {
  if (raw is Map) return raw;
  throw ExtException.parse(message);
}

List<dynamic> _readThemeList(Object? raw, String path, int limit) {
  if (raw == null) return const [];
  if (raw is! List) throw ExtException.parse('$path 必须为数组');
  _checkThemeItemLimit(raw.length, path, limit);
  return raw;
}

void _checkThemeItemLimit(int count, String path, int limit) {
  if (count > limit) {
    throw ExtException.parse('$path 数量超过上限（最多 $limit 项）');
  }
}

Color _readThemeColor(Map<dynamic, dynamic> object, String key, String path) =>
    ExtThemeFlavorSpec.parseColor(object[key], '$path.$key');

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
    final style = _requireThemeObject(raw, '主题样式配置 style 必须为对象');
    bool readBool(String key) {
      final value = style[key];
      if (value == null) return true;
      if (value is bool) return value;
      throw ExtException.parse('主题样式配置 style.$key 必须为布尔值');
    }

    return ExtThemeStyleSpec(
      usesMultiAccent: readBool('usesMultiAccent'),
      cardBordered: readBool('cardBordered'),
      navPillIndicator: readBool('navPillIndicator'),
      searchFilled: readBool('searchFilled'),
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
    final flavor = _requireThemeObject(raw, '主题风味 $flavorName 必须为对象');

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

    final palette = flavor['palette'];
    final rawPalette = palette == null
        ? flavor
        : _requireThemeObject(palette, '$flavorName.palette 必须为对象');
    final paletteColors = <String, Color>{
      for (final key in paletteKeys)
        if (rawPalette[key] != null)
          key: _readThemeColor(rawPalette, key, flavorName),
    };

    final noticeKind = <String, Color>{};
    final noticePath = '$flavorName.noticeKind';
    final rawNotice = flavor['noticeKind'];
    if (rawNotice != null) {
      final notices = _requireThemeObject(rawNotice, '$noticePath 必须为对象');
      _checkThemeItemLimit(notices.length, noticePath, kExtThemeMaxNoticeKinds);
      for (final entry in notices.entries) {
        final key = entry.key.toString().trim();
        if (key.isEmpty) continue;
        noticeKind[key] = parseColor(entry.value, '$noticePath.$key');
      }
    }

    final roleAccents = <String, ExtThemeRoleColorSpec>{};
    final rolesPath = '$flavorName.roleAccents';
    final rawRoles = flavor['roleAccents'];
    if (rawRoles != null) {
      final roles = _requireThemeObject(rawRoles, '$rolesPath 必须为对象');
      for (final entry in roles.entries) {
        final roleName = entry.key.toString().trim();
        final path = '$rolesPath.$roleName';
        if (!kExtAllowedThemeRoles.contains(roleName)) {
          throw ExtException.parse('未知主题角色 $path');
        }
        final role = _requireThemeObject(entry.value, '$path 必须为对象');
        final fg = _readThemeColor(role, 'fg', path);
        roleAccents[roleName] = ExtThemeRoleColorSpec(
          fg: fg,
          bg: _readThemeColor(role, 'bg', path),
          border: role['border'] != null
              ? _readThemeColor(role, 'border', path)
              : fg.withValues(alpha: 0.28),
        );
      }
    }

    final coursePalettes = <ExtThemeCourseColorSpec>[];
    final coursesPath = '$flavorName.coursePalettes';
    final courses = _readThemeList(
      flavor['coursePalettes'],
      coursesPath,
      kExtThemeMaxCoursePalettes,
    );
    for (var i = 0; i < courses.length; i++) {
      final path = '$coursesPath[$i]';
      final course = _requireThemeObject(courses[i], '$path 必须为对象');
      coursePalettes.add(
        ExtThemeCourseColorSpec(
          bg: _readThemeColor(course, 'bg', path),
          border: _readThemeColor(course, 'border', path),
          text: _readThemeColor(course, 'text', path),
          subText: _readThemeColor(course, 'subText', path),
          accent: _readThemeColor(course, 'accent', path),
        ),
      );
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
    final theme = _requireThemeObject(raw, '主题插件缺少合法的 theme 对象');
    final displayNameRaw = theme['displayName']?.toString().trim();
    final displayName = (displayNameRaw != null && displayNameRaw.isNotEmpty)
        ? displayNameRaw
        : null;
    if (displayName != null &&
        displayName.runes.length > kExtThemeMaxDisplayNameChars) {
      throw const ExtException.parse(
        '主题名称 displayName 长度超过上限（最多 $kExtThemeMaxDisplayNameChars 个字符）',
      );
    }
    final style = ExtThemeStyleSpec.fromJson(theme['style']);
    final light = ExtThemeFlavorSpec.fromJson(theme['light'], 'light');
    final dark = ExtThemeFlavorSpec.fromJson(theme['dark'], 'dark');
    if (light.isEmpty && dark.isEmpty) {
      throw const ExtException.parse('theme 至少需要定义 light 或 dark 配色');
    }

    final rawSwatches = _readThemeList(
      theme['previewSwatches'],
      'theme.previewSwatches',
      kExtThemeMaxPreviewSwatches,
    );
    final swatches = <Color>[
      for (var i = 0; i < rawSwatches.length; i++)
        ExtThemeFlavorSpec.parseColor(rawSwatches[i], 'previewSwatches[$i]'),
    ];

    return ExtThemeSpec(
      displayName: displayName,
      style: style,
      light: light,
      dark: dark,
      previewSwatches: List<Color>.unmodifiable(swatches),
    );
  }
}
