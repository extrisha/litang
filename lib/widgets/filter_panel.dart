import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_tokens.dart';
import 'app_motion.dart';
import '../app_palette.dart';

/// 下拉面板里的一行。
class FilterOption {
  const FilterOption({
    required this.value,
    required this.label,
    this.selected = false,
    this.starred = false,
  });

  final String value;
  final String label;
  final bool selected;

  /// 行尾打一颗星：用于「教务识别到的学院」这类需要强调的项
  final bool starred;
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
  String searchHint = '搜索',
  String emptyText = '没有匹配的项',
  int maxRows = 8,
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
  const rowHeight = 44.0;
  const vPadding = 8.0;
  final searchHeight = searchable ? 42.0 : 0.0;

  // 高度：按内容算，超过 maxRows 行就截断并滚动
  final contentHeight = items.length * rowHeight + vPadding + searchHeight;
  final cappedHeight = maxRows * rowHeight + vPadding + searchHeight;
  final availableHeight =
      screenHeight - topLeft.dy - size.height - gap - margin;
  final double height = math
      .min(contentHeight, cappedHeight)
      .clamp(88.0, math.max(88.0, availableHeight))
      .toDouble();

  // 宽度：和锚点按钮严格同宽（点哪个按钮，面板就和哪个按钮一样宽）。
  // 只有锚点窄到放不下「勾选 + 两个字」时才撑到 88。
  final double width = size.width
      .clamp(88.0, screenWidth - margin * 2)
      .toDouble();

  final completer = Completer<String?>();
  late OverlayEntry entry;
  void close(String? value) {
    if (entry.mounted) entry.remove();
    if (!completer.isCompleted) completer.complete(value);
  }

  entry = OverlayEntry(
    builder: (_) => Stack(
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
          child: MotionAppear(
            child: FilterPanel(
              items: items,
              searchable: searchable,
              searchHint: searchHint,
              emptyText: emptyText,
              onPick: close,
            ),
          ),
        ),
      ],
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
  });

  final List<FilterOption> items;
  final bool searchable;
  final String searchHint;
  final String emptyText;
  final ValueChanged<String?> onPick;

  @override
  State<FilterPanel> createState() => _FilterPanelState();
}

class _FilterPanelState extends State<FilterPanel> {
  final ScrollController _scroll = ScrollController();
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
                height: 34,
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
                        cursorColor: context.palette.usstRed,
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
                      GestureDetector(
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
                  : Scrollbar(
                      controller: _scroll,
                      thumbVisibility: true,
                      radius: const Radius.circular(AppRadius.hairline),
                      child: ListView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.xs,
                        ),
                        itemCount: visible.length,
                        itemBuilder: (context, index) {
                          final option = visible[index];
                          return InkWell(
                            onTap: () => widget.onPick(option.value),
                            child: Container(
                              height: 44,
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
                                            color: context.palette.usstRed,
                                          )
                                        : null,
                                  ),
                                  const SizedBox(width: AppRadius.xs),
                                  Expanded(
                                    child: Text(
                                      option.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: AppType.body,
                                        fontWeight: option.selected
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                      ),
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
          ],
        ),
      ),
    );
  }
}
