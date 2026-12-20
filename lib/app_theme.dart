import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

import 'app_palette.dart';
import 'app_skin.dart';
import 'app_tokens.dart';
import 'data/app_appearance.dart';
import 'services/desktop_font_loader.dart';
import 'widgets/app_motion.dart';
import 'widgets/app_scroll_list.dart';

/// 把数据层的 [AppearanceMode] 映射成 Material 的 [ThemeMode]。
extension AppearanceModeTheme on AppearanceMode {
  ThemeMode get themeMode => switch (this) {
    AppearanceMode.system => ThemeMode.system,
    AppearanceMode.light => ThemeMode.light,
    AppearanceMode.dark => ThemeMode.dark,
  };
}

/// 方案 A · 学院红锚定高对比配色（冷灰纸底 + 纯白卡片细描边 + 多功能域强调色）。
///
/// ## 谁是颜色的唯一真值
///
/// **这里是**。页面代码取色请用 `context.palette.xxx`（随明暗主题切换）；`AppColors` 只是浅色基准常量，不要直接在页面里用，也不要为了"尊重主题"改写
/// 成 `Theme.of(context).colorScheme.xxx`：全库 `Theme.of(context)` 只被读过
/// 1 次，而 `ColorScheme` 是从 seed 派生出来的，`secondary` / `surface` 这些
/// 槽位拿到的是 M3 算出来的紫灰，不是校色。散点改造成 Theme 读取只会让
/// 颜色多出第二个真值。
///
/// `ThemeData`（[AppTheme.light]）的职责是另一件事：**框架组件的默认皮肤**
/// ——按钮、开关、滑杆、chip、分割线、ListTile、TabBar、日期选择器、Dialog、
/// SnackBar、页面转场。这些组件的默认值来自 Material，不显式覆盖就会回到
/// M3 的 16/12 字号与派生色。
///
/// ## 深色模式
///
/// 走「两套常量 + `ThemeExtension`」方案（见 [AppPalette]）：[AppColors]
/// 作为浅色基准常量，页面代码通过 `context.palette.x` 取当前明暗主题下的颜色。
class AppColors {
  static const Color usstRed = Color(0xFFC41E2E);
  static const Color usstRedText = Color(0xFFB01828);
  static const Color bg = Color(0xFFE8EEF6);
  static const Color card = Color(0xFFF8FAFD);
  static const Color textPrimary = Color(0xFF131B29);

  /// 次要文字（副标题、时间戳、来源）。11pt 是主要用途，所以按 **AA 正文** 的
  /// 4.5:1 取值，不是只在 18pt 以上才达标的 3:1：冰瓷卡 6.88:1、页面底 6.16:1、
  /// 控件底 6.33:1。
  static const Color textSecondary = Color(0xFF4A5870);

  static const Color border = Color(0xFFD5E0EE);
  static const Color redTint = Color(0x1FC41E2E); // 12% 红，用于标签底 / 选中态

  // ---------------------------------------------------------------------------
  // 语义色板
  //
  // 页面里原本直接写 `Color(0xFFF3F4F6)` 这类 Tailwind 色值，全项目 493 处、
  // 227 种。这里把**高频且有明确语义**的收成 token；一次性调色板
  // （`today/models/course_theme.dart` 的 16 套课程色）保持原样不动，
  // 它们是数据不是主题。
  // ---------------------------------------------------------------------------

  /// 中性面：冰瓷雾蓝底（未选中 chip、搜索框、次级按钮）
  static const Color surfaceMuted = Color(0xFFEBF1F9);

  /// 中性面：更浅的卡片/分组底
  static const Color surfaceSubtle = Color(0xFFF0F5FB);
  static const Color surfaceFaint = Color(0xFFF4F8FC);

  /// 分隔线（比 [border] 更淡）
  static const Color divider = Color(0xFFE0E8F3);

  /// 边框：比 [border] 深一档（用于填底控件与搜索框细描边）
  static const Color borderStrong = Color(0xFFC8D7EA);

  /// 三级文字（占位、弱提示）。
  ///
  /// 同样按 AA 正文取值（冰瓷卡 5.90:1、页面底 5.28:1、控件底 5.43:1）。它同时是
  /// `inputDecorationTheme.hintStyle` 的颜色，占位文字也是文字，不能只图"淡"。
  static const Color textMuted = Color(0xFF54627A);

  /// 成功（已完成 / 已提交 / 通过）
  static const Color success = Color(0xFF168A55);
  static const Color successText = Color(0xFF0F6D42);
  static const Color successBg = Color(0xFFDEF7EC);
  static const Color successBorder = Color(0xFF9EE2C4);
  static const Color successFaint = Color(0xFFECFBF4);
  static const Color successBorderSoft = Color(0xFFBCEBD6);

