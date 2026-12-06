import 'package:flutter/material.dart';

import '../../../data/models.dart';

/// 课程莫兰迪主题色配置
class CourseTheme {
  const CourseTheme({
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

const List<CourseTheme> coursePalettes = <CourseTheme>[
  CourseTheme(
    bg: Color(0xFFFFF1F0), // 1. 上理薄樱红
    border: Color(0xFFFFCCC7),
    text: Color(0xFFA8071A),
    subText: Color(0xFFCF1322),
    accent: Color(0xFFA31C1C),
  ),
  CourseTheme(
    bg: Color(0xFFE6F4FF), // 2. 天青蓝
    border: Color(0xFFBAE0FF),
    text: Color(0xFF003EB3),
    subText: Color(0xFF0958D9),
    accent: Color(0xFF1677FF),
  ),
  CourseTheme(
    bg: Color(0xFFF6FFED), // 3. 青竹绿
    border: Color(0xFFD9F7BE),
    text: Color(0xFF135200),
    subText: Color(0xFF389E0D),
    accent: Color(0xFF52C41A),
  ),
  CourseTheme(
    bg: Color(0xFFFFF7E6), // 4. 暖杏橙
    border: Color(0xFFFFE7BA),
    text: Color(0xFF873800),
    subText: Color(0xFFD46B08),
    accent: Color(0xFFFA8C16),
  ),
  CourseTheme(
    bg: Color(0xFFF9F0FF), // 5. 薰衣草紫
    border: Color(0xFFEFDBFF),
    text: Color(0xFF391085),
    subText: Color(0xFF531DAB),
    accent: Color(0xFF722ED1),
  ),
  CourseTheme(
    bg: Color(0xFFE6FFFB), // 6. 浅湖青
    border: Color(0xFFB5F5EC),
    text: Color(0xFF00474F),
    subText: Color(0xFF08979C),
    accent: Color(0xFF13C2C2),
  ),
  CourseTheme(
    bg: Color(0xFFFFF0F6), // 7. 山茶粉
    border: Color(0xFFFFD6E7),
    text: Color(0xFF780650),
    subText: Color(0xFFC41D7F),
    accent: Color(0xFFEB2F96),
  ),
  CourseTheme(
    bg: Color(0xFFFEFFE6), // 8. 浅柠黄
    border: Color(0xFFFFFFB8),
    text: Color(0xFF614700),
    subText: Color(0xFFAD8B00),
    accent: Color(0xFFD4B106),
  ),
  CourseTheme(
    bg: Color(0xFFE6FFED), // 9. 碧水荷绿
    border: Color(0xFFB7EB8F),
    text: Color(0xFF0C6B58),
    subText: Color(0xFF1D9C73),
    accent: Color(0xFF20B2AA),
  ),
  CourseTheme(
    bg: Color(0xFFF0F5FF), // 10. 极光晴蓝
    border: Color(0xFFD6E4FF),
    text: Color(0xFF1D39C4),
    subText: Color(0xFF2F54EB),
    accent: Color(0xFF597EF7),
  ),
  CourseTheme(
    bg: Color(0xFFFFF2E8), // 11. 赤陶赭红
    border: Color(0xFFFFD8BF),
    text: Color(0xFF871400),
    subText: Color(0xFFD4380D),
    accent: Color(0xFFFA541C),
  ),
  CourseTheme(
    bg: Color(0xFFF3E8FF), // 12. 丁香紫
    border: Color(0xFFD8B4FE),
    text: Color(0xFF4C1D95),
    subText: Color(0xFF6B21A8),
    accent: Color(0xFF9333EA),
  ),
  CourseTheme(
    bg: Color(0xFFF4F7E6), // 13. 苔藓绿
    border: Color(0xFFD3E0A3),
    text: Color(0xFF3B5323),
    subText: Color(0xFF4D6E30),
    accent: Color(0xFF6B8E23),
  ),
  CourseTheme(
    bg: Color(0xFFFFF0ED), // 14. 珊瑚粉
    border: Color(0xFFFFD4CC),
    text: Color(0xFF8C2210),
    subText: Color(0xFFC43D27),
    accent: Color(0xFFE25238),
  ),
  CourseTheme(
    bg: Color(0xFFEDF2F7), // 15. 苍暮黛蓝
    border: Color(0xFFCBD5E0),
    text: Color(0xFF1A365D),
    subText: Color(0xFF2B6CB0),
    accent: Color(0xFF3182CE),
  ),
  CourseTheme(
    bg: Color(0xFFFFFBE6), // 16. 晨曦金杏
    border: Color(0xFFFFE58F),
    text: Color(0xFF874D00),
    subText: Color(0xFFD48806),
    accent: Color(0xFFFAAD14),
  ),
];

int nameHash(String name) {
  var h = 0;
  for (final code in name.codeUnits) {
    h = (h * 31 + code) & 0x7FFFFFFF;
  }
  return h;
}

/// 由浅色配色派生深色配色。
///
/// 课程块的颜色是**数据**（16 套莫兰迪色，按课程名哈希分配），不能简单套
/// `AppPalette`——那样所有课程会变成同一个色。深色下要保留"每门课一个色相"，
/// 只把明度反过来：底色压到暗、文字提到亮。
///
/// 做法是取浅色里 [CourseTheme.accent] 的色相，按固定饱和度/明度重建五档。
/// 手写 16×5 = 80 个色值既难维护又容易调歪，派生能保证 16 套的色相间距不变。
///
/// 数值是按"白字压在课块上仍可读"调的（bg 明度 0.16、text 0.86），
/// 真机上如果觉得课块偏灰，优先动 bg 的明度而不是饱和度。
CourseTheme darkCourseTheme(CourseTheme light) {
  final hue = HSLColor.fromColor(light.accent).hue;
  Color hsl(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  return CourseTheme(
    bg: hsl(0.22, 0.16),
    border: hsl(0.30, 0.30),
    text: hsl(0.55, 0.86),
    subText: hsl(0.50, 0.70),
    accent: hsl(0.62, 0.60),
  );
}

/// 深色下的 16 套课程配色，与 [coursePalettes] 一一对应（同色调）。
final List<CourseTheme> coursePalettesDark = <CourseTheme>[
  for (final theme in coursePalettes) darkCourseTheme(theme),
];

List<CourseTheme> coursePalettesFor(Brightness brightness) =>
    brightness == Brightness.dark ? coursePalettesDark : coursePalettes;

CourseTheme themeForCourse(
  String name, {
  Brightness brightness = Brightness.light,
}) {
  final palettes = coursePalettesFor(brightness);
  return palettes[nameHash(name) % palettes.length];
}

/// 同一界面课程颜色分配器：保证当周同屏出现的不同课程颜色尽量不重复
Map<String, CourseTheme> buildCourseThemeMap(
  List<Course> courses, {
  Brightness brightness = Brightness.light,
  List<CourseTheme>? overridePalettes,
}) {
  final palettes = (overridePalettes != null && overridePalettes.isNotEmpty)
      ? overridePalettes
      : coursePalettesFor(brightness);
  final distinctNames = <String>[];
  for (final c in courses) {
    if (!distinctNames.contains(c.name)) {
      distinctNames.add(c.name);
    }
  }

  final assignedThemes = <String, CourseTheme>{};
  final usedPaletteIndices = <int>{};

  for (final name in distinctNames) {
    final idealSlot = nameHash(name) % palettes.length;
    var chosenSlot = idealSlot;

    // 若理想色槽已被当周其他课程占用，则线性探测下一个空闲色槽，实现同屏零重复
    if (usedPaletteIndices.contains(chosenSlot) &&
        usedPaletteIndices.length < palettes.length) {
      for (var offset = 1; offset < palettes.length; offset++) {
        final candidate = (idealSlot + offset) % palettes.length;
        if (!usedPaletteIndices.contains(candidate)) {
          chosenSlot = candidate;
          break;
        }
      }
    }

    usedPaletteIndices.add(chosenSlot);
    assignedThemes[name] = palettes[chosenSlot];
  }

  return assignedThemes;
}
