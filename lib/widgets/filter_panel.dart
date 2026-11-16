import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import '../app_palette.dart';

/// 下拉面板里的一行。
class FilterOption {
  const FilterOption({
    required this.value,
    required this.label,
    this.selected = false,
    this.starred = false,
    this.secondary,
  });

  final String value;
  final String label;
  final bool selected;

  /// 行尾打一颗星：用于「教务识别到的学院」这类需要强调的项
  final bool starred;

  /// 第二段小字（caption1、次要色）。
  ///
  /// 给「第1-2节 · 08:00-09:25」这种"名字很短、附注很长"的选项用：附注单独
  /// 一行缩小显示，主标题就不会被省略号切掉（一行放不下时只能砍附注）。
  final String? secondary;
}

/// 下拉面板默认露出几行。
///
/// 统一规则（别再让各页面各传 4 / 6 / 8）：
///   * 选项数 **≤ 这个数** → 面板高度正好等于内容，底部不留空；
///   * 选项数 **> 这个数** → 固定这个高度，右侧常显滚动条。
///
/// 6 行的取值：44px 行高下是 272px，在列表页上不至于盖掉半个屏幕；
/// 而「学院」「周次」这类几十项的列表本来就需要滚动，多露两行没有收益。
const int kFilterPanelRows = 6;