  /// 警告（须审核 / 即将截止 / 暂离）
  static const Color warning = Color(0xFFD97706);
  static const Color warningText = Color(0xFF9A4D00);
  static const Color warningBg = Color(0xFFFEF2D6);
  static const Color warningFaint = Color(0xFFFFF8E8);
  static const Color warningBorder = Color(0xFFF8D891);

  /// 危险 / 错误 / 欠费 / 已截止
  ///
  /// 取 `#C8231A`：色相向橙红偏移，和品牌茜红 `#C41E2E` 拉开，避免
  /// "选中/品牌"与"出错"读成同一种红；同时压在 [dangerBg] 与白底上均达 AA。
  static const Color danger = Color(0xFFC8231A);
  static const Color dangerBg = Color(0xFFFEE4E2);
  static const Color dangerBorder = Color(0xFFFBBAB5);

  /// 信息 / 中性强调（非上理红的入口色）
  static const Color info = Color(0xFF1D56C6);
  static const Color infoBg = Color(0xFFE8F0FE);

  /// 主色浅底：选中态背景
  static const Color redTintBg = Color(0xFFFCE9ED);

  /// 淡红洗色：课表「今天这一列」「当前节次」「周次面板选中项」的底色。
  /// 比 [redTint]（12% 红叠加）更浅一档，用在需要整块铺的地方。
  static const Color redWash = Color(0xFFFFF0F3);

  // ---------------------------------------------------------------------------
  // 系统灰与遮罩
  //
  // 这三档灰原本散在页面里（`Color(0xFF8E8E93)`、`Color(0xFF767680)`、
  // `Color(0xFF3C3C43)`），都是 iOS 的系统灰：填充底、label、次要图标。
  // 它们跟 [textSecondary] / [surfaceMuted] 不是一回事——前者半透明叠加，
  // 后者是实色，混用会让同一屏幕出现两种"灰"。
  // ---------------------------------------------------------------------------

  /// iOS systemFill：搜索框、分段控件轨道这类半透明填充底（常配 alpha 用）
  static const Color fill = Color(0xFF6B768C);

  /// iOS label：需要压暗的次要文字/描边（常配 alpha 用）
  static const Color label = Color(0xFF333D4F);

  /// 次要图标、占位符号（比 [textSecondary] 略冷）
  static const Color iconMuted = Color(0xFF7A869A);

  /// 弹层遮罩：深蓝黑 20%，与 `app_overlays.dart` 同一档
  static const Color scrim = Color(0x330F172A);

  /// 按压/高亮叠加：冷深蓝黑 8%，与主题 `highlightColor` 同一档
  static const Color pressOverlay = Color(0x14141923);

  /// 星级标记（「教务识别到的学院」这类强调项）：比 warning 更暖的金
  static const Color star = Color(0xFFE09819);

  /// 地图的「定位 / 轨迹」蓝。
  ///
  /// 它不参与品牌配色——定位点、精度圈、轨迹线属于地图这类"第三方语义面"，
  /// 红色在这里会被读成"告警"。所以单独给一档，而不是复用 usstRed 或 info
  /// （info 是"信息强调"，和位置无关）。原来这套蓝在 map_page 里散成四个
  /// 字面量（0x1A1976D2 / 0x661976D2 / 0xFF1565C0 / 0x332196F3），
  /// 深浅色也无从适配。
  static const Color mapAccent = Color(0xFF1565C0);

  /// 通知 / 资讯类型 → 强调色。
  ///
  /// 首页筛选条与搜索结果页的类型标签共用这一份：之前两处各抄了一遍
  /// 8~10 项的同值 Map，改一处就会两处不一致（首页还多「党群」一项）。
  /// 这类"类型色"属于主题，不是数据，所以放在这里而不是 data/。
  static const Map<String, Color> noticeKind = <String, Color>{
    '竞赛': Color(0xFFC41E2E),
    '教学': Color(0xFF1D56C6),
    '通知': Color(0xFF9E4800),
    '讲座': Color(0xFF6D28D9),
    '学工': Color(0xFF0A6C63),
    '就业': Color(0xFF126E3E),
    '科研': Color(0xFF3B4CD6),
    '招生': Color(0xFF006A80),
    '新闻': Color(0xFF475569),
    '党群': Color(0xFF8C3B4E),
  };

  /// 绩点档位：颜色收敛在 [AppGrade] 里，不再按 0.5 细分八种色相。
  static Color gradeColor(double? gpa) => AppGrade.color(gpa);
}

