import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, LogicalKeyboardKey;

import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_scroll_list.dart';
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

double _estimatedRowHeight(BuildContext context, {required bool dense}) {
  final fontSize = dense ? AppType.subhead : AppType.body;
  final scale = MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;
  return (dense ? 38.0 : 44.0) * (scale < 1 ? 1.0 : scale);
}

double _measurePanelContentWidth(
  BuildContext context, {
  required List<FilterOption> items,
  required bool dense,
  required bool scrollable,
  required bool searchable,
  required String searchHint,
}) {
  final textDirection = Directionality.of(context);
  final textScaler = MediaQuery.textScalerOf(context);
  final baseStyle = DefaultTextStyle.of(context).style;
  final labelStyle = baseStyle.merge(
    TextStyle(
      fontSize: dense ? AppType.subhead : AppType.body,
      fontWeight: FontWeight.w600,
    ),
  );
  final secondaryStyle = baseStyle.merge(
    TextStyle(fontSize: dense ? AppType.caption2 : AppType.caption1),
  );

  double measure(String text, TextStyle style) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: 1,
      textDirection: textDirection,
      textScaler: textScaler,
    )..layout();
    return tp.width.ceilToDouble();
  }

  var maxWidth = 0.0;
  for (final option in items) {
    final textWidth = option.secondary == null
        ? measure(option.label, labelStyle)
        : math.max(
            measure(option.label, labelStyle),
            measure(option.secondary!, secondaryStyle),
          );
    final rowChrome =
        AppSpace.md * 2 +
        20 +
        AppSpace.xs +
        (option.starred ? 16.0 : 0.0) +
        (scrollable ? 12.0 : 6.0);
    maxWidth = math.max(maxWidth, textWidth + rowChrome);
  }

  if (searchable) {
    final hintWidth = measure(
      searchHint,
      baseStyle.merge(const TextStyle(fontSize: AppType.body)),
    );
    const searchChrome =
        AppSpace.md * 2 + AppSpace.sm * 2 + 16 + AppSpace.xs + 34;
    maxWidth = math.max(maxWidth, hintWidth + searchChrome);
  }
  return maxWidth;
}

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
  bool autofocusSearch = false,
  String searchHint = '搜索',
  String emptyText = '没有匹配的项',
  int maxRows = kFilterPanelRows,
  double minWidth = 88,
  // 紧凑档：行高 38/48、字号小一档。给"选项少但字多"的面板用（空间预约的
  // 场馆/人数），5 项面板能矮掉 70px，不至于糊住半个列表。
  bool dense = false,
  double initialScrollOffset = 0,
}) {
  final rootNav = Navigator.of(context, rootNavigator: true);
  final box = anchorKey.currentContext?.findRenderObject() as RenderBox?;
  final overlay =
      (rootNav.overlay?.context.findRenderObject() ??
              Overlay.of(context).context.findRenderObject())
          as RenderBox?;
  if (box == null || overlay == null) return Future<String?>.value();

  final topLeft = box.localToGlobal(Offset.zero, ancestor: overlay);
  final size = box.size;
  final screenHeight = overlay.size.height;
  final screenWidth = overlay.size.width;
  final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
  const margin = 12.0;
  const gap = 6.0;
  // 行高估算必须和实际相符：
  //   * 行本身是 `minHeight 44 / 38`，两行文字（主 + 副）在 1x 下仍是 44，
  //     旧公式按 54 估，于是 5 项面板底部会空出 50px——看着就是"展开栏过长"；
  //   * 大字号下两行会撑破 44，所以按 textScaler 等比放大估算。
  final rowHeight = _estimatedRowHeight(context, dense: dense);
  const vPadding = 8.0;
  final searchScale =
      MediaQuery.textScalerOf(context).scale(AppType.body) / AppType.body;
  final searchHeight = searchable
      ? 42.0 * (searchScale < 1 ? 1.0 : searchScale)
      : 0.0;

  // 高度：按内容算，超过 maxRows 行就截断并滚动
  final contentHeight = items.length * rowHeight + vPadding + searchHeight;
  final cappedHeight = maxRows * rowHeight + vPadding + searchHeight;
  final availableHeight =
      screenHeight - bottomInset - topLeft.dy - size.height - gap - margin;
  final double height = math
      .min(contentHeight, cappedHeight)
      .clamp(88.0, math.max(88.0, availableHeight))
      .toDouble();

  // 宽度：不小于锚点按钮与 [minWidth]，同时按展开栏内最长文本自动撑开，
  // 避免窄胶囊触发的下拉项被截断成 "..."。
  final willScroll = contentHeight > height + 0.5;
  final measuredWidth = _measurePanelContentWidth(
    context,
    items: items,
    dense: dense,
    scrollable: willScroll,
    searchable: searchable,
    searchHint: searchHint,
  );
  final double width = math
      .max(math.max(size.width, minWidth), measuredWidth)
      .clamp(88.0, screenWidth - margin * 2)
      .toDouble();

  final reduceMotion = AppMotion.reduce(context);
  final maxTop = math.max(margin, screenHeight - bottomInset - margin - height);
  final anchorCenterX = topLeft.dx + size.width / 2;
  final preferredLeft = (width > size.width && anchorCenterX > screenWidth / 2)
      ? topLeft.dx + size.width - width
      : topLeft.dx;
  final left = preferredLeft.clamp(margin, screenWidth - width - margin);
  final top = math.min(topLeft.dy + size.height + gap, maxTop);

  return rootNav.push<String>(
    _FilterPanelRoute(
      left: left,
      top: top,
      width: width,
      height: height,
      contentHeight: contentHeight,
      margin: margin,
      initialOverlaySize: overlay.size,
      reduce: reduceMotion,
      panelBuilder: (scrollable) => FilterPanel(
        items: items,
        searchable: searchable,
        autofocusSearch: autofocusSearch,
        searchHint: searchHint,
        emptyText: emptyText,
        initialScrollOffset: initialScrollOffset,
        dense: dense,
        scrollable: scrollable,
        onPick: (value) => rootNav.pop(value),
      ),
    ),
  );
}