/// 锚在某个按钮下方的固定高度面板（iOS 的 menu / popover 观感）。
///
/// 不用 `showMenu`：Material 那个会按剩余空间自动上翻、50 多项时压成惯性
/// 滚动且没有滚动条。这里自己算位置、常显滚动条、带淡入缩放。
///
/// 返回选中的 `value`；点面板外面或无匹配时为 null。
Future<String?> showFilterPanel({
  required BuildContext context,
  required GlobalKey anchorKey,
  required List<FilterOption> items,
  bool searchable = false,
  String searchHint = '搜索',
  String emptyText = '没有匹配的项',
  int maxRows = kFilterPanelRows,
  double minWidth = 88,
  // 紧凑档：行高 38/48、字号小一档。给"选项少但字多"的面板用（空间预约的
  // 场馆/人数），5 项面板能矮掉 70px，不至于糊住半个列表。
  bool dense = false,
  double initialScrollOffset = 0,
  ValueChanged<OverlayEntry>? onEntryCreated,
}) {
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox?;
  if (box == null || overlay == null) return Future<String?>.value();

  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  final size = box.size;
  final screenHeight = overlay.size.height;
  final screenWidth = overlay.size.width;
  const margin = 12.0;
  const gap = 6.0;
  // 行高估算必须和实际相符：
  //   * 行本身是 `minHeight 44 / 38`，两行文字（主 + 副）在 1x 下仍是 44，
  //     旧公式按 54 估，于是 5 项面板底部会空出 50px——看着就是"展开栏过长"；
  //   * 大字号下两行会撑破 44，所以按 textScaler 等比放大估算。
  final textScale = MediaQuery.textScalerOf(context).scale(1);
  final rowHeight = (dense ? 38.0 : 44.0) * (textScale < 1 ? 1 : textScale);
  const vPadding = 8.0;
  final searchHeight = searchable ? 42.0 : 0.0;

  // 高度：按内容算，超过 maxRows 行就截断并滚动
  final contentHeight = items.length * rowHeight + vPadding + searchHeight;
  final cappedHeight = maxRows * rowHeight + vPadding + searchHeight;
  final availableHeight =
      screenHeight - topLeft.dy - size.height - gap - margin;
  // 内容比上限高才滚动：不滚动时右侧不该挂一条滑条（原来常显，
  // 三五项的面板旁边竖一根没有意义的轨道）
  final scrollable = contentHeight > cappedHeight + 0.5;
  final double height = math
      .min(contentHeight, cappedHeight)
      .clamp(88.0, math.max(88.0, availableHeight))
      .toDouble();

  // 宽度：先跟锚点按钮同宽（点哪个按钮，面板就和哪个按钮一样宽），
  // 但不超过 [minWidth]——「第3周」这种三四个字的锚点下面挂 20 行周次，
  // 面板太窄会把「（本周）」挤掉。
  final double width = math
      .max(size.width, minWidth)
      .clamp(88.0, screenWidth - margin * 2)
      .toDouble();

  final completer = Completer<String?>();
  // 走 AppMotion 的唯一入口（只依赖"动画开关"这一个字段）
  final reduceMotion = AppMotion.reduce(context);

  /// 退场：淡出 + 轻微回缩（iOS 的菜单是淡出，不是「啪」地消失）。
  ///
  /// 值立即回传给调用方，动画只是视觉效果——等 200ms 再 resolve future 会让
  /// 「选完立刻跳转」的交互明显发钝。
  final closing = ValueNotifier<bool>(false);
  late OverlayEntry entry;
  var removed = false;

  void close(String? value) {
    if (!completer.isCompleted) completer.complete(value);
    if (removed) return;
    removed = true;
    if (reduceMotion) {
      if (entry.mounted) entry.remove();
      return;
    }
    closing.value = true;
    Future<void>.delayed(AppMotion.quick).then((_) {
      if (entry.mounted) entry.remove();
    });
  }

  entry = OverlayEntry(
    builder: (overlayContext) => ValueListenableBuilder<bool>(
      valueListenable: closing,
      builder: (context, isClosing, _) => Stack(
        children: <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => close(null),
              // 不铺颜色：只用来接「点外面关闭」，罩一层会显得整个页面变暗
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: topLeft.dx.clamp(margin, screenWidth - width - margin),
            top: topLeft.dy + size.height + gap,
            width: width,
            height: height,
            child: IgnorePointer(
              ignoring: isClosing,
              child: AnimatedOpacity(
                opacity: isClosing ? 0 : 1,
                duration: AppMotion.of(context, AppMotion.quick),
                curve: AppMotion.exit,
                child: AnimatedScale(
                  scale: isClosing ? 0.98 : 1,
                  duration: AppMotion.of(context, AppMotion.quick),
                  curve: AppMotion.exit,
                  child: MotionAppear(
                    child: FilterPanel(
                      items: items,
                      searchable: searchable,
                      searchHint: searchHint,
                      emptyText: emptyText,
                      initialScrollOffset: initialScrollOffset,
                      dense: dense,
                      scrollable: scrollable,
                      onPick: close,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  Overlay.of(context).insert(entry);
  onEntryCreated?.call(entry);
  return completer.future;
}

/// 固定高度的下拉面板：可选搜索框 + 常显滚动条。
class FilterPanel extends StatefulWidget {
  const FilterPanel({
    super.key,
    required this.items,
    required this.onPick,
    this.searchable = false,
    this.searchHint = '搜索',
    this.emptyText = '没有匹配的项',
    this.initialScrollOffset = 0,
    this.dense = false,
    this.scrollable = false,
  });

  final List<FilterOption> items;
  final bool searchable;
  final String searchHint;
  final String emptyText;

  /// 打开时先滚到这里。
  ///
  /// 周次面板要 20 行、只露 8 行，直接从头开始的话选中的第 12 周根本看不见
  /// （懒构建连 widget 都不会创建）——所以打开时按选中项把列表滚过去。
  final double initialScrollOffset;

  /// 紧凑档：行高 38（带副标题 48）、字号小一档
  final bool dense;

  /// 内容是否超出可视区（由 [showFilterPanel] 算好）。
  /// 为 false 时不挂常显滑条。
  final bool scrollable;

  final ValueChanged<String?> onPick;

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.initialScrollOffset,
  );
  final TextEditingController _query = TextEditingController();
  String _keyword = '';

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    super.dispose();
  }

  void _setKeyword(String value) {
    setState(() {
      _keyword = value.trim();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final visible = _keyword.isEmpty
        ? widget.items
        : widget.items
              .where((o) => o.label.contains(_keyword))
              .toList(growable: false);

    // 浮层投影走 AppShadow.overlay（和课表周次下拉面板同一档），不再用
    // Material 的 elevation: 12 —— 那是另一套阴影，两层叠在同屏会看出深浅不一。
    // Material 本身保留：列表里的 InkWell 需要一个 Material 祖先。
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.card),
        boxShadow: AppShadow.overlay,
      ),
      child: Material(
        color: context.palette.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: <Widget>[
            if (widget.searchable)
              Container(
                // 最小高度而不是固定高度：大字号下搜索框要跟着长高，
                // 固定 34 会把输入文字裁掉（Text 被压住不抛异常，测试抓不到）
                constraints: const BoxConstraints(minHeight: 34),
                margin: const EdgeInsets.fromLTRB(
                  AppSpace.md,
                  AppSpace.sm,
                  AppSpace.md,
                  AppSpace.xs,
                ),
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                decoration: BoxDecoration(
                  // iOS 的 UISearchBar 底色：systemFill，无描边
                  color: context.palette.fill.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      Icons.search,
                      size: 16,
                      color: context.palette.iconMuted,
                    ),
                    const SizedBox(width: AppRadius.xs),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        style: const TextStyle(fontSize: AppType.body),
                        cursorColor: context.palette.usstRedText,
                        cursorHeight: 16,
                        decoration: InputDecoration(
                          isDense: true,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: AppSpace.sm,
                          ),
                          hintText: widget.searchHint,
                          hintStyle: TextStyle(
                            fontSize: AppType.body,
                            color: context.palette.iconMuted,
                          ),
                        ),
                        onChanged: _setKeyword,
                      ),
                    ),
                    if (_keyword.isNotEmpty)
                      AppPressable(
                        tooltip: '清空搜索词',
                        onTap: () {
                          _query.clear();
                          _setKeyword('');
                        },
                        child: Icon(
                          Icons.cancel,
                          size: 15,
                          color: context.palette.iconMuted,
                        ),
                      ),
                  ],
                ),
              ),
            Expanded(
              child: visible.isEmpty
                  ? Center(
                      child: Text(
                        widget.emptyText,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: context.palette.textMuted,
                        ),
                      ),
                    )
                  : Padding(
                      // 列表的上下内边距放在**滚动视图外面**：
                      // 留在 `ListView.padding` 里的话，它也算进滚动视口，
                      // Scrollbar 的轨道从视口最上沿起算，于是滚到顶时滑条头
                      // 比第一行高出 4px——看着像"没贴住顶部、没和第一栏对齐"。
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.xs,
                      ),
                      child: Scrollbar(
                        controller: _scroll,
                        // 内容装得下就不挂常显滑条：三五项的面板旁边竖一根
                        // 没有意义的轨道，看着像"这里永远有更多"
                        thumbVisibility: widget.scrollable,
                        radius: const Radius.circular(AppRadius.hairline),
                        child: ListView.builder(
                          controller: _scroll,
                          padding: EdgeInsets.zero,
                          itemCount: visible.length,
                          itemBuilder: (context, index) {
                            final option = visible[index];
                            return InkWell(
                              onTap: () => widget.onPick(option.value),
                              child: Container(
                                constraints: BoxConstraints(
                                  minHeight: widget.dense ? 38 : 44,
                                ),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpace.md,
                                ),
                                child: Row(
                                  children: <Widget>[
                                    SizedBox(
                                      width: 20,
                                      child: option.selected
                                          ? Icon(
                                              Icons.check,
                                              size: 16,
                                              color:
                                                  context.palette.usstRedText,
                                            )
                                          : null,
                                    ),
                                    const SizedBox(width: AppRadius.xs),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: <Widget>[
                                          Text(
                                            option.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: widget.dense
                                                  ? AppType.subhead
                                                  : AppType.body,
                                              fontWeight: option.selected
                                                  ? FontWeight.w600
                                                  : FontWeight.w400,
                                            ),
                                          ),
                                          if (option.secondary != null)
                                            Text(
                                              option.secondary!,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: widget.dense
                                                    ? AppType.caption2
                                                    : AppType.caption1,
                                                color: context
                                                    .palette
                                                    .textSecondary,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (option.starred)
                                      Icon(
                                        Icons.star,
                                        size: 13,
                                        color: context.palette.star,
                                      ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