/// 绩点档位。
///
/// 学校的绩点是 **4.5 → 1.0 每 0.5 一档**（0 才是不及格），所以档位必须保留
/// 八档，不能像之前那样压成五档。八档的难点是"既分得开、又不彩虹"，
/// 这里的解法是**一条降温路径**：
///
///   金 → 橄榄绿 → 松绿 → 青 → 蓝 → 蓝灰 → 石板灰 → 灰红
///   (4.5)                                    (1.0)  (0)
///
/// 三条约束同时满足：
///   1. **相邻可辨**：相邻档的色相至少差 25°，或明度差 ≥ 8%；
///   2. **整体有序**：色相单向从暖走到冷，到及格段收成中性灰，不再出现
///      紫、珊瑚红这类"跳色"，一列扫下来是渐变而不是彩虹；
///   3. **低分不报警**：1.0 档是石板灰，只有 0 分（不及格）才用灰红；
///   4. 全部颜色在各自主题卡片底色上对比度 ≥ 4.4:1，任何字号都能当文字色直接用。
///
/// 档位不再在界面上显示文字标签（用户只需要"绩点数字 + 颜色"），
/// [label] 仅用于无障碍语义。
enum GradeTier {
  g45('4.5', Color(0xFF7E5715), Color(0xFFE5B55A)),
  g40('4.0', Color(0xFF9C6E1B), Color(0xFFCCA14E)),
  g35('3.5', Color(0xFF4F7F3C), Color(0xFF8CC870)),
  g30('3.0', Color(0xFF2F7A55), Color(0xFF67C695)),
  g25('2.5', Color(0xFF2C7480), Color(0xFF64BECA)),
  g20('2.0', Color(0xFF3C6B9E), Color(0xFF7AB0EA)),
  g15('1.5', Color(0xFF4A5478), Color(0xFF909CD0)),
  g10('1.0', Color(0xFF6E767D), Color(0xFFA6AEB5)),

  /// 不及格（绩点 0）
  g00('0', Color(0xFF96564F), Color(0xFFE08D85)),

  /// 没有绩点数据
  unknown('--', Color(0xFF6F7378), Color(0xFFA3A8AE));

  const GradeTier(this.label, this.color, this.darkColor);

  /// 档位名（仅无障碍语义，界面不展示）
  final String label;

  /// 浅色卡片底上的文字色。
  final Color color;

  /// 深色卡片底（`AppPalette.dark.card`）上的文字色，保持同一降温色序并提亮至 ≥ 6:1。
  final Color darkColor;

  Color colorFor(Brightness brightness) =>
      brightness == Brightness.dark ? darkColor : color;

  /// 浅底：9% 主色，用于分数背景条
  Color get background => color.withValues(alpha: 0.09);

  /// 描边：24% 主色
  Color get border => color.withValues(alpha: 0.24);

  /// 按学校口径归到 0.5 档：4.37 → 4.0 档，3.0 → 3.0 档。
  static GradeTier of(double? gpa) {
    if (gpa == null) return GradeTier.unknown;
    // 浮点误差：4.5 可能算成 4.4999999
    final value = double.parse(gpa.toStringAsFixed(2));
    if (value >= 4.5) return GradeTier.g45;
    if (value >= 4.0) return GradeTier.g40;
    if (value >= 3.5) return GradeTier.g35;
    if (value >= 3.0) return GradeTier.g30;
    if (value >= 2.5) return GradeTier.g25;
    if (value >= 2.0) return GradeTier.g20;
    if (value >= 1.5) return GradeTier.g15;
    if (value >= 1.0) return GradeTier.g10;
    return GradeTier.g00;
  }
}

/// 绩点展示的便捷入口。
class AppGrade {
  AppGrade._();

  static GradeTier tier(double? gpa) => GradeTier.of(gpa);

  static Color color(double? gpa, {Brightness brightness = Brightness.light}) =>
      GradeTier.of(gpa).colorFor(brightness);
}

class AppTheme {
  /// 滚动物理：Apple 平台与 Android 都走 iOS 的 rubber-band 回弹，
  /// 桌面（Windows / Linux）保留各自的默认物理——鼠标滚轮下回弹很怪。
  static ScrollBehavior scrollBehavior() => const _AppScrollBehavior();

  /// 浅色主题。等价于 [build] 传 [AppPalette.light]（或自定义 [palette]）。
  static ThemeData light({AppPalette? palette, AppSkin? skin}) => build(
    palette ?? AppPalette.light,
    Brightness.light,
    skin: skin ?? AppSkin.standardLight,
  );

