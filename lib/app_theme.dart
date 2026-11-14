import 'package:flutter/material.dart';

import 'app_tokens.dart';
import 'widgets/app_motion.dart';

/// 上理红白配色。主色为占位的绛红，后续按校徽实际取色微调。
///
/// ## 谁是颜色的唯一真值
///
/// **这里是**。页面代码一律直接取 `AppColors.xxx`，不要为了"尊重主题"改写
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
/// 当前没有，也**不要**用"把静态常量改成 Theme 读取"的方式做。`AppColors`
/// 是编译期常量，真要支持深色，正确路线是把它变成一份 `ThemeExtension`
/// （例如 `AppPalette`）并提供 light/dark 两份实例，页面照旧写
/// `AppColors.x` → 改成 `context.palette.x`。那是独立一轮工程，不要和
/// 日常改样式混在一起做。
class AppColors {
  static const Color usstRed = Color(0xFFA31C1C);
  static const Color bg = Color(0xFFF6F6F8);
  static const Color card = Colors.white;
  static const Color textPrimary = Color(0xFF1A1A1A);
  static const Color textSecondary = Color(0xFF8A8A8E);
  static const Color border = Color(0xFFE5E7EB);
  static const Color redTint = Color(0x1FA31C1C); // 12% 红，用于标签底 / 选中态

  // ---------------------------------------------------------------------------
  // 语义色板
  //
  // 页面里原本直接写 `Color(0xFFF3F4F6)` 这类 Tailwind 色值，全项目 493 处、
  // 227 种。这里把**高频且有明确语义**的收成 token；一次性调色板
  // （`today/models/course_theme.dart` 的 16 套课程色）保持原样不动，
  // 它们是数据不是主题。
  // ---------------------------------------------------------------------------

  /// 中性面：浅灰底（列表项、未选中 chip）
  static const Color surfaceMuted = Color(0xFFF3F4F6);

  /// 中性面：更浅的卡片/分组底
  static const Color surfaceSubtle = Color(0xFFF9FAFB);
  static const Color surfaceFaint = Color(0xFFFAFAFA);

  /// 分隔线（比 [border] 更淡）
  static const Color divider = Color(0xFFEDEDED);

  /// 边框：比 [border] 深一档
  static const Color borderStrong = Color(0xFFD1D5DB);

  /// 三级文字（占位、弱提示）
  static const Color textMuted = Color(0xFF9CA3AF);

  /// 成功（已完成 / 已提交 / 通过）
  static const Color success = Color(0xFF2E8B57);
  static const Color successText = Color(0xFF15803D);
  static const Color successBg = Color(0xFFDCFCE7);
  static const Color successBorder = Color(0xFFB7EB8F);
  static const Color successFaint = Color(0xFFF0FDF4);
  static const Color successBorderSoft = Color(0xFFBBF7D0);

