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
  );

  /// 深色。取值思路：底色用 iOS 的 systemGroupedBackground 系（近黑但不纯黑，
  /// 让卡片靠"略亮一档"浮起来），文字不做到纯白（#F2F2F4，纯白在 OLED 上刺眼），
  /// 主色与状态色统一提亮一档保证对比度。
  ///
  /// 这些值是按对比度调的初版，**需要真机再看一遍**：尤其深色下的
  /// successFaint / warningFaint 这类浅底标签，容易"糊在卡片上"。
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
    redTint: Color(0x33D64A44),
    redTintBg: Color(0xFF2A1A1A),
    redWash: Color(0xFF241717),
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
    successBg: Color(0xFF17251C),
    successFaint: Color(0xFF14201A),
    successBorder: Color(0xFF2F5540),
    successBorderSoft: Color(0xFF37624A),
    warning: Color(0xFFD9A253),
    warningText: Color(0xFFEFC07C),
    warningBg: Color(0xFF2A2216),
    warningFaint: Color(0xFF221C12),
    warningBorder: Color(0xFF57452A),
    danger: Color(0xFFF0716D),
    dangerBg: Color(0xFF2E1A1A),
    dangerBorder: Color(0xFF55302F),
    info: Color(0xFF7E9CF5),
    infoBg: Color(0xFF1A2138),
    star: Color(0xFFE2B45E),
    mapAccent: Color(0xFF5AA0E6),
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
    );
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