  /// 深色主题。
  ///
  /// 注意：**页面是否真的变深取决于迁移进度**。`AppColors` 仍是浅色常量，
  /// 页面里没换成 `context.palette` 的地方在深色下依然是浅色块；主题层
  /// （框架组件、弹层、卡片壳）已经全部走 palette。
  static ThemeData dark({AppPalette? palette, AppSkin? skin}) => build(
    palette ?? AppPalette.dark,
    Brightness.dark,
    skin: skin ?? AppSkin.standardDark,
  );

  /// 两套主题唯一的区别是 [AppPalette]、[AppSkin] 与 [Brightness]，其余皮肤参数共用。
  static ThemeData build(AppPalette p, Brightness brightness, {AppSkin? skin}) {
    final effectiveSkin = skin ?? AppSkin.standardFor(brightness);
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    final isApple =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    final fontFamily = isWindows
        ? (DesktopFontLoader.loadedFamily ?? 'Microsoft YaHei UI')
        : null;
    final fontFallback = isWindows
        ? const <String>[
            'Microsoft YaHei UI',
            'Microsoft YaHei',
            'Segoe UI',
            'Segoe UI Emoji',
            'Segoe UI Symbol',
          ]
        : isApple
        ? const <String>['PingFang SC', 'Hiragino Sans GB']
        : const <String>[
            'Noto Sans CJK SC',
            'Noto Sans SC',
            'PingFang SC',
            'Microsoft YaHei UI',
          ];
    TextStyle withFont(TextStyle style) => style.copyWith(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
    );
    final scheme = ColorScheme.fromSeed(
      seedColor: p.usstRed,
      brightness: brightness,
    ).copyWith(primary: p.usstRed, surface: p.card, onSurface: p.textPrimary);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      extensions: <ThemeExtension<dynamic>>[p, effectiveSkin],
      scaffoldBackgroundColor: p.bg,
      appBarTheme: AppBarTheme(
        // 导航栏和页面**同色**（iOS 的分组页就是这样：栏不单独发白）。
        // 之前这里是 `p.card`，于是「设置」页是浅灰栏、「成绩总览」是白栏；
        // 更麻烦的是 M3 会在内容滚到栏下面时叠一层 primary 色 tint——白栏
        // 一往下拉就泛红，看着像旧代码没删干净。
        backgroundColor: p.bg,
        foregroundColor: p.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        // M3 默认标题是 22px/w400（`titleLarge`），比全站的区块标题(15/w700)
        // 和「今日」页的页头(18/w700)都大一号。统一到 18/w700。
        titleTextStyle: withFont(
          TextStyle(
            fontSize: AppType.title3,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
      ),
      // 底部导航：按皮肤决定是否展示彩色胶囊指示器，图标/文字统一取 palette / role。
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: p.card,
        indicatorColor: effectiveSkin.navPillIndicator
            ? p.redTint
            : Colors.transparent,
        indicatorShape: effectiveSkin.navPillIndicator
            ? const StadiumBorder()
            : null,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 60,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 24,
            color: selected ? p.usstRedText : p.textSecondary,
          );
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return withFont(
            TextStyle(
              fontSize: AppType.caption2,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              color: selected ? p.usstRedText : p.textSecondary,
            ),
          );
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: p.card,
        indicatorColor: Colors.transparent,
        selectedIconTheme: IconThemeData(size: 24, color: p.usstRedText),
        unselectedIconTheme: IconThemeData(size: 24, color: p.textSecondary),
        selectedLabelTextStyle: withFont(
          TextStyle(
            fontSize: AppType.caption2,
            fontWeight: FontWeight.w600,
            color: p.usstRedText,
          ),
        ),
        unselectedLabelTextStyle: withFont(
          TextStyle(
            fontSize: AppType.caption2,
            fontWeight: FontWeight.w500,
            color: p.textSecondary,
          ),
        ),
      ),
      // 默认文字阶梯：页面里绝大多数文字都显式取 AppType，但框架自带的
      // 那些（Tooltip、SnackBar、日期选择器等）吃的是 textTheme。
      textTheme: TextTheme(
        headlineSmall: TextStyle(
          fontSize: AppType.title2,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
          height: AppType.lineSnug,
        ),
        titleLarge: TextStyle(
          fontSize: AppType.title3,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
          height: AppType.lineSnug,
        ),
        bodyLarge: TextStyle(
          fontSize: AppType.body,
          color: p.textPrimary,
          height: AppType.lineNormal,
        ),
        bodyMedium: TextStyle(
          fontSize: AppType.body,
          color: p.textPrimary,
          height: AppType.lineNormal,
        ),
        bodySmall: TextStyle(
          fontSize: AppType.footnote,
          color: p.textSecondary,
          height: AppType.lineNormal,
        ),
        titleMedium: TextStyle(
          fontSize: AppType.callout,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          height: AppType.lineSnug,
        ),
        titleSmall: TextStyle(
          fontSize: AppType.subhead,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
          height: AppType.lineSnug,
        ),
        labelLarge: TextStyle(
          fontSize: AppType.callout,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
        labelMedium: TextStyle(
          fontSize: AppType.footnote,
          fontWeight: FontWeight.w600,
          color: p.textPrimary,
        ),
        labelSmall: TextStyle(
          fontSize: AppType.caption1,
          fontWeight: FontWeight.w500,
          color: p.textSecondary,
        ),
      ),
      // 列表行：M3 默认标题 16/w500、副标题 14，和全站的 14 / 11 不是一档。
      listTileTheme: ListTileThemeData(
        titleTextStyle: withFont(
          TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w400,
            color: p.textPrimary,
            height: AppType.lineSnug,
          ),
        ),
        subtitleTextStyle: withFont(
          TextStyle(
            fontSize: AppType.caption1,
            color: p.textSecondary,
            height: AppType.lineNormal,
          ),
        ),
        iconColor: p.textSecondary,
      ),
      // 四个页面用 TabBar：标签是**文字**，所以走 `usstRedText`（深色下才够
      // 对比度）；指示条是实心色块，走 `usstRed`。原来两处都写 `usstRed`，
      // 于是页面又各自写一遍 `labelColor: p.usstRedText` 把它盖回来。
      tabBarTheme: TabBarThemeData(
        labelColor: p.usstRedText,
        unselectedLabelColor: p.textSecondary,
        indicatorColor: p.usstRed,
        dividerColor: Colors.transparent,
        // 横向内边距收到 6：默认 16×2 在 3~5 个 Tab 平分屏宽时太奢侈，
        // 「章节 55」这种带计数的标签会被挤到淡出（最后一个字只剩一半）。
        labelPadding: const EdgeInsets.symmetric(horizontal: AppSpace.tight),
        labelStyle: withFont(
          const TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
          ),
        ),
        unselectedLabelStyle: withFont(
          const TextStyle(fontSize: AppType.subhead),
        ),
      ),
      // 光标与选中底色。
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: p.usstRed,
        selectionColor: p.usstRed.withValues(alpha: 0.24),
        selectionHandleColor: p.usstRed,
      ),
      // 输入框只统一提示文字与光标，**不设边框**：20 处 TextField 大多自带
      // InputDecoration（无边框的搜索框、填底的登录框），加全局 outline 会把
      // 它们变成「框住」的样子，属于改设计而不是统一。
      inputDecorationTheme: InputDecorationTheme(
        hintStyle: withFont(
          TextStyle(fontSize: AppType.body, color: p.textMuted),
        ),
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
      // 日期选择器：M3 默认头部是浅色 primaryContainer，和全站的红色头图不一致
      datePickerTheme: DatePickerThemeData(
        backgroundColor: p.card,
        headerBackgroundColor: p.usstRed,
        headerForegroundColor: Colors.white,
      ),
      // 兜底：任何没走 AppAlertDialog 的 Dialog / bottom sheet 也不该有阴影
      // 和 Material 大圆角。
      dialogTheme: DialogThemeData(
        backgroundColor: p.card,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: p.card,
        elevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xxl),
          ),
        ),
      ),
      // 兜底：正常情况下提示走 AppToast；万一有裸 SnackBar，也长成同一个圆角条。
      snackBarTheme: SnackBarThemeData(
        backgroundColor: p.hud,
        contentTextStyle: withFont(
          const TextStyle(
            fontSize: AppType.subhead,
            color: Colors.white,
            height: AppType.lineSnug,
          ),
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      // 按压反馈向 iOS 看齐：按下去整块变暗（深色下变亮），不是水波纹。
      //
      // 这里比 `pressOverlay`（8%）再深一档到 12%：裸 InkWell / ListTile 只靠
      // 这层高亮做反馈（本项目关了水波纹），8% 在浅灰底上几乎看不见，用户
      // 会以为"点了没反应"。12% 是 iOS 列表行选中的量级。
      splashFactory: NoSplash.splashFactory,
      highlightColor: p.pressOverlay.withValues(alpha: 0.12),
      // 按钮向 iOS 看齐：扁平圆角矩形（AppRadius.lg），不要 Material 的阴影与波浪。
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: p.usstRed,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: AppSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: withFont(
            const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: p.usstRed,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: AppSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: withFont(
            const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor:
              brightness == Brightness.light && effectiveSkin.searchFilled
              ? p.surfaceMuted
              : null,
          foregroundColor: p.usstRedText,
          side: BorderSide(
            color: brightness == Brightness.light && effectiveSkin.searchFilled
                ? p.borderStrong
                : p.border,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: AppSpace.md,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: withFont(const TextStyle(fontSize: AppType.callout)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: p.usstRedText,
          textStyle: withFont(
            const TextStyle(
              fontSize: AppType.callout,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
      // 开关向 iOS 看齐：去掉 M3 的描边，纯色胶囊 + 圆点
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.all(
          brightness == Brightness.dark ? p.textPrimary : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? p.usstRed
              : p.surfaceMuted,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        overlayColor: WidgetStateProperty.all(Colors.transparent),
      ),
      // 滑条：全站兜底皮肤。`AppScrollList` 内部还会再套一层（按调用点改
      // `mainAxisMargin`），这里管的是**没有套壳的滚动视图**：桌面端框架自动
      // 补的那根，以及 `CustomScrollView + SliverList` 的页面（空教室、全校
      // 排课、培养计划、空间预约）。不设的话它们是框架默认的 6px 灰条，
      // 和全站 3px 纯黑对不上——一处改，这些页面自动对齐。
      scrollbarTheme: appScrollbarThemeData(
        isDark: brightness == Brightness.dark,
      ),
      // 滑杆向 iOS 看齐：细轨道 + 圆点
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: p.usstRed,
        inactiveTrackColor: p.surfaceMuted,
        thumbColor: brightness == Brightness.dark ? p.textPrimary : p.card,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 1,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        overlayColor: p.usstRed.withValues(alpha: 0.12),
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        // 禁用态（小组件「不透明度」在实心/透明风格下不可调）：不给这三个槽位
        // 就会回落到 M3 的 onSurface 12% —— 一根灰轨道配一颗几乎看不见的灰点，
        // 和这套 iOS 皮肤不是一家。整条变灰 = "看得见、但按不动"。
        disabledActiveTrackColor: p.surfaceMuted,
        disabledInactiveTrackColor: p.surfaceMuted,
        disabledThumbColor: p.iconMuted,
        showValueIndicator: ShowValueIndicator.onDrag,
        valueIndicatorColor: p.textPrimary,
        valueIndicatorTextStyle: withFont(
          TextStyle(fontSize: AppType.caption1, color: p.card),
        ),
      ),
      // 选项 chip 全局统一：之前 5 处 ChoiceChip 各自 inline 重写皮肤。
      //
      // 选中态的文字颜色用 WidgetStateColor：`WidgetStateColor` 本身是
      // `Color` 的子类，所以能直接塞进 TextStyle.color，由框架按 selected
      // 状态解析——调用点就不用再写 `color: isSel ? Colors.white : ...`。
      chipTheme: ChipThemeData(
        backgroundColor: p.surfaceMuted,
        selectedColor: p.usstRed,
        disabledColor: p.surfaceMuted,
        showCheckmark: false,
        checkmarkColor: Colors.transparent,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xxs,
        ),
        labelStyle: withFont(
          TextStyle(
            fontSize: AppType.caption1,
            fontWeight: FontWeight.w500,
            color: WidgetStateColor.resolveWith(
              (states) => states.contains(WidgetState.selected)
                  ? Colors.white
                  : p.textPrimary,
            ),
          ),
        ),
      ),
      // 悬浮单图标按钮全站统一为正圆浮球
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        shape: CircleBorder(),
      ),
      // 分隔线：全项目 25 处 Divider，其中 14 处是裸 `Divider()`（默认 1px、
      // 颜色取 M3 outlineVariant）。这里只统一颜色与粗细，**不动 space/height**。
      dividerTheme: DividerThemeData(color: p.divider, thickness: 0.6),
      // 全局页面转场：iOS 那套。所有平台都列上：iOS / macOS 原本就由框架给
      // Cupertino 转场，这里换成同一个实现的包装，只为多一道「系统移除动画
      // → 直接切页」的门控；桌面端也因此和手机端一致。
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: AppPageTransitionsBuilder(),
          TargetPlatform.iOS: AppPageTransitionsBuilder(),
          TargetPlatform.macOS: AppPageTransitionsBuilder(),
          TargetPlatform.fuchsia: AppPageTransitionsBuilder(),
          TargetPlatform.linux: AppPageTransitionsBuilder(),
          TargetPlatform.windows: AppPageTransitionsBuilder(),
        },
      ),
    );
  }
}

