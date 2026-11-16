import 'package:flutter/material.dart';

import '../app_tokens.dart';

/// 全站滑条的皮肤：细、圆头、**纯黑**（深色下纯白，不然黑底上是一块看不见的黑）。
///
/// 框架默认的 6px + `onSurface` 半透明贴在任何东西上都像一块补丁，深色下还会糊成
/// 一条灰带。全站的滚动视图共用这一份：套了壳的（[AppScrollList] /
/// [AppScrollView]）由壳里的 `ScrollbarTheme` 取，没套壳的（Sliver 页面、桌面端
/// 框架自动补的那根）由 `ThemeData.scrollbarTheme` 取——同一函数，别各写一遍。
///
/// - [mainAxisMargin] 传 0 就是"到顶到底、贴着容器边"：页面级列表（没有卡片、
///   没有圆角）必须这样；
/// - 嵌在卡片里的（章节面板）传 [AppScrollbar.cardInset]：圆角不会把滑条头尾
///   切掉，两端也正好和第一行/最后一行的文字对齐。
///
/// 横向永远贴边（`crossAxisMargin: 0`）：轨道要和滚动容器的内框同宽，滑条长度
/// 才等于视口在全内容里的占比。
///
/// 这里是**不依赖 context** 的那一半：`ThemeData.scrollbarTheme`（全站兜底，
/// 见 `app_theme.dart`）直接调它；[appScrollbarTheme] 只负责读一次亮度。
ScrollbarThemeData appScrollbarThemeData({
  required bool isDark,
  double mainAxisMargin = AppScrollbar.inset,
}) {
  return ScrollbarThemeData(
    thickness: const WidgetStatePropertyAll<double>(AppScrollbar.thickness),
    radius: const Radius.circular(AppRadius.hairline),
    crossAxisMargin: AppScrollbar.inset,
    mainAxisMargin: mainAxisMargin,
    minThumbLength: AppScrollbar.minThumbLength,
    thumbColor: WidgetStatePropertyAll<Color>(
      isDark ? Colors.white : Colors.black,
    ),
  );
}

/// 取当前主题亮度，返回同一套皮肤；`barInset` 只在这一层能按调用点改。
ScrollbarThemeData appScrollbarTheme(
  BuildContext context, {
  double mainAxisMargin = AppScrollbar.inset,
}) {
  return appScrollbarThemeData(
    isDark: Theme.of(context).brightness == Brightness.dark,
    mainAxisMargin: mainAxisMargin,
  );
}

/// **唯一的列表滚动壳**：细滑条 + 滚动时才出现 + 手机端也有 + 桌面端只有一根。
///
/// `CustomScrollView + SliverList` 的页面用 [AppScrollView]——同一个壳、同一套皮肤。
///
/// 三种用法都在这一份里，靠三个开关表达：
///
/// | 场景 | 怎么传 |
/// |---|---|
/// | 页面级列表（首页 / 我的 / 课程 Tab…） | 默认值：不 shrinkWrap、滑条到顶到底 |
/// | 卡片里的滚动模块（待办卡） | `shrinkWrap: true` + 自己传 `controller` / `physics`，外层再套一个高度上限 |
/// | 整块圆角面板（章节面板） | `shrinkWrap: true` + `barInset: AppScrollbar.cardInset`，外面套 `Material` 圆角壳 |
///
/// 为什么要自己挂 `Scrollbar`：`MaterialScrollBehavior` 只给桌面端自动补纵向
/// 滑条，手机上不自己挂就等于永远没有滑条。挂了自己这根之后必须 `scrollbars: false`
/// 关掉框架那根，否则桌面端会叠出两条。
class AppScrollList extends StatefulWidget {
  /// 列表式：条目按 [itemCount] / [itemBuilder] 现造（长列表用这个）
  const AppScrollList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.children,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.separator,
    this.physics,
    this.controller,
    this.shrinkWrap = false,
    this.barInset = AppScrollbar.inset,
    this.showBar = false,
  }) : assert(children == null, '要传 children 就用 AppScrollList.children');

  /// 现成的一串子控件：等价于 `ListView(children: [...])`，只是换成统一滑条
  ///
  /// 页面里绝大多数是这种写法（一页几张卡，不是长列表），所以留了这个入口，
  /// 让"换滑条"变成一行改动，不用把 `children` 重写成 builder。
  const AppScrollList.children({
    super.key,
    required List<Widget> this.children,
    this.padding = const EdgeInsets.all(AppSpace.lg),
    this.physics,
    this.controller,
    this.shrinkWrap = false,
    this.barInset = AppScrollbar.inset,
    this.showBar = false,
  }) : itemCount = 0,
       itemBuilder = null,
       separator = null;

  final int itemCount;

  final Widget Function(BuildContext context, int index)? itemBuilder;

  /// 现成的子控件；和 [itemBuilder] 二选一
  final List<Widget>? children;

  final EdgeInsetsGeometry padding;

  /// 条目之间插的东西（只在 [itemBuilder] 模式下生效）；不传就是一个
  /// `AppSpace.snug` 的空隙
  final Widget? separator;

  final ScrollPhysics? physics;

  /// 调用方自己的控制器（比如要"滚到顶部"、或者要量视口高度）；不传就内部建一个
  final ScrollController? controller;

  /// 列表高度跟着内容走（而不是吃满父级给的约束）。
  ///
  /// 卡片里的滚动模块、圆角面板都要它：外层给的是**松约束**或者干脆没有上限，
  /// 列表得先按内容量身高，再由外层把它封顶。
  final bool shrinkWrap;

  /// 滑条在主轴（竖直方向）上的缩进。
  ///
  /// 页面级列表和卡片内的滚动模块传默认 0（到顶到底）；整块圆角面板传
  /// [AppScrollbar.cardInset]，滑条头尾就不会被圆角切掉，也和首尾行文字对齐。
  final double barInset;

  /// 滑条是否常显（内容装得下时也不隐藏）。
  ///
  /// 签到卡、筛选面板这类"面板本身很小、很可能还有更多"的地方要它；页面级列表
  /// 一律**不常显**（一屏好几处常驻滑条很吵）。传 true 的同时调用方一般还要自己
  /// 判断"有没有溢出"，否则内容装得下时也会竖一根没意义的轨道。
  final bool showBar;

  @override
  State<AppScrollList> createState() => _AppScrollListState();
}