class _FilterPanelRoute extends PopupRoute<String> {
  _FilterPanelRoute({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.contentHeight,
    required this.margin,
    required this.initialOverlaySize,
    required this.reduce,
    required this.panelBuilder,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final double contentHeight;
  final double margin;
  final Size initialOverlaySize;
  final bool reduce;
  final Widget Function(bool scrollable) panelBuilder;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String get barrierLabel => '关闭';

  @override
  Duration get transitionDuration => reduce ? Duration.zero : AppMotion.quick;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return _FilterPanelRouteHost(
      left: left,
      top: top,
      width: width,
      height: height,
      contentHeight: contentHeight,
      margin: margin,
      initialSize: initialOverlaySize,
      panelBuilder: panelBuilder,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (reduce) return child;
    final curved = AppMotion.curve(animation);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(
        scale: Tween<double>(
          begin: AppMotion.appearScale,
          end: 1.0,
        ).animate(curved),
        child: child,
      ),
    );
  }
}

class _FilterPanelRouteHost extends StatefulWidget {
  const _FilterPanelRouteHost({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.contentHeight,
    required this.margin,
    required this.initialSize,
    required this.panelBuilder,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final double contentHeight;
  final double margin;
  final Size initialSize;
  final Widget Function(bool scrollable) panelBuilder;

  @override
  State<_FilterPanelRouteHost> createState() => _FilterPanelRouteHostState();
}

class _FilterPanelRouteHostState extends State<_FilterPanelRouteHost> {
  Size? _lastMediaSize;
  bool _closingOnResize = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = MediaQuery.sizeOf(context);
    final prev = _lastMediaSize;
    _lastMediaSize = current;
    if (prev == null || _closingOnResize) return;
    if ((current.width - prev.width).abs() > 1 ||
        (current.height - prev.height).abs() > 1) {
      _closingOnResize = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).maybePop();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final usableBottom = math.max(
      widget.margin + 88.0,
      widget.initialSize.height - bottomInset - widget.margin,
    );
    var effectiveTop = widget.top;
    var effectiveHeight = widget.height;
    if (effectiveTop + effectiveHeight > usableBottom) {
      final belowSpace = usableBottom - effectiveTop;
      if (belowSpace >= 132.0) {
        effectiveHeight = belowSpace;
      } else {
        effectiveHeight = math.min(
          widget.height,
          math.max(88.0, usableBottom - widget.margin),
        );
        effectiveTop = math.max(widget.margin, usableBottom - effectiveHeight);
      }
    }
    final scrollable = widget.contentHeight > effectiveHeight + 0.5;

    return Stack(
      children: <Widget>[
        Positioned(
          left: widget.left,
          top: effectiveTop,
          width: widget.width,
          height: effectiveHeight,
          child: widget.panelBuilder(scrollable),
        ),
      ],
    );
  }
}

/// 固定高度的下拉面板：可选搜索框 + 常显滚动条。
class FilterPanel extends StatefulWidget {
  const FilterPanel({
    super.key,
    required this.items,
    required this.onPick,
    this.searchable = false,
    this.autofocusSearch = false,
    this.searchHint = '搜索',
    this.emptyText = '没有匹配的项',
    this.initialScrollOffset = 0,
    this.dense = false,
    this.scrollable = false,
  });