/// 列表统一物理：允许内容不满一屏也能下拉刷新，并继承全局 [_AppScrollBehavior]
/// 的平台滚动物理（移动端 iOS 回弹，Windows/Linux 桌面端 Clamping）。
const ScrollPhysics kAppListPhysics = AlwaysScrollableScrollPhysics();

/// 「滑到两头以后，把剩下的拖动交给外层滚动容器」的回调。
///
/// 入参是**手指方向上的位移**（正 = 手指往下 = 内容往下走 / `pixels` 减小），
/// 返回值是这个容器**真的接走**了多少（0 = 它也顶到头了，一点都不接）。
/// 单位、符号和 `applyPhysicsToUserOffset` 的 `offset` 完全一致，直接相加即可。
typedef AppScrollHandoff = double Function(double delta);

/// 「松手时的惯性（甩动）已经出了卡片，交给外层」的回调。
///
/// 入参是**卡片本来要用的速度**（pixel/s，正 = `pixels` 增大 = 内容往上走），
/// 和外层 `goBallistic` 的符号一致，原样传过去就行。
/// 返回 true = 外层接了，卡片自己不再起弹道。
typedef AppScrollFlingHandoff = bool Function(double velocity);

/// 卡片内滚动模块（待办卡）的物理：Bouncing 的手感 + 越界上限 + **向外交接**。
///
/// 为什么不能直接用 [kAppListPhysics]：整页列表越界 140px 也只占视口 12%，
/// 卡片模块视口只有 ~250px，同样的越界占掉一半高度，加上上方就是卡片白边，
/// 看起来像"内容掉下去了、卡片空了一块"（这就是 35.2 当时退回 Clamping 的原因）。
/// 这里把越界卡在 [maxOverscroll]：到上限后不再跟手，松手仍由 Bouncing 的弹簧
/// 回位——滑条跟着离线、回弹，和全站一样，只是最多露 16px 白。
///
/// 为什么还要 [handoff] / [flingHandoff]：卡片是嵌在页面列表里的**第二个**纵向
/// 滚动视图。Flutter 的手势竞技场只会把拖动判给最里层那一个，它滑到两头以后并不会
/// 像 iOS/Android 原生滚动那样把拖动递回外层——手指按在卡片上时整页既上不去也下
/// 不来，表现就是"这一段被锁死"。所以到边的那一帧先把位移交给外层（[handoff]），
/// 松手时把惯性也交出去（[flingHandoff]），外层顶到头了才轮到卡片自己越界回弹。
/// 越界留白的观感不变，只是不再"吃掉"页面滚动。
class AppBoundedBouncePhysics extends BouncingScrollPhysics {
  const AppBoundedBouncePhysics({
    super.parent,
    this.handoff,
    this.flingHandoff,
    this.onHandoffEnd,
    this.allowOverscroll = true,
  });