/// 滚动壳的公共部分：两根壳体（列表 / sliver）只差里面那个滚动视图。
///
/// 壳本身只做三件事，和具体滚动视图无关：
///   1. `ScrollConfiguration(scrollbars: false)` 关掉框架自动补的那根（桌面端
///      否则会叠成两条）；
///   2. `ScrollbarTheme` 换成 [appScrollbarTheme] 的皮肤（3px、贴边、最短 24）；
///   3. 自己挂 `Scrollbar`——手机端框架不补，不挂就等于没有。
mixin _AppScrollShell<T extends StatefulWidget> on State<T> {
  ScrollController? _own;

  /// 关掉"框架自动补滑条"的滚动行为。
  ///
  /// **缓存住**：`ScrollBehavior` 没实现 `==`，每次 build 都 `copyWith` 一个新实例的话，
  /// `ScrollConfiguration` 会判定"变了"并通知下面的 `Scrollable` 重新布局——列表
  /// 一重建就白抖一次。
  ScrollBehavior? _behavior;

  /// 调用方自己的控制器；不传就内部建一个（滑条要能拖，必须有 controller）
  ScrollController? get shellController;

  double get shellBarInset;

  bool get shellShowBar;

  ScrollController get resolvedController =>
      shellController ?? (_own ??= ScrollController());

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _behavior = ScrollConfiguration.of(context).copyWith(scrollbars: false);
  }

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  Widget buildShell(ScrollController controller, Widget view) {
    return ScrollConfiguration(
      // didChangeDependencies 里一定会赋值；这里给个兜底只是为了非空类型
      behavior: _behavior ?? const ScrollBehavior(),
      child: ScrollbarTheme(
        data: appScrollbarTheme(context, mainAxisMargin: shellBarInset),
        child: Scrollbar(
          controller: controller,
          thumbVisibility: shellShowBar ? true : null,
          child: view,
        ),
      ),
    );
  }
}

class _AppScrollListState extends State<AppScrollList>
    with _AppScrollShell<AppScrollList> {
  @override
  ScrollController? get shellController => widget.controller;

  @override
  double get shellBarInset => widget.barInset;

  @override
  bool get shellShowBar => widget.showBar;

  @override
  Widget build(BuildContext context) {
    final children = widget.children;
    final itemBuilder = widget.itemBuilder;
    final controller = resolvedController;
    return buildShell(
      controller,
      children != null
          ? ListView(
              controller: controller,
              physics: widget.physics,
              padding: widget.padding,
              shrinkWrap: widget.shrinkWrap,
              children: children,
            )
          : ListView.separated(
              controller: controller,
              physics: widget.physics,
              padding: widget.padding,
              shrinkWrap: widget.shrinkWrap,
              itemCount: widget.itemCount,
              itemBuilder: itemBuilder!,
              separatorBuilder: (_, _) =>
                  widget.separator ?? const SizedBox(height: AppSpace.snug),
            ),
    );
  }
}

/// sliver 版滚动壳：`CustomScrollView + SliverList` 的页面用这一个。
///
/// 为什么不是 `AppScrollList`：这些页面的骨架是"固定头 + 一长条 SliverList"
/// （空教室、全校排课、培养计划、空间预约），换成 `ListView` 会把 Sliver 结构
/// 摊平。壳的皮肤、物理、滑条位置和 [AppScrollList] 完全同一套——同一个 mixin，
/// 改一处两边一起变。
///
/// 用法和 `CustomScrollView` 一样，只是换成它：
///
/// ```dart
/// AppScrollView(
///   physics: kAppListPhysics,
///   slivers: <Widget>[SliverToBoxAdapter(child: header), SliverList(...)],
/// )
/// ```
class AppScrollView extends StatefulWidget {
  const AppScrollView({
    super.key,
    required this.slivers,
    this.controller,
    this.physics,
    this.barInset = AppScrollbar.inset,
    this.showBar = false,
  });

  final List<Widget> slivers;

  /// 调用方自己的控制器（"滚到顶"、量视口、翻页触发器）；不传就内部建一个
  final ScrollController? controller;

  final ScrollPhysics? physics;

  /// 滑条在主轴上的缩进；整块圆角面板传 [AppScrollbar.cardInset]
  final double barInset;

  /// 滑条是否常显（面板这类"很小、很可能还有更多"的地方用）
  final bool showBar;

  @override
  State<AppScrollView> createState() => _AppScrollViewState();
}

class _AppScrollViewState extends State<AppScrollView>
    with _AppScrollShell<AppScrollView> {
  @override
  ScrollController? get shellController => widget.controller;

  @override
  double get shellBarInset => widget.barInset;

  @override
  bool get shellShowBar => widget.showBar;

  @override
  Widget build(BuildContext context) {
    final controller = resolvedController;
    return buildShell(
      controller,
      CustomScrollView(
        controller: controller,
        physics: widget.physics,
        slivers: widget.slivers,
      ),
    );
  }
}
