import 'package:flutter/material.dart';

/// 「分页详情」的骨架：`AppBar + TabBar + TabBarView`。
///
/// 课程详情（一网畅学 5 个 Tab、学习通 3 个 Tab）写的是同一套结构：标题栏、
/// 底部 TabBar（标签都是 [AppTabLabel]）、TabBarView。两页各自抄一遍
/// `DefaultTabController` + `Scaffold` + `TabBar` 的 15 行，改一处样式就得改两遍。
///
/// 不接管三态：整页 loading / 整页错误（登录失效）仍由调用方在 [build] 外层判断，
/// 拿到数据后再返回这个骨架——因为"整页失败"和"某个 Tab 失败"不是一回事。
class AppTabbedPage extends StatelessWidget {
  const AppTabbedPage({
    super.key,
    required this.title,
    required this.tabs,
    required this.children,
    this.actions,
  });

  /// 标题（课程名这类长文本会被省略号收住）
  final String title;

  /// TabBar 的标签，一般传 [AppTabLabel]
  final List<Widget> tabs;

  /// 每个 Tab 的页面，长度必须和 [tabs] 一致
  final List<Widget> children;

  final List<Widget>? actions;

  @override
  Widget build(BuildContext context) {
    assert(
      tabs.length == children.length,
      'tabs 和 children 数量必须一致（${tabs.length} vs ${children.length}）',
    );
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(title, overflow: TextOverflow.ellipsis),
          actions: actions,
          bottom: TabBar(tabs: tabs),
        ),
        body: TabBarView(children: children),
      ),
    );
  }
}