  /// 到边后把位移交给外层（见 [AppScrollHandoff]）；不传就是纯卡片内回弹。
  final AppScrollHandoff? handoff;

  /// 松手后把惯性交给外层（见 [AppScrollFlingHandoff]）；不传就是卡片自己跑。
  final AppScrollFlingHandoff? flingHandoff;

  /// 控制权回到卡片内部或结束拖拽时，通知外层交接会话结束当前 Drag。
  final VoidCallback? onHandoffEnd;

  /// 是否允许卡片自身越界回弹（移动端 true，桌面端 false）。
  final bool allowOverscroll;

  /// 判"刚好在边上"的容差（像素）。
  static const double _edgeTolerance = 0.5;

  /// 底部白边是 22（见 `_bottomBand`），留 6px 余量。
  /// 顶部允许的越界（下拉）。顶部白边约 44，留余量。
  static const double maxOverscrollTop = 32;

  /// 底部允许的越界（上推）。底部白边 22，取 20 不碰圆角。
  static const double maxOverscrollBottom = 20;

  /// 兼容旧引用（两端取同一档时用）。
  static const double maxOverscroll = maxOverscrollTop;

  /// 必须重写：`BouncingScrollPhysics.applyTo` 硬编码返回 `BouncingScrollPhysics`，
  /// 不重写的话 `Scrollable` 一 `applyTo` 就把子类丢了（上限失效）。
  @override
  AppBoundedBouncePhysics applyTo(ScrollPhysics? ancestor) {
    return AppBoundedBouncePhysics(
      parent: buildParent(ancestor),
      // 回调必须跟着走：`Scrollable` 拿到的永远是 `applyTo` 出来的那一份
      handoff: handoff,
      flingHandoff: flingHandoff,
      onHandoffEnd: onHandoffEnd,
      allowOverscroll: allowOverscroll,
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (allowOverscroll) {
      return super.applyBoundaryConditions(position, value);
    }
    if (value < position.pixels &&
        position.pixels <= position.minScrollExtent) {
      return value - position.pixels;
    }
    if (position.maxScrollExtent <= position.pixels &&
        position.pixels < value) {
      return value - position.pixels;
    }
    if (value < position.minScrollExtent &&
        position.minScrollExtent < position.pixels) {
      return value - position.minScrollExtent;
    }
    if (position.pixels < position.maxScrollExtent &&
        position.maxScrollExtent < value) {
      return value - position.maxScrollExtent;
    }
    return 0.0;
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    // 拖动时位移已经交给外层了，松手这一下惯性也得跟着交，否则就是
    // "跟手跟到一半，一松手页面立刻停"。
    //
    // 只在贴近边界（允许 ±_edgeTolerance 的微小越界）且速度朝外时接手；
    // 真正拉出较深越界后的松手回弹照旧交给 Bouncing 的弹簧。
    final flingHandoff = this.flingHandoff;
    if (velocity != 0 && flingHandoff != null) {
      final atEnd =
          velocity > 0 &&
          (position.pixels - position.maxScrollExtent).abs() <= _edgeTolerance;
      final atStart =
          velocity < 0 &&
          (position.pixels - position.minScrollExtent).abs() <= _edgeTolerance;
      // 外层接走了：卡片停在边上（返回 null → `goBallistic` 走 goIdle）
      if ((atEnd || atStart) && flingHandoff(velocity)) return null;
    }
    onHandoffEnd?.call();
    if (!allowOverscroll) {
      return const ClampingScrollPhysics().createBallisticSimulation(
        position,
        velocity,
      );
    }
    return super.createBallisticSimulation(position, velocity);
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    // 手指向下 = offset 正 = pixels 减小（顶部越界方向）
    final min = position.minScrollExtent;
    final max = position.maxScrollExtent;
    final pixels = position.pixels;
    final target = pixels - offset;

    // 1. 卡片自身已在越界中且往回拉（向 [min, max] 回归）：优先消化卡片自身的越界，
    //    不能直接把位移交给外层，否则卡片会卡在越界状态而外层页面先滚。
    final returningFromTop = pixels < min && offset < 0 && target <= max;
    final returningFromBottom = pixels > max && offset > 0 && target >= min;
    if (returningFromTop || returningFromBottom) {
      onHandoffEnd?.call();
      return offset;
    }

    // 2. 完全落在内容区里：直接 1:1 跟手。
    //    Bouncing 在贴边时会对离开边界的那一帧也做阻尼，小视口下像"第一下没动"。
    if (target >= min && target <= max) {
      onHandoffEnd?.call();
      return offset;
    }

    // 3. 跨出或已超出边界：先拆分出贴合边界所需的位移，仅把超出边界的余量交给外层。
    final double toBoundary;
    if (target < min && pixels > min) {
      toBoundary = pixels - min;
    } else if (target > max && pixels < max) {
      toBoundary = pixels - max;
    } else {
      toBoundary = 0.0;
    }
    final excess = offset - toBoundary;
    final remaining = _handoffExcess(excess);
    if (remaining == 0 || !allowOverscroll) {
      return toBoundary;
    }

    final boundaryPixels = pixels - toBoundary;
    final bounded = (boundaryPixels - remaining).clamp(
      min - maxOverscrollTop,
      max + maxOverscrollBottom,
    );
    final allowed = (boundaryPixels - bounded).abs();
    if (allowed <= 0) return toBoundary;

    // 越界方向用固定阻尼（0.35），避免 Bouncing 在边界处把第一帧阻尼归零。
    final magnitude = (remaining.abs() * 0.35).clamp(0.0, allowed);
    final overscrollDelta = remaining.isNegative ? -magnitude : magnitude;
    return toBoundary + overscrollDelta;
  }

  double _handoffExcess(double offset) {
    if (offset == 0) return 0;
    final handoff = this.handoff;
    if (handoff == null) return offset;
    final taken = handoff(offset);
    if (taken == 0) return offset;
    final remaining = offset - taken;
    if (remaining == 0 || remaining.sign != offset.sign) return 0;
    return remaining;
  }
}

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const <PointerDeviceKind>{
    PointerDeviceKind.touch,
    PointerDeviceKind.trackpad,
    PointerDeviceKind.stylus,
    PointerDeviceKind.invertedStylus,
  };

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
        // iOS 的 rubber-band：拉过头会回弹，而不是 Android 的边缘拉伸光晕
        return const BouncingScrollPhysics();
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
        return const ClampingScrollPhysics();
    }
  }

  /// 移动端越界反馈统一用「拉伸」；桌面端（Windows/Linux/macOS）鼠标滚轮或
  /// 触控板到边时不做整页拉伸变形。
  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    switch (getPlatform(context)) {
      case TargetPlatform.windows:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
        return child;
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return StretchingOverscrollIndicator(
          axisDirection: details.direction,
          child: child,
        );
    }
  }
}
