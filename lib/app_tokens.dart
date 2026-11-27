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

/// 字号阶梯。十三档，覆盖原项目 24 种字号的 99%。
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

  /// 等宽数字：数字位数会变、或要上下对齐的地方（成绩、排名、电费）。
  ///
  /// 只加在**不带省略号、不限宽**的数字文本上：等宽会让 `1` 等窄数字变宽，
  /// 在 `maxLines`/`ellipsis` 的窄容器里可能把本来放得下的数字挤成"1 2 3…"。
  /// 需要限宽的地方请不要用，或外面套 `FittedBox(fit: BoxFit.scaleDown)`。
  static const List<FontFeature> numeric = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  // -------------------------------------------------------------- 行高
  //
  // 标题类走 [lineTight] / [lineSnug] 免得顶出双倍行距；单字徽标或大号数字
  // 需要去掉额外上下行距时走 [lineSingle]。

  /// 单字徽标、大号展示数字（无额外行距）
  static const double lineSingle = 1.0;

  /// 单行标题
  static const double lineTight = 1.15;

  /// 两行以内标题
  static const double lineSnug = 1.3;

  /// 正文
  static const double lineNormal = 1.45;

  /// 长段落说明：多行说明、卡片内的补充文字
  static const double lineLoose = 1.6;

  /// **纯阅读正文**：文档正文、帖子正文、课程介绍这类一口气读下去的长文。
  ///
  /// 比 [lineLoose] 再松一档。加这一档是因为实测 `height:` 字面量里
  /// 1.7 / 1.8 正好都出现在"要连读三段以上"的地方（docx 正文、一网畅学正文、
  /// 教务课程介绍），而 1.6 读长文偏挤、1.8 又会让行间距和字号失衡。
  static const double lineReading = 1.75;
}

/// 文字样式**不在这里**：颜色必须来自 `context.palette`（浅色/深色两套），
/// 而 `static const TextStyle` 只能装编译期常量，写在这里就等于把颜色锁死成
/// 浅色一个值——之前 `AppText.cardTitleStrong` 等 7 档就是这样，深色模式下
/// 它们会把黑字压到黑底上。
///
/// 现在的写法：就地写 `TextStyle(fontSize: AppType.x, fontWeight: ..., color: p.y)`，
/// 字号/字重/行高取自下面这些 token，颜色取自 `context.palette`。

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
///
/// 两个例外：[tight]（6）与 [snug]（10）不在 4 的倍数上，但它们是**实测出来的
/// 事实标准**——`SizedBox(height:)` 全项目 16 个取值里，6 出现 28 次、10 出现
/// 36 次（仅次于 12 的 59 次）。原因很具体：标题和副标题之间 8 太散、4 太挤；
/// 卡内两段说明之间 12 会读成"换了一组"，8 又分不开。把它们立成 token，
/// 比留在 64 个调用点各写一个字面量强。
class AppSpace {
  AppSpace._();

  static const double xxs = 2;
  static const double xs = 4;

  /// 紧贴：标题 → 副标题、标签 → 值（网格外，见类注释）
  static const double tight = 6;

  static const double sm = 8;

  /// 半档：卡内段落之间（网格外，见类注释）
  static const double snug = 10;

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

/// 细滑条（滚动条）的统一参数。
///
/// 框架默认那根 8px 粗、`onSurface` 50% 的滑条贴在卡片上像一块补丁，而且在
/// 深色下会糊成一条灰带。全站的滚动条都按这一组来：3px、圆头、贴容器边、
/// 最短 24（内容再长也要够点）。
///
/// 章节面板和待办卡都用它——一处改，两处一致。
class AppScrollbar {
  AppScrollbar._();

  /// 粗细
  static const double thickness = 3;

  /// 与容器右边/上下的内缩：0 = 贴着容器边
  static const double inset = 0;

  /// 嵌在**卡片里**的滚动条上下缩进。
  ///
  /// 卡片有圆角，滑条贴着卡片顶/底边画会被圆角切掉一截（头尾看着像缺角）。
  /// 与其"做进圆角里"，不如上下各缩 [AppSpace.md]：两端留出完整圆头，而且正好
  /// 和左侧第一行/最后一行的文字对齐。
  static const double cardInset = AppSpace.md;

  /// 最短长度：内容再长也要够点（框架默认 18）
  static const double minThumbLength = 24;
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

  /// 色块的**外发光**：用课程自己的 [accent] 色向四周晕开一圈。
  ///
  /// 深色下课块本来就"发亮"——那是深底 + 亮描边形成的错觉，不是真的光。
  /// 这里把它做实：叠一层同色相的低透明度大模糊阴影，深色下像荧光、
  /// 浅色下像纸片浮起来一点点。深色给得比浅色重，因为黑底上要看见光更难。
  static List<BoxShadow> tileGlow(Color accent, {required bool dark}) =>
      <BoxShadow>[
        ...tile,
        BoxShadow(
          color: accent.withValues(alpha: dark ? 0.32 : 0.20),
          blurRadius: dark ? 14 : 9,
          spreadRadius: dark ? -1 : -2,
          offset: const Offset(0, 2),
        ),
      ];
}
