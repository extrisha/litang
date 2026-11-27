import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 可随主题切换的一整套语义色。
///
/// ## 为什么不是「把 AppColors 改成读 Theme」
///
/// [AppColors] 是编译期常量：页面里到处是 `const TextStyle(color: AppColors.x)`
/// 这样的 const 上下文，改成 `Theme.of(context)` 就必须把 const 拆掉、并且
/// 把 `BuildContext` 传进每一个私有 helper（本项目有大量无 context 的
/// `Widget _xxx()` 方法）。那条路要重写 1000 多处调用点。
///
/// 这里走另一条：**两套常量 + 一个 ThemeExtension**。
///   * [AppColors] 继续表示**浅色**，老代码原样能跑（浅色模式零改动）；
///   * 需要适配深色的地方写 `final p = context.palette;`，再把 `AppColors.x`
///     换成 `p.x`（字段名一一对应，机械替换）；
///   * 逐页迁移，迁移完一页就多一页在深色下正常。
///
/// ## 用法
///
/// ```dart
/// Widget build(BuildContext context) {
///   final p = context.palette;
///   return Container(color: p.card, child: Text('hi', style: TextStyle(color: p.textPrimary)));
/// }
/// ```
///
/// 迁移时注意三类**不要**换成 palette 的东西：
///   1. 红底按钮上的白字（`Colors.white` 在两个主题里都是白）；
///   2. 品牌色块本身（[AppColors.usstRed] 的实心按钮底）；
///   3. 课程配色（`today/models/course_theme.dart`，那是数据，要单独做深色变体）。
@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  const AppPalette({
    required this.usstRed,
    required this.usstRedText,
    required this.bg,
    required this.card,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.border,
    required this.borderStrong,
    required this.divider,
    required this.surfaceMuted,
    required this.surfaceSubtle,
    required this.surfaceFaint,
    required this.redTint,
    required this.redTintBg,
    required this.redWash,
    required this.fill,
    required this.label,
    required this.iconMuted,
    required this.scrim,
    required this.pressOverlay,
    required this.shadow,
    required this.segmentSelected,
    required this.hud,
    required this.success,
    required this.successText,
    required this.successBg,
    required this.successFaint,
    required this.successBorder,
    required this.successBorderSoft,
    required this.warning,
    required this.warningText,
    required this.warningBg,
    required this.warningFaint,
    required this.warningBorder,
    required this.danger,
    required this.dangerBg,
    required this.dangerBorder,
    required this.info,
    required this.infoBg,
    required this.star,
    required this.mapAccent,
    required this.noticeKind,
  });

  // 主色：深色下要提亮一档，#A31C1C 压在 #121214 上对比度不够
  //
  // 用途分工（别混）：**实心底/描边**用它（红底白字看的是白的对比度）。
  final Color usstRed;

  /// 主色当**文字/图标**用时的那一档。
  ///
  /// 为什么必须和 [usstRed] 分开：同一个红色不可能同时满足两件事——
  ///   * 当文字压在深色卡片上，需要够亮（亮度越高对比度越高）；
  ///   * 当实心底托白字，需要够暗（#E4695F 上的白字只有 3.1:1）。
  /// 深色下 [usstRed](#D64A44) 作文字只有 3.90:1，不到 AA 4.5；提到 #E4695F 是
  /// 5.14:1（chip 底 4.42:1），但那个值不能拿去当红底。
  ///
  /// 浅色下两者相同：`#A31C1C` 在白底上是 7.66:1，本来就够。
  final Color usstRedText;

  // 面
  final Color bg;
  final Color card;
  final Color surfaceMuted;
  final Color surfaceSubtle;
  final Color surfaceFaint;

  // 字
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;

  // 线
  final Color border;
  final Color borderStrong;
  final Color divider;

  // 主色浅底
  final Color redTint;
  final Color redTintBg;
  final Color redWash;

  // iOS 系统灰与遮罩
  final Color fill;
  final Color label;
  final Color iconMuted;
  final Color scrim;
  final Color pressOverlay;

  /// 投影色。深色下必须仍是黑色而不是 [pressOverlay]（那个在深色下是白色），
  /// 否则搜索框/分段控件的阴影会变成一圈白色发光。
  final Color shadow;

  /// 分段控件（.tabSwitcher 那一类）选中块的底色。
  ///
  /// 深色下不能直接用 [card]：轨道是 ill 12% 叠出来的 ≈ #1D1D22，
  /// 而 card 是 #1E1E20，两者几乎同色，选中态就只剩文字差异了。
  final Color segmentSelected;

  /// 轻提示胶囊的底色（两个主题都是深色系，深色下略提亮）
  final Color hud;

  // 状态四族
  final Color success;
  final Color successText;
  final Color successBg;
  final Color successFaint;
  final Color successBorder;
  final Color successBorderSoft;
  final Color warning;
  final Color warningText;
  final Color warningBg;
  final Color warningFaint;
  final Color warningBorder;
  final Color danger;
  final Color dangerBg;
  final Color dangerBorder;
  final Color info;
  final Color infoBg;

  final Color star;

  /// 地图的「定位 / 轨迹」蓝（和 [AppColors.mapAccent] 同一语义）。
  ///
  /// 深色下提亮一档：定位点、精度圈、轨迹线会压在暗色蒙层上，
  /// `#1565C0` 在暗底上几乎看不见。
  final Color mapAccent;

  /// 通知 / 资讯类型 → 强调色（按明暗主题区分，深色下提亮以保证卡片上 ≥ 4.5:1）。
  final Map<String, Color> noticeKind;

  /// 浅色：**就是** [AppColors] 的值，直接引用，不复制色值。
  static const AppPalette light = AppPalette(
    usstRed: AppColors.usstRed,
    usstRedText: AppColors.usstRed,
    bg: AppColors.bg,
    card: AppColors.card,
    textPrimary: AppColors.textPrimary,
    textSecondary: AppColors.textSecondary,
    textMuted: AppColors.textMuted,
    border: AppColors.border,
    borderStrong: AppColors.borderStrong,
    divider: AppColors.divider,
    surfaceMuted: AppColors.surfaceMuted,
    surfaceSubtle: AppColors.surfaceSubtle,
    surfaceFaint: AppColors.surfaceFaint,
    redTint: AppColors.redTint,
    redTintBg: AppColors.redTintBg,
    redWash: AppColors.redWash,
    fill: AppColors.fill,
    label: AppColors.label,
    iconMuted: AppColors.iconMuted,
    scrim: AppColors.scrim,
    pressOverlay: AppColors.pressOverlay,
    shadow: AppColors.pressOverlay,
    segmentSelected: AppColors.card,
    hud: Color(0xF01C1C1E),
    success: AppColors.success,
    successText: AppColors.successText,
    successBg: AppColors.successBg,
    successFaint: AppColors.successFaint,
    successBorder: AppColors.successBorder,
    successBorderSoft: AppColors.successBorderSoft,
    warning: AppColors.warning,
    warningText: AppColors.warningText,
    warningBg: AppColors.warningBg,
    warningFaint: AppColors.warningFaint,
    warningBorder: AppColors.warningBorder,
    danger: AppColors.danger,
    dangerBg: AppColors.dangerBg,
    dangerBorder: AppColors.dangerBorder,
    info: AppColors.info,
    infoBg: AppColors.infoBg,
    star: AppColors.star,
    mapAccent: AppColors.mapAccent,
    noticeKind: AppColors.noticeKind,
  );

  /// 深色。取值思路：底色用 iOS 的 systemGroupedBackground 系（近黑但不纯黑，
  /// 让卡片靠"略亮一档"浮起来），文字不做到纯白（#F2F2F4，纯白在 OLED 上刺眼），
  /// 主色、状态浅底与分类色统一提亮，保证压在卡片上既不糊成一团也满足对比度。
  static const AppPalette dark = AppPalette(
    usstRed: Color(0xFFCE4540),
    usstRedText: Color(0xFFE4695F),
    bg: Color(0xFF121214),
    card: Color(0xFF1E1E20),
    textPrimary: Color(0xFFF2F2F4),
    textSecondary: Color(0xFFA6A6AD),
    textMuted: Color(0xFF90909A),
    border: Color(0xFF36363A),
    borderStrong: Color(0xFF4A4A4F),
    divider: Color(0xFF2C2C30),
    surfaceMuted: Color(0xFF2A2A2D),
    surfaceSubtle: Color(0xFF232326),
    surfaceFaint: Color(0xFF1A1A1C),
    redTint: Color(0x21CE4540),
    redTintBg: Color(0xFF2E1C1C),
    redWash: Color(0xFF291A1A),
    fill: Color(0xFF767680),
    label: Color(0xFFC9C9CF),
    iconMuted: Color(0xFF9A9AA2),
    scrim: Color(0x66000000),
    pressOverlay: Color(0x1FFFFFFF),
    shadow: Color(0x66000000),
    segmentSelected: Color(0xFF2A2A2D),
    hud: Color(0xF0292A2E),
    success: Color(0xFF4FA97A),
    successText: Color(0xFF6FD3A0),
    successBg: Color(0xFF1D3528),
    successFaint: Color(0xFF1A2C22),
    successBorder: Color(0xFF2F5540),
    successBorderSoft: Color(0xFF37624A),
    warning: Color(0xFFD9A253),
    warningText: Color(0xFFEFC07C),
    warningBg: Color(0xFF342A18),
    warningFaint: Color(0xFF2C2416),
    warningBorder: Color(0xFF57452A),
    danger: Color(0xFFF27458),
    dangerBg: Color(0xFF351E1E),
    dangerBorder: Color(0xFF55302F),
    info: Color(0xFF7E9CF5),
    infoBg: Color(0xFF1E2640),
    star: Color(0xFFE2B45E),
    mapAccent: Color(0xFF5AA0E6),
    noticeKind: <String, Color>{
      '竞赛': Color(0xFFFF6B66),
      '教学': Color(0xFF58A6FF),
      '通知': Color(0xFFF5A642),
      '讲座': Color(0xFFA98AE8),
      '学工': Color(0xFF4FD1C5),
      '就业': Color(0xFF66C76A),
      '科研': Color(0xFF7E93F8),
      '招生': Color(0xFF4DD0E1),
      '新闻': Color(0xFFA6A6AD),
      '党群': Color(0xFF9898A2),
    },
  );

  @override
  AppPalette copyWith({
    Color? usstRed,
    Color? usstRedText,
    Color? bg,
    Color? card,
    Color? textPrimary,
    Color? textSecondary,
    Color? textMuted,
    Color? border,
    Color? borderStrong,
    Color? divider,
    Color? surfaceMuted,
    Color? surfaceSubtle,
    Color? surfaceFaint,
    Color? redTint,
    Color? redTintBg,
    Color? redWash,
    Color? fill,
    Color? label,
    Color? iconMuted,
    Color? scrim,
    Color? pressOverlay,
    Color? shadow,
    Color? segmentSelected,
    Color? hud,
    Color? success,
    Color? successText,
    Color? successBg,
    Color? successFaint,
    Color? successBorder,
    Color? successBorderSoft,
    Color? warning,
    Color? warningText,
    Color? warningBg,
    Color? warningFaint,
    Color? warningBorder,
    Color? danger,
    Color? dangerBg,
    Color? dangerBorder,
    Color? info,
    Color? infoBg,
    Color? star,
    Color? mapAccent,
    Map<String, Color>? noticeKind,
  }) {
    return AppPalette(
      usstRed: usstRed ?? this.usstRed,
      usstRedText: usstRedText ?? this.usstRedText,
      bg: bg ?? this.bg,
      card: card ?? this.card,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textMuted: textMuted ?? this.textMuted,
      border: border ?? this.border,
      borderStrong: borderStrong ?? this.borderStrong,
      divider: divider ?? this.divider,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      surfaceSubtle: surfaceSubtle ?? this.surfaceSubtle,
      surfaceFaint: surfaceFaint ?? this.surfaceFaint,
      redTint: redTint ?? this.redTint,
      redTintBg: redTintBg ?? this.redTintBg,
      redWash: redWash ?? this.redWash,
      fill: fill ?? this.fill,
      label: label ?? this.label,
      iconMuted: iconMuted ?? this.iconMuted,
      scrim: scrim ?? this.scrim,
      pressOverlay: pressOverlay ?? this.pressOverlay,
      shadow: shadow ?? this.shadow,
      segmentSelected: segmentSelected ?? this.segmentSelected,
      hud: hud ?? this.hud,
      success: success ?? this.success,
      successText: successText ?? this.successText,
      successBg: successBg ?? this.successBg,
      successFaint: successFaint ?? this.successFaint,
      successBorder: successBorder ?? this.successBorder,
      successBorderSoft: successBorderSoft ?? this.successBorderSoft,
      warning: warning ?? this.warning,
      warningText: warningText ?? this.warningText,
      warningBg: warningBg ?? this.warningBg,
      warningFaint: warningFaint ?? this.warningFaint,
      warningBorder: warningBorder ?? this.warningBorder,
      danger: danger ?? this.danger,
      dangerBg: dangerBg ?? this.dangerBg,
      dangerBorder: dangerBorder ?? this.dangerBorder,
      info: info ?? this.info,
      infoBg: infoBg ?? this.infoBg,
      star: star ?? this.star,
      mapAccent: mapAccent ?? this.mapAccent,
      noticeKind: noticeKind ?? this.noticeKind,
    );
  }

  /// 用自定义主色派生浅色色板；传 `null` 返回默认上理红。
  ///
  /// 实心底（`usstRed`）配白字、文字色（`usstRedText`）压白卡与浅底均钳制到
  /// WCAG AA（≥ 4.5:1），防止用户选到过亮的颜色后按钮或文字不可读。
  static AppPalette lightWithAccent(Color? accent) {
    if (accent == null) return light;
    final solid = _fitContrast(accent, Colors.white, lighten: false);
    final tintBg = Color.lerp(Colors.white, solid, 0.065)!;
    final wash = Color.lerp(Colors.white, solid, 0.045)!;
    final text = _fitContrast(
      _fitContrast(accent, AppColors.bg, lighten: false),
      tintBg,
      lighten: false,
    );
    return light.copyWith(
      usstRed: solid,
      usstRedText: text,
      redTint: solid.withValues(alpha: 0.12),
      redTintBg: tintBg,
      redWash: wash,
    );
  }

  /// 用自定义主色派生深色色板；传 `null` 返回默认上理红。
  static AppPalette darkWithAccent(Color? accent) {
    if (accent == null) return dark;
    final solid = _fitContrast(accent, Colors.white, lighten: false);
    final tintBg = Color.lerp(dark.card, accent, 0.18)!;
    final wash = Color.lerp(dark.card, accent, 0.13)!;
    final text = _fitContrast(
      _fitContrast(accent, dark.card, lighten: true),
      tintBg,
      lighten: true,
    );
    return dark.copyWith(
      usstRed: solid,
      usstRedText: text,
      redTint: solid.withValues(alpha: 0.13),
      redTintBg: tintBg,
      redWash: wash,
    );
  }

  static double _contrastRatio(Color a, Color b) {
    final la = a.computeLuminance();
    final lb = b.computeLuminance();
    final lighter = la > lb ? la : lb;
    final darker = la > lb ? lb : la;
    return (lighter + 0.05) / (darker + 0.05);
  }

  static Color _fitContrast(
    Color seed,
    Color bg, {
    required bool lighten,
    double minRatio = 4.5,
  }) {
    if (_contrastRatio(seed, bg) >= minRatio) return seed;
    final hsl = HSLColor.fromColor(seed);
    var lo = lighten ? hsl.lightness : 0.0;
    var hi = lighten ? 1.0 : hsl.lightness;
    for (var i = 0; i < 16; i++) {
      final mid = (lo + hi) / 2;
      final candidate = hsl.withLightness(mid).toColor();
      final ok = _contrastRatio(candidate, bg) >= minRatio;
      if (lighten) {
        if (ok) {
          hi = mid;
        } else {
          lo = mid;
        }
      } else {
        if (ok) {
          lo = mid;
        } else {
          hi = mid;
        }
      }
    }
    return hsl.withLightness(lighten ? hi : lo).toColor();
  }

  /// 主题切换不做插值：`MaterialApp` 换 ThemeData 是一次性的，
  /// 没有 `AnimatedTheme` 包着，所以这里按 t 直接取整套（避免逐色 lerp
  /// 产生"半深半浅"的过渡帧）。
  @override
  AppPalette lerp(ThemeExtension<AppPalette>? other, double t) {
    if (other is! AppPalette) return this;
    return t < 0.5 ? this : other;
  }
}

/// `context.palette` 的入口。
///
/// 拿不到扩展时退回浅色——单测里直接 `MaterialApp(home: ...)` 而不挂
/// [AppTheme] 的情况很常见，不该因此崩掉。
extension AppPaletteContext on BuildContext {
  AppPalette get palette =>
      Theme.of(this).extension<AppPalette>() ?? AppPalette.light;
}