  /// 警告（须审核 / 即将截止 / 暂离）
  static const Color warning = Color(0xFFD97706);
  static const Color warningText = Color(0xFF92400E);
  static const Color warningBg = Color(0xFFFEF3C7);
  static const Color warningFaint = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFDE68A);

  /// 危险 / 错误 / 欠费 / 已截止
  static const Color danger = Color(0xFFDC2626);
  static const Color dangerBg = Color(0xFFFEE2E2);
  static const Color dangerBorder = Color(0xFFFECACA);

  /// 信息 / 中性强调（非上理红的入口色）
  static const Color info = Color(0xFF3B5BDB);
  static const Color infoBg = Color(0xFFEFF5FF);

  /// 主色浅底：选中态背景
  static const Color redTintBg = Color(0xFFFEF2F2);

  /// 淡红洗色：课表「今天这一列」「当前节次」「周次面板选中项」的底色。
  /// 比 [redTint]（12% 红叠加）更浅一档，用在需要整块铺的地方。
  static const Color redWash = Color(0xFFFFF1F0);

  // ---------------------------------------------------------------------------
  // 系统灰与遮罩
  //
  // 这三档灰原本散在页面里（`Color(0xFF8E8E93)`、`Color(0xFF767680)`、
  // `Color(0xFF3C3C43)`），都是 iOS 的系统灰：填充底、label、次要图标。
  // 它们跟 [textSecondary] / [surfaceMuted] 不是一回事——前者半透明叠加，
  // 后者是实色，混用会让同一屏幕出现两种"灰"。
  // ---------------------------------------------------------------------------

  /// iOS systemFill：搜索框、分段控件轨道这类半透明填充底（常配 alpha 用）
  static const Color fill = Color(0xFF767680);

  /// iOS label：需要压暗的次要文字/描边（常配 alpha 用）
  static const Color label = Color(0xFF3C3C43);

  /// 次要图标、占位符号（比 [textSecondary] 略冷）
  static const Color iconMuted = Color(0xFF8E8E93);

  /// 弹层遮罩：黑 20%，与 `app_overlays.dart` 同一档
  static const Color scrim = Color(0x33000000);

  /// 按压/高亮叠加：黑 8%，与主题 `highlightColor` 同一档
  static const Color pressOverlay = Color(0x14000000);

  /// 星级标记（「教务识别到的学院」这类强调项）：比 warning 更暖的金
  static const Color star = Color(0xFFE0A030);

  /// 通知 / 资讯类型 → 强调色。
  ///
  /// 首页筛选条与搜索结果页的类型标签共用这一份：之前两处各抄了一遍
  /// 8~10 项的同值 Map，改一处就会两处不一致（首页还多「党群」一项）。
  /// 这类"类型色"属于主题，不是数据，所以放在这里而不是 data/。
  static const Map<String, Color> noticeKind = <String, Color>{
    '竞赛': Color(0xFFE53935),
    '教学': Color(0xFF1E88E5),
    '通知': Color(0xFFF29D38),
    '讲座': Color(0xFF7E57C2),
    '学工': Color(0xFF26A69A),
    '就业': Color(0xFF43A047),
    '科研': Color(0xFF3949AB),
    '招生': Color(0xFF00ACC1),
    '新闻': textSecondary,
    '党群': textMuted,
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
///   4. 全部颜色在白底上对比度 ≥ 4.4:1，任何字号都能当文字色直接用。
///
/// 档位不再在界面上显示文字标签（用户只需要"绩点数字 + 颜色"），
/// [label] 仅用于无障碍语义。
enum GradeTier {
  g45('4.5', Color(0xFF7E5715)),
  g40('4.0', Color(0xFF9C6E1B)),
  g35('3.5', Color(0xFF4F7F3C)),
  g30('3.0', Color(0xFF2F7A55)),
  g25('2.5', Color(0xFF2C7480)),
  g20('2.0', Color(0xFF3C6B9E)),
  g15('1.5', Color(0xFF4A5478)),
  g10('1.0', Color(0xFF6E767D)),

  /// 不及格（绩点 0）
  g00('0', Color(0xFF96564F)),

  /// 没有绩点数据
  unknown('--', Color(0xFF6F7378));

  const GradeTier(this.label, this.color);

  /// 档位名（仅无障碍语义，界面不展示）
  final String label;

  final Color color;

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

  static Color color(double? gpa) => GradeTier.of(gpa).color;
}

class AppTheme {
  /// 滚动物理：Apple 平台与 Android 都走 iOS 的 rubber-band 回弹，
  /// 桌面（Windows / Linux）保留各自的默认物理——鼠标滚轮下回弹很怪。
  static ScrollBehavior scrollBehavior() => const _AppScrollBehavior();

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(seedColor: AppColors.usstRed)
        .copyWith(primary: AppColors.usstRed);

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: AppColors.bg,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        centerTitle: false,
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: AppColors.redTint,
      ),
      // 默认文字阶梯：页面里绝大多数文字都显式取 AppType，但框架自带的
      // 那些（ListTile 标题/副标题之外的、Tooltip、SnackBar、日期选择器等）
      // 吃的是 textTheme。之前完全没设，于是 M3 的 16/12 和全站的 15/14/11
      // 混在一起。这里把最常用的几档对齐到 AppType/AppText。
      textTheme: const TextTheme(
        bodyLarge: AppText.body,
        bodyMedium: AppText.body,
        bodySmall: TextStyle(
          fontSize: AppType.footnote,
          color: AppColors.textSecondary,
          height: AppType.lineNormal,
        ),
        titleMedium: TextStyle(
          fontSize: AppType.callout,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: AppType.lineSnug,
        ),
        titleSmall: TextStyle(
          fontSize: AppType.subhead,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
          height: AppType.lineSnug,
        ),
        labelLarge: TextStyle(
          fontSize: AppType.callout,
          fontWeight: FontWeight.w600,
        ),
      ),
      // 列表行：M3 默认标题 16/w500、副标题 14，和全站的 14 / 11 不是一档，
      // 所以同一个屏幕上 ListTile 行总比自绘行"大一码"。
      listTileTheme: const ListTileThemeData(
        titleTextStyle: TextStyle(
          fontSize: AppType.body,
          fontWeight: FontWeight.w400,
          color: AppColors.textPrimary,
          height: AppType.lineSnug,
        ),
        subtitleTextStyle: TextStyle(
          fontSize: AppType.caption1,
          color: AppColors.textSecondary,
          height: AppType.lineNormal,
        ),
        iconColor: AppColors.textSecondary,
      ),
      // 四个页面用 TabBar：M3 默认字重/选中色来自 colorScheme，这里写死，
      // 免得换 seed 色时标签跟着变色。
      tabBarTheme: const TabBarThemeData(
        labelColor: AppColors.usstRed,
        unselectedLabelColor: AppColors.textSecondary,
        indicatorColor: AppColors.usstRed,
        dividerColor: Colors.transparent,
        labelStyle: TextStyle(
          fontSize: AppType.subhead,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelStyle: TextStyle(fontSize: AppType.subhead),
      ),
      // 光标与选中底色：之前只有 filter_panel 一处手写 cursorColor。
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: AppColors.usstRed,
        selectionColor: AppColors.usstRed.withValues(alpha: 0.24),
        selectionHandleColor: AppColors.usstRed,
      ),
      // 输入框只统一提示文字与光标，**不设边框**：20 处 TextField 大多自带
      // InputDecoration（无边框的搜索框、填底的登录框），加全局 outline 会把
      // 它们变成"框住"的样子，属于改设计而不是统一。
      inputDecorationTheme: const InputDecorationTheme(
        hintStyle: TextStyle(
          fontSize: AppType.body,
          color: AppColors.textMuted,
        ),
        isDense: true,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
      ),
      // 日期选择器：M3 默认头部是浅色 primaryContainer，和全站的红色头图不一致
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: Colors.white,
        headerBackgroundColor: AppColors.usstRed,
        headerForegroundColor: Colors.white,
      ),
      // 兜底：任何没走 AppAlertDialog 的 Dialog / bottom sheet 也不该有阴影
      // 和 Material 大圆角。
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.xxl),
          ),
        ),
      ),
      // 兜底：正常情况下提示走 AppToast；万一有裸 SnackBar，也长成同一个胶囊。
      snackBarTheme: SnackBarThemeData(
        backgroundColor: const Color(0xF01C1C1E),
        contentTextStyle: const TextStyle(
          fontSize: AppType.subhead,
          color: Colors.white,
          height: AppType.lineSnug,
        ),
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
      ),
      // 按压反馈向 iOS 看齐：按下去整块变暗，而不是 Android 的水波纹/火花。
      // Material 3 的按钮走 overlayColor 状态层，不受这里影响，仍有反馈；
      // 受影响的是 InkWell / ListTile 这类「点整行」的地方。
      splashFactory: NoSplash.splashFactory,
      highlightColor: const Color(0x14000000),
      // 按钮向 iOS 看齐：扁平方角胶囊，不要 Material 的阴影与波浪。
      // 之前 FilledButton/ElevatedButton 带 elevation，浮在页面上像"贴纸"。
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.usstRed,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(
            fontSize: AppType.callout,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.usstRed,
          foregroundColor: Colors.white,
          elevation: 0,
          shadowColor: Colors.transparent,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(
            fontSize: AppType.callout,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.usstRed,
          side: const BorderSide(color: AppColors.border),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
          textStyle: const TextStyle(fontSize: AppType.callout),
        ),
      ),
      // 开关向 iOS 看齐：去掉 M3 的描边，纯色胶囊 + 白色圆点
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) => Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? AppColors.usstRed
              : AppColors.surfaceMuted,
        ),
        trackOutlineColor: WidgetStateProperty.all(Colors.transparent),
        overlayColor: WidgetStateProperty.all(Colors.transparent),
      ),
      // 滑杆向 iOS 看齐：细轨道 + 白色小圆点
      sliderTheme: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: AppColors.usstRed,
        inactiveTrackColor: AppColors.surfaceMuted,
        thumbColor: Colors.white,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 1,
          pressedElevation: 2,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 18),
        overlayColor: AppColors.usstRed.withValues(alpha: 0.12),
        activeTickMarkColor: Colors.transparent,
        inactiveTickMarkColor: Colors.transparent,
        showValueIndicator: ShowValueIndicator.onDrag,
        valueIndicatorColor: AppColors.textPrimary,
        valueIndicatorTextStyle: const TextStyle(
          fontSize: AppType.caption1,
          color: Colors.white,
        ),
      ),
      // 选项 chip 全局统一：之前 5 处 ChoiceChip 各自 inline 重写
      // selectedColor / backgroundColor / shape / padding，同一套"可选项"
      // 在不同页面宽度、圆角、选中色都不一样；M3 的选中动画也因此各走各的。
      //
      // 选中态的文字颜色用 WidgetStateColor：`WidgetStateColor` 本身是
      // `Color` 的子类，所以能直接塞进 TextStyle.color，由框架按 selected
      // 状态解析——调用点就不用再写 `color: isSel ? Colors.white : ...`。
      chipTheme: ChipThemeData(
        backgroundColor: AppColors.surfaceMuted,
        selectedColor: AppColors.usstRed,
        disabledColor: AppColors.surfaceMuted,
        showCheckmark: false,
        checkmarkColor: Colors.transparent,
        side: BorderSide.none,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xxs,
        ),
        labelStyle: TextStyle(
          fontSize: AppType.caption1,
          fontWeight: FontWeight.w500,
          color: WidgetStateColor.resolveWith(
            (states) => states.contains(WidgetState.selected)
                ? Colors.white
                : AppColors.textPrimary,
          ),
        ),
      ),
      // 分隔线：全项目 25 处 Divider，其中 14 处是裸 `Divider()`（默认 1px、
      // 颜色取 M3 outlineVariant），和别处手写的 0.6px + AppColors.divider
      // 不是一条线。这里只统一颜色与粗细，**不动 space/height**，避免改变布局。
      dividerTheme: const DividerThemeData(
        color: AppColors.divider,
        thickness: 0.6,
      ),
      // 全局页面转场：iOS 那套（新页整屏右滑入、下页左退 1/3、顶部投影）。
      // 调用点（MaterialPageRoute）不用改。
      //
      // 所有平台都列上：iOS / macOS 原本就由框架给 Cupertino 转场，这里换成
      // 同一个实现的包装，只为多一道「系统移除动画 → 直接切页」的门控；
      // 桌面端也因此和手机端一致，不再各走各的（Windows 默认是 Zoom 缩放）。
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

/// 列表统一物理：iOS 回弹 + 内容不满一屏也能下拉刷新。
///
/// 页面里原本写 `AlwaysScrollableScrollPhysics()`（clamping），它会直接顶掉
/// 全局的 `BouncingScrollPhysics`——于是「全站开了回弹，可这几页拉起来是硬的」。
/// 下拉刷新组件靠越界量画圆环，没有回弹时手感明显发木，所以两者必须一起换。
const ScrollPhysics kAppListPhysics = BouncingScrollPhysics(
  parent: AlwaysScrollableScrollPhysics(),
);

class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    switch (getPlatform(context)) {
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
        // iOS 的 rubber-band：拉过头会回弹，而不是 Android 的边缘拉伸光晕
        return const BouncingScrollPhysics();
      case TargetPlatform.windows:
      case TargetPlatform.linux:
        return super.getScrollPhysics(context);
    }
  }
}
