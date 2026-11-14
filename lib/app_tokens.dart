import 'package:flutter/material.dart';

import 'app_theme.dart';

/// 排版与形状的 token 层。
///
/// 颜色在 [AppColors]（`app_theme.dart`），这里只管**字号、行高、字重、圆角、
/// 间距、阴影**。页面里不要直接写 `fontSize: 11.5`、`BorderRadius.circular(13)`、
/// `EdgeInsets.all(15)`——半磅值和小数圆角是历史遗留：同一个 App 里出现
/// 10/10.5/11/11.5/12/12.5 六种"差不多大"的字，观感就是"没对齐"。
///
/// 取值依据：Apple HIG 的字号阶梯 + 4pt 间距网格。中文界面比英文更吃字号，
/// 所以正文取 14（英文 HIG 是 17），小字保留 11 一档（中文 11pt 仍可读）。

// ---------------------------------------------------------------------------
// 字号
// ---------------------------------------------------------------------------

/// 字号阶梯。九档，覆盖原项目 24 种字号的 99%。
class AppType {
  AppType._();

  /// 极小：角标、计量单位、密集表格
  static const double micro = 9;

  /// 说明文字的次一级（老代码里的 10 / 10.5）
  static const double caption2 = 10;

  /// 说明文字：副标题、时间戳、来源
  static const double caption1 = 11;

  /// 辅助正文：列表副标题、表单提示
  static const double footnote = 12;

  /// 小正文：标签、紧凑列表
  static const double subhead = 13;

  /// 正文
  static const double body = 14;

  /// 稍大的正文：卡片主信息、按钮文案
  static const double callout = 15;

  /// 小标题：卡片标题、分组标题
  static const double headline = 16;

  /// 面板标题
  static const double title3 = 18;

  /// 页面标题
  static const double title2 = 20;

  /// 大号标题（少见）
  static const double title1 = 28;

  /// 展示型数字（倒计时、成绩总分）
  static const double display = 40;

  /// 超大数字（单字级展示）
  static const double hero = 52;

  // -------------------------------------------------------------- 行高
  //
  // 只给中文正文用整数倍行高；标题类走 [_lineTight] 免得顶出双倍行距。

  /// 单行标题
  static const double lineTight = 1.15;

  /// 两行以内标题
  static const double lineSnug = 1.3;

  /// 正文
  static const double lineNormal = 1.45;

  /// 长段落说明
  static const double lineLoose = 1.6;
}

/// 常用文字样式组合。
///
/// 页面里继续手写 `TextStyle(fontSize: ..., fontWeight: ..., color: ...)`
/// 也允许，但同一语义请优先取这里的，避免十个页面写出十种"卡片标题"。
class AppText {
  AppText._();

  /// 页面级标题（AppBar 之外的大标题）
  static const TextStyle pageTitle = TextStyle(
    fontSize: AppType.title2,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: AppType.lineSnug,
  );

  /// 导航栏标题（「第 12 周」这类顶栏主标题）
  static const TextStyle navTitle = TextStyle(
    fontSize: AppType.title3,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: AppType.lineSnug,
  );

  /// 卡片标题（各卡片顶部那行「进行中的签到」「课程信息」）
  static const TextStyle cardTitleStrong = TextStyle(
    fontSize: AppType.callout,
    fontWeight: FontWeight.w700,
    color: AppColors.textPrimary,
    height: AppType.lineSnug,
  );

  /// 卡片内条目标题（课程名、待办标题、考试科目）
  static const TextStyle itemTitle = TextStyle(
    fontSize: AppType.body,
    fontWeight: FontWeight.w600,
    color: AppColors.textPrimary,
    height: AppType.lineSnug,
  );

  /// 卡片正文 / 列表主标题
  static const TextStyle body = TextStyle(
    fontSize: AppType.body,
    color: AppColors.textPrimary,
    height: AppType.lineNormal,
  );

  /// 列表副标题 / 补充信息
  static const TextStyle secondary = TextStyle(
    fontSize: AppType.footnote,
    color: AppColors.textSecondary,
    height: AppType.lineNormal,
  );

  /// 说明、提示、时间戳
  static const TextStyle caption = TextStyle(
    fontSize: AppType.caption1,
    color: AppColors.textSecondary,
    height: AppType.lineNormal,
  );
}

// ---------------------------------------------------------------------------
// 圆角
// ---------------------------------------------------------------------------

/// 圆角阶梯。原项目 16 种圆角收敛到 9 档。
class AppRadius {
  AppRadius._();

  /// 细条、进度条、分隔色带
  static const double hairline = 2;

  /// 小控件：标签、徽标、勾选框
  static const double micro = 4;

  /// chip、小按钮
  static const double xs = 6;

  /// 输入框、次级按钮
  static const double sm = 8;

  /// 列表项、菜单行
  static const double md = 10;

  /// 胶囊按钮、面板内小块
  static const double lg = 12;

  /// 卡片（最常用的一档）
  static const double card = 14;

  /// 大面板、弹层
  static const double xl = 16;

  /// 大卡片、底部弹层
  static const double xxl = 20;

  /// 全圆（头像、胶囊）
  static const double pill = 999;
}

// ---------------------------------------------------------------------------
// 间距
// ---------------------------------------------------------------------------

/// 4pt 网格。页面留白优先用这里，别写 15、18、22 这种。
class AppSpace {
  AppSpace._();

  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// 页面左右安全留白
  static const double pageH = 16;

  /// 页面基础内边距
  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: pageH);

  /// 列表页的标准内容内边距：左右 16、上 12、下 24。
  ///
  /// 迁移前有 7 处各写一遍 `EdgeInsets.fromLTRB(16, 12, 16, 24)`，另有
  /// `(16, 0, 16, 8)`、`(20, 14, 16, 8)` 等十来种组合——同样是"列表页留白"，
  /// 首行到标题栏的距离在不同页面差 8pt。新代码用这一档，特例再显式写。
  static const EdgeInsets listInsets = EdgeInsets.fromLTRB(
    pageH,
    md,
    pageH,
    xxl,
  );
}

// ---------------------------------------------------------------------------
// 阴影
// ---------------------------------------------------------------------------

/// 阴影只留两级：浮层（菜单、下拉面板）与色块（课表格子、教室卡）。
///
/// 卡片一律「白底 + 页面灰底」区分层次，不加投影——iOS 的 grouped list
/// 也是这个路子。真需要浮起来时用 [overlay]，别新开一档。
class AppShadow {
  AppShadow._();

  /// 浮层：菜单、下拉面板
  static const List<BoxShadow> overlay = <BoxShadow>[
    BoxShadow(color: Color(0x14000000), blurRadius: 16, offset: Offset(0, 6)),
  ];

  /// 色块：课表格子、教室卡这类"贴在网格/列表上的小块"。
  ///
  /// 之前课表用 `0x08` + blur 2、教室卡用 `0x06` + blur 4，两处各写一遍；
  /// 这一档取中间值，色块边缘的提亮程度就一致了。
  static const List<BoxShadow> tile = <BoxShadow>[
    BoxShadow(color: Color(0x08000000), blurRadius: 3, offset: Offset(0, 1)),
  ];
}
