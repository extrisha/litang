import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_chevron.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_scroll_list.dart';
import 'app_scroll_to_top.dart';
import 'app_surfaces.dart';

/// 课程详情里的「折叠分区」：单元 / 模块 → 章节 / 内容行。
///
/// 之前学习通和一网畅学各写一套：学习通是「序号方块 + 标题 + N 个章节」的
/// `ExpansionTile`，一网畅学是「标题 + N 项内容」的 `ExpansionTile`，单个内容的
/// 模块还走了另一条"整卡当一行"的路子——同样一件事（把课程切成若干段、每段
/// 能展开）在两个页面是三种长相，行也没有按压反馈。
///
/// 现在只有这一份：序号方块 + `AppChevronFlip` + `AppDisclosureRow`，白底/圆角
/// 由 [AppDisclosureList] 的面板统一给（分区自己不再是卡片——一整块面板才装得下
/// 那根滑条）。两个页面只负责把数据喂进来。
///
/// 动效按 [AppMotion.disclosure] 走（和箭头同一档、两个方向对称）：面板原来用
/// `quick` + easeOut，正向播是"一下就开"、反向回放却是"慢半拍"，同一次点击
/// 展开明显比收回快。
class AppDisclosureSection extends StatefulWidget {
  const AppDisclosureSection({
    super.key,
    required this.index,
    required this.title,
    required this.children,
    this.countLabel,
  });

  /// 序号（从 1 开始）。学习通的单元序号、一网畅学的模块序号都取它
  final int index;

  final String title;

  /// 展开后铺的行（通常是一串 [AppDisclosureRow]），行间自动插内缩细线
  final List<Widget> children;

  /// 标题右侧的计数（「3 个章节」）
  final String? countLabel;

  /// 序号方块边长：跟着字号缩放，大字号下不裁字（写死 28 会在 2x 字号裁掉数字）
  static double badgeSize(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(28);

  /// 行内容左缩进 = 卡片 16 + 序号方块 + 16，和分区标题对齐
  static double rowIndent(BuildContext context) =>
      AppSpace.lg + badgeSize(context) + AppSpace.lg;

  @override
  State<AppDisclosureSection> createState() => _AppDisclosureSectionState();
}

class _AppDisclosureSectionState extends State<AppDisclosureSection>
    with SingleTickerProviderStateMixin {
  bool _open = false;

  /// 行是否在树上。收起且动画播完之后摘掉——几十行目录在收起态不该白布局一遍
  /// （`shrinkWrap` 的面板会把每个分区都量一遍）。
  bool _rowsBuilt = false;

  /// 展开进度（0 = 收起，1 = 全展开）。两个方向的时长都是 arrowFlip：
  /// 收起和展开必须一样快，否则同一颗箭头/同一块面板会有两种手感。
  late final AnimationController _panel = AnimationController(
    vsync: this,
    duration: AppMotion.arrowFlip,
    reverseDuration: AppMotion.arrowFlip,
    value: 0,
  );

  /// 高度和透明度共用这条曲线。取 easeInOut：它对"反向播放"是对称的，
  /// 而 easeOut 反过来播就是"先不动、后落下"，那正是"收回比展开慢"的来源。
  late final CurvedAnimation _progress = CurvedAnimation(
    parent: _panel,
    curve: AppMotion.arrowFlipCurve,
    reverseCurve: AppMotion.arrowFlipCurve,
  );

  @override
  void initState() {
    super.initState();
    _panel.addStatusListener(_onPanelStatus);
  }

  void _onPanelStatus(AnimationStatus status) {
    // 收起动画播完 → 把行摘掉（此时高度已经是 0，摘掉看不出来）
    if (status == AnimationStatus.dismissed && !_open && _rowsBuilt) {
      setState(() => _rowsBuilt = false);
    }
  }

  @override
  void dispose() {
    _panel.removeStatusListener(_onPanelStatus);
    _progress.dispose();
    _panel.dispose();
    super.dispose();
  }

  void _toggle() {
    final next = !_open;
    setState(() {
      _open = next;
      if (next) _rowsBuilt = true;
    });
    if (AppMotion.reduce(context)) {
      // 系统开了「移除动画」：一帧到终态
      _panel.value = next ? 1 : 0;
    } else if (next) {
      _panel.forward();
    } else {
      _panel.reverse();
    }
  }

  Widget _badge(AppPalette p, double side) {
    return Container(
      width: side,
      height: side,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: p.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        '${widget.index}',
        style: TextStyle(
          fontSize: AppType.caption1,
          fontWeight: FontWeight.w600,
          color: p.textSecondary,
        ),
      ),
    );
  }