  final List<FilterOption> items;
  final bool searchable;
  final bool autofocusSearch;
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
  late final FocusNode _searchFocus = FocusNode(onKeyEvent: _onSearchKeyEvent);
  String _keyword = '';
  int _highlightedIndex = -1;

  KeyEventResult _onSearchKeyEvent(FocusNode node, KeyEvent event) {
    if (!AppMotion.isDesktop || event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }
    final hw = HardwareKeyboard.instance;
    if (hw.isControlPressed ||
        hw.isAltPressed ||
        hw.isShiftPressed ||
        hw.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveHighlight(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveHighlight(-1);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  List<FilterOption> get _visibleItems {
    if (_keyword.isEmpty) return widget.items;
    final lower = _keyword.toLowerCase();
    return widget.items
        .where(
          (o) =>
              o.label.toLowerCase().contains(lower) ||
              (o.secondary?.toLowerCase().contains(lower) ?? false),
        )
        .toList(growable: false);
  }

  @override
  void initState() {
    super.initState();
    _highlightedIndex = widget.items.indexWhere((o) => o.selected);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setKeyword(String value) {
    setState(() {
      _keyword = value.trim();
      _highlightedIndex = _visibleItems.isEmpty ? -1 : 0;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    });
  }

  void _moveHighlight(int delta) {
    final items = _visibleItems;
    if (items.isEmpty) return;
    setState(() {
      if (_highlightedIndex < 0) {
        _highlightedIndex = delta > 0 ? 0 : items.length - 1;
      } else {
        _highlightedIndex = (_highlightedIndex + delta).clamp(
          0,
          items.length - 1,
        );
      }
    });
    _scrollHighlightIntoView();
  }

  void _scrollHighlightIntoView() {
    if (!_scroll.hasClients || _highlightedIndex < 0) return;
    final pos = _scroll.position;
    if (!pos.hasViewportDimension || !pos.hasContentDimensions) return;
    final rowHeight = _estimatedRowHeight(context, dense: widget.dense);
    final itemTop = _highlightedIndex * rowHeight;
    final itemBottom = itemTop + rowHeight;
    final viewTop = pos.pixels;
    final viewBottom = viewTop + pos.viewportDimension;
    double? target;
    if (itemTop < viewTop) {
      target = itemTop;
    } else if (itemBottom > viewBottom) {
      target = itemBottom - pos.viewportDimension;
    }
    if (target == null) return;
    final clamped = target.clamp(0.0, pos.maxScrollExtent);
    if ((clamped - pos.pixels).abs() < 0.5) return;
    _scroll.jumpTo(clamped);
  }

  void _confirmHighlight() {
    final items = _visibleItems;
    if (_highlightedIndex >= 0 && _highlightedIndex < items.length) {
      widget.onPick(items[_highlightedIndex].value);
    }
  }

  /// 一行选项：勾选标记 + 主文案 +（可选）副文案 +（可选）星标。
  Widget _optionTile(
    BuildContext context,
    FilterOption option, {
    bool highlighted = false,
  }) {
    final p = context.palette;
    return AppPressable(
      onTap: () => widget.onPick(option.value),
      child: Container(
        constraints: BoxConstraints(minHeight: widget.dense ? 38 : 44),
        color: highlighted ? p.fill.withValues(alpha: 0.08) : null,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 20,
              child: option.selected
                  ? Icon(
                      PhosphorIconsRegular.check,
                      size: 16,
                      color: context.palette.usstRedText,
                    )
                  : null,
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Text(
                    option.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: widget.dense ? AppType.subhead : AppType.body,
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
                        color: context.palette.textSecondary,
                      ),
                    ),
                ],
              ),
            ),
            if (option.starred)
              Icon(
                PhosphorIconsFill.star,
                size: 13,
                color: context.palette.star,
              ),
          ],
        ),
      ),
    );
  }

