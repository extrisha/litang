import 'package:flutter/material.dart';

/// 「分页详情」的骨架：`AppBar + TabBar + TabBarView`。
///
/// 课程详情（一网畅学 5 个 Tab、学习通 3 个 Tab）写的是同一套结构：标题栏、
/// 底部 TabBar（标签都是 [AppTabLabel]）、TabBarView。两页各自抄一遍
/// `DefaultTabController` + `Scaffold` + `TabBar` 的 15 行，改一处样式就得改两遍。
///
/// 不接管三态：整页 loading / 整页错误（登录失效）仍由调用方在 [build] 外层判断，
/// 拿到数据后再返回这个骨架——因为"整页失败"和"某个 Tab 失败"不是一回事。
class AppTabbedPage extends StatefulWidget {
  const AppTabbedPage({
    super.key,
    required this.title,
    required this.tabs,
    required this.children,
    this.actions,
    this.onTabChanged,
    this.bottomNavigationBar,
  });

  /// 标题（课程名这类长文本会被省略号收住）
  final String title;

  /// TabBar 的标签，一般传 [AppTabLabel]
  final List<Widget> tabs;

  /// 每个 Tab 的页面，长度必须和 [tabs] 一致
  final List<Widget> children;

  final List<Widget>? actions;

  /// 当前 Tab 切换回调（用来按 Tab 显示/隐藏 AppBar 动作或底栏）。
  final ValueChanged<int>? onTabChanged;

  /// 底部操作栏（如多选下载工具栏）。
  final Widget? bottomNavigationBar;

  @override
  State<AppTabbedPage> createState() => _AppTabbedPageState();
}

class _AppTabbedPageState extends State<AppTabbedPage>
    with TickerProviderStateMixin {
  late TabController _controller;
  int _lastIndex = 0;

  @override
  void initState() {
    super.initState();
    _assertMatchingLengths();
    _controller = TabController(length: widget.tabs.length, vsync: this);
    _controller.addListener(_handleTabChange);
  }

  void _assertMatchingLengths() {
    assert(
      widget.tabs.length == widget.children.length,
      'tabs 和 children 数量必须一致（${widget.tabs.length} vs ${widget.children.length}）',
    );
  }

  void _handleTabChange() {
    if (_controller.index != _lastIndex) {
      _lastIndex = _controller.index;
      widget.onTabChanged?.call(_lastIndex);
    }
  }

  @override
  void didUpdateWidget(covariant AppTabbedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _assertMatchingLengths();
    if (oldWidget.tabs.length != widget.tabs.length) {
      final prevIndex = _lastIndex;
      final nextIndex = _controller.index.clamp(
        0,
        widget.tabs.isEmpty ? 0 : widget.tabs.length - 1,
      );
      _controller.removeListener(_handleTabChange);
      _controller.dispose();
      _controller = TabController(
        length: widget.tabs.length,
        initialIndex: nextIndex,
        vsync: this,
      );
      _lastIndex = nextIndex;
      _controller.addListener(_handleTabChange);
      if (nextIndex != prevIndex) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _lastIndex == nextIndex) {
            widget.onTabChanged?.call(nextIndex);
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_handleTabChange);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
        actions: widget.actions,
        bottom: TabBar(controller: _controller, tabs: widget.tabs),
      ),
      body: TabBarView(controller: _controller, children: widget.children),
      bottomNavigationBar: widget.bottomNavigationBar,
    );
  }
}
