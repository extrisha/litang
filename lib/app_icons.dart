import 'package:phosphor_icons/phosphor_icons.dart';

export 'package:phosphor_icons/phosphor_icons.dart'
    show PhosphorIconsFill, PhosphorIconsRegular;

/// 客户端图标尺寸阶梯（见 `DESIGN.md` §8.1）。
///
/// 全端统一使用 Phosphor Icons：
///   * 常规状态：`PhosphorIconsRegular.*`
///   * 选中 / 实心强调态：`PhosphorIconsFill.*`
class AppIconSize {
  AppIconSize._();

  /// 行内微标、胶囊内小图标
  static const double micro = 14;

  /// 辅助说明、按钮前置图标、提示块图标
  static const double sm = 16;

  /// 行尾箭头、中等操作控件图标
  static const double md = 18;

  /// 列表行前图标（`AppTile`）、顶栏图标按钮
  static const double lg = 20;

  /// 底部导航栏与主导航图标
  static const double nav = 24;
}

/// 高频通用语义图标快捷入口，保证全站箭头、关闭、搜索、勾选等符号绝对一致。
class AppIcons {
  AppIcons._();

  static const chevronRight = PhosphorIconsRegular.caretRight;
  static const chevronLeft = PhosphorIconsRegular.caretLeft;
  static const chevronDown = PhosphorIconsRegular.caretDown;
  static const close = PhosphorIconsRegular.x;
  static const clearFill = PhosphorIconsFill.xCircle;
  static const search = PhosphorIconsRegular.magnifyingGlass;
  static const check = PhosphorIconsRegular.check;
  static const starFill = PhosphorIconsFill.star;
  static const star = PhosphorIconsRegular.star;
  static const refresh = PhosphorIconsRegular.arrowClockwise;
}