  /// 分区里的行 + 行间细线（细线从标题文字那条线开始，不切到序号块）
  List<Widget> _rows(BuildContext context) {
    final indent = AppDisclosureSection.rowIndent(context);
    return <Widget>[
      for (var i = 0; i < widget.children.length; i++) ...<Widget>[
        if (i > 0) AppInsetDivider(indent: indent),
        widget.children[i],
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final side = AppDisclosureSection.badgeSize(context);
    // 展开/收起的节奏从 AppMotion.disclosure 取（两个方向同长、对称曲线），
    // 系统开了「移除动画」时自动退化成 0ms
    final style = AppMotion.disclosure(context);
    final duration = style.duration ?? AppMotion.arrowFlip;
    final reverseDuration = style.reverseDuration ?? duration;
    if (_panel.duration != duration ||
        _panel.reverseDuration != reverseDuration) {
      _panel.duration = duration;
      _panel.reverseDuration = reverseDuration;
    }

    // 分区本身**不再是卡片**：外面那层白底 + 圆角由 [AppDisclosureList] 的面板
    // 提供（一整块面板才装得下滑条，见那个类的注释）。这里只画"标题行 + 行"。
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 整条标题行是热区（和章节行一样有按压反馈）。箭头只是它的状态显示，
        // 不是第二个按钮——一屏里两个能点的地方点哪个都一样，就别做两个热区。
        AppPressable(
          onTap: _toggle,
          tooltip: _open ? '收起「${widget.title}」' : '展开「${widget.title}」',
          // 默认 longPress 会抢走点击：长按松手才展开，和点一下不是同一个时机
          tooltipTriggerMode: TooltipTriggerMode.manual,
          builder: (context, pressed) => PressScaleContent(
            pressed: pressed,
            child: Padding(
              // 分区标题行也松一点：章节行加高之后，标题挤在 8 里会显得"两套节奏"
              padding: const EdgeInsets.fromLTRB(
                AppSpace.lg,
                AppSpace.snug,
                AppSpace.md,
                AppSpace.snug,
              ),
              child: Row(
                children: <Widget>[
                  _badge(p, side),
                  const SizedBox(width: AppSpace.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          widget.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppType.body,
                            fontWeight: FontWeight.w600,
                            height: AppType.lineSnug,
                          ),
                        ),
                        if (widget.countLabel != null)
                          Text(
                            widget.countLabel!,
                            style: TextStyle(
                              fontSize: AppType.caption2,
                              color: p.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  AppChevronFlip(open: _open, size: 20, color: p.textSecondary),
                ],
              ),
            ),
          ),
        ),
        // 行只在"展开中 / 已展开 / 正在收起"时构建（[_rowsBuilt]），收起之后
        // 整段从树上摘掉：`shrinkWrap` 的面板会把每个分区都量一遍，几十行目录
        // 在收起态不该被布局。
        //
        // 展开时靠 [SizeTransition] 从 0 开始长；收起时它先裁到 0 高度，动画播完
        // 再摘掉——所以看不出"突然消失"。语义树一起关掉，免得读屏把收起的内容
        // 挨个念出来。
        if (_rowsBuilt)
          IgnorePointer(
            ignoring: !_open,
            child: ExcludeSemantics(
              excluding: !_open,
              child: SizeTransition(
                sizeFactor: _progress,
                alignment: Alignment.topCenter,
                child: FadeTransition(
                  opacity: _progress,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _rows(context),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// 分区里的一行：`序号 + 标题 + 行尾元信息 + 箭头`，整行可点、按下有反馈。
///
/// 学习通给 [number]（`1.1`）+ [statusIcon]（学完 / 未学完），一网畅学给
/// [meta]（资料 / 视频 / 页面）——同一行结构，两个平台各自的元信息落在同一格。
class AppDisclosureRow extends StatelessWidget {
  const AppDisclosureRow({
    super.key,
    required this.title,
    this.number,
    this.subtitle,
    this.meta,
    this.statusIcon,
    this.onTap,
  });

  final String title;

  /// 章节序号；没有就传 null（不占位）
  final String? number;

  /// 副标题：描述，或者（没有描述时）附件名。最多两行，没有就不占位。
  final String? subtitle;

  /// 行尾小标签（内容类型）
  final String? meta;

  /// 行尾状态图标（已学完 / 未学完）
  final Widget? statusIcon;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final number = this.number;
    final subtitle = this.subtitle;
    final meta = this.meta;
    final statusIcon = this.statusIcon;
    final hasSubtitle = subtitle != null && subtitle.isNotEmpty;
    return AppPressable(
      onTap: onTap,
      builder: (context, pressed) => PressScaleContent(
        pressed: pressed,
        child: Padding(
          // 行高比"一个字 + 内边距"要松一点：章节一多，贴着排的一行行看着像表格。
          // 内容区保底 30（约一行标题）→ 单行行高 54、带副标题约 60，一屏少两三行，
          // 但每行都点得准、扫得清。
          padding: EdgeInsets.fromLTRB(
            AppDisclosureSection.rowIndent(context),
            AppSpace.md,
            AppSpace.md,
            AppSpace.md,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: AppSpace.xl + AppSpace.snug,
            ),
            child: Row(
              children: <Widget>[
                if (number != null && number.isNotEmpty) ...<Widget>[
                  Text(
                    number,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                ],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: AppType.subhead),
                      ),
                      if (hasSubtitle) ...<Widget>[
                        const SizedBox(height: AppSpace.xxs),
                        Text(
                          subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            height: AppType.lineNormal,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (meta != null) ...<Widget>[
                  const SizedBox(width: AppSpace.sm),
                  AppTag(meta, color: p.info, dense: true),
                ],
                if (statusIcon != null) ...<Widget>[
                  const SizedBox(width: AppSpace.sm),
                  statusIcon,
                ],
                const SizedBox(width: AppSpace.xs),
                Icon(Icons.chevron_right, size: 16, color: p.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 章节目录：**一整块圆角面板**（不是一叠卡片）。
///
/// 这是"滑条和卡片的关系"决定的，不是审美：
///
///   * 列表得是一块**有界的白底 + 圆角 + 裁剪**的面板，滑条才有个"里面"可待；
///     一叠卡片中间的缝隙和页面底色会让滑条无家可归（只能飘在最外层视口上，
///     于是上端超出第一张卡、下端拖到页面底部）；
///   * 面板 `clipBehavior: Clip.antiAlias`：圆角会把滑条的两端**裁掉**，
///     于是"嵌进去"而不是"放上去"——滑条头尾永远出不了卡片；
///   * 面板**自己不设内边距**、列表 `padding` 也是 0：滑条贴着卡片最右端，
///     面板的内框就是滚动视口，滑条长度才等于视口在全内容里的占比。
///
/// 滑条长度是框架按比例算的（`ScrollbarPainter`）：
///
/// ```
/// thumb = 轨道长 × 视口高 ÷ 内容总高      （不小于 ScrollbarThemeData.minThumbLength）
/// ```
///
/// 所以"标准算法"的前提只有一条：**轨道 == 卡片内框**。上面的三件事就是为它服务的。
/// 内容装得下（`maxScrollExtent == 0`）时桌面端不画滑条。
class AppDisclosureList extends StatefulWidget {
  const AppDisclosureList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.scrollToTop = false,
  });

  final int itemCount;

  final Widget Function(BuildContext context, int index) itemBuilder;

  final bool scrollToTop;

  /// 面板的四边留白（页面底色上那圈缝）
  static const EdgeInsets pageInsets = EdgeInsets.fromLTRB(
    AppSpace.md,
    AppSpace.md,
    AppSpace.md,
    AppSpace.xl,
  );

  @override
  State<AppDisclosureList> createState() => _AppDisclosureListState();
}

class _AppDisclosureListState extends State<AppDisclosureList> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final content = Padding(
      padding: AppDisclosureList.pageInsets,
      child: Align(
        // TabBarView 给子页的是**紧约束**（整屏高），不套一层 Align 的话下面那个
        // Material 会被拉满一屏——`shrinkWrap` 白写，章节少的课就是"一整块白纸 +
        // 没有滑条"。Align 只把约束放松给子级，自己仍占满整屏，子级落在顶部。
        alignment: Alignment.topCenter,
        child: Material(
          color: p.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          clipBehavior: Clip.antiAlias,
          // 滚动壳就是全站那一个（`AppScrollList`）：
          //   * `shrinkWrap`：章节少的课收缩到内容高，展开/收起时跟着长/缩；
          //   * `barInset`：滑条上下各缩 12，头尾不被圆角切掉、和首尾行文字对齐；
          //   * `separator`：分区之间一条通栏细线。
          child: AppScrollList(
            controller: _controller,
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            barInset: AppScrollbar.cardInset,
            separator: AppInsetDivider(
              indent: 0,
              height: AppSpace.md,
              color: p.borderStrong,
            ),
            itemCount: widget.itemCount,
            itemBuilder: widget.itemBuilder,
          ),
        ),
      ),
    );
    if (!widget.scrollToTop) return content;
    return AppScrollToTop(controller: _controller, child: content);
  }
}