  /// 滑条上下各缩多少：行内文字是垂直居中的，缩进 =（行高 − 文字块高）/ 2。
  ///
  /// 44 的行缩 ~12、38 的紧凑行缩 ~9；大字号下行变高、缩进自己变小——不写死，
  /// 否则滑条头会压在"第一行上方那道空白"里，看着像把第 2 项当成了第一项。
  double _barInset(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final rowHeight = _estimatedRowHeight(context, dense: widget.dense);
    final textHeight =
        textScaler.scale(widget.dense ? AppType.subhead : AppType.body) *
        AppType.lineSnug;
    return ((rowHeight - textHeight) / 2).clamp(0.0, 16.0);
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visibleItems;

    // 浮层投影走 AppShadow.overlay（和课表周次下拉面板同一档），不再用
    // Material 的 elevation: 12 —— 那是另一套阴影，两层叠在同屏会看出深浅不一。
    // Material 本身保留：列表里的 InkWell 需要一个 Material 祖先。
    final panel = DecoratedBox(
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
                      PhosphorIconsRegular.magnifyingGlass,
                      size: 16,
                      color: context.palette.iconMuted,
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Expanded(
                      child: TextField(
                        controller: _query,
                        focusNode: _searchFocus,
                        autofocus: widget.autofocusSearch,
                        style: const TextStyle(fontSize: AppType.body),
                        cursorColor: context.palette.usstRedText,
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
                        onSubmitted: (_) => _confirmHighlight(),
                      ),
                    ),
                    if (_keyword.isNotEmpty)
                      AppPressable(
                        tooltip: '清空搜索词',
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                        onTap: () {
                          _query.clear();
                          _setKeyword('');
                        },
                        child: SizedBox(
                          width: 34,
                          height: 34,
                          child: Center(
                            child: Icon(
                              PhosphorIconsFill.xCircle,
                              size: 15,
                              color: context.palette.iconMuted,
                            ),
                          ),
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
                      // 列表的上下内边距放在**滚动视图外面**：留在列表的 padding
                      // 里的话它也算进滚动视口，滑条轨道会比第一行高出 4px。
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpace.xs,
                      ),
                      // 滚动壳用全站那一个（`AppScrollList`）：
                      //   * `showBar: scrollable`——内容装得下就不挂常显滑条；
                      //   * `barInset` 按行高算，滑条上下极限贴着首尾行的**文字**。
                      child: AppScrollList(
                        controller: _scroll,
                        padding: EdgeInsets.zero,
                        barInset: _barInset(context),
                        separator: const SizedBox.shrink(),
                        showBar: widget.scrollable,
                        itemCount: visible.length,
                        itemBuilder: (context, index) => _optionTile(
                          context,
                          visible[index],
                          highlighted:
                              AppMotion.isDesktop && index == _highlightedIndex,
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
    if (!AppMotion.isDesktop) return panel;
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
            _moveHighlight(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
            _moveHighlight(-1),
        const SingleActivator(LogicalKeyboardKey.enter): _confirmHighlight,
      },
      child: Focus(
        autofocus: !(widget.searchable && widget.autofocusSearch),
        child: panel,
      ),
    );
  }
}
