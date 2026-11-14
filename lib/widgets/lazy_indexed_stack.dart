import 'package:flutter/widgets.dart';

import 'app_motion.dart';

/// 首次访问才挂载页面；已访问页面保留状态；切页时做一次交叉淡入淡出。
///
/// 隐藏时用 `TickerMode` 停掉**动画**（ticker），页面里的 `Timer`
/// （如课表的分钟刷新）仍会继续跑——需要省电时得在页面内部自己控制。
///
/// 为什么不再用 `IndexedStack`：它只画当前 index 那一页，两页不可能同时
/// 在屏上，于是底部五 Tab 的切换是硬切——全 App 最常用的那次转场反而只有
/// 它是"啪"的一下，和 300ms 的弹层、350ms 的页面转场对不上。
///
/// 这里换成等价的 `Stack` + 逐页 `AnimatedOpacity`：
///   * 结构固定（每页在 Stack 里的位置不变），切页时 State 不会重建；
///   * 不可见页 `Opacity == 0` 时框架直接跳过绘制，绘制成本与 `IndexedStack` 相同；
///   * 不可见页盖了 `IgnorePointer`，不会误吃点击；
///   * 已经访问过的页因为一直挂在树上（opacity 0），被切回来时是真正的
///     0 → 1 淡入，与新页的 1 → 0 同时进行，所以是交叉淡化而不是"从底色淡出"。
///
/// 首次挂载的那一页没有淡入（它没有"上一帧的 0"可插值），此时上一页正在
/// 淡出，观感仍是过渡，不必特殊处理。
class LazyIndexedStack extends StatefulWidget {
  const LazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
  }) : assert(index >= 0 && index < children.length);

  final int index;
  final List<Widget> children;

  @override
  State<LazyIndexedStack> createState() => _LazyIndexedStackState();
}

class _LazyIndexedStackState extends State<LazyIndexedStack> {
  final Set<int> _visited = <int>{};

  @override
  Widget build(BuildContext context) {
    _visited.add(widget.index);
    // 系统开了「移除动画」时这里是 0ms，退化成原来的硬切。
    final fade = AppMotion.of(context, AppMotion.quick);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        for (var i = 0; i < widget.children.length; i++) _slot(i, fade),
      ],
    );
  }

  Widget _slot(int i, Duration fade) {
    // 没访问过的页不挂载，和 IndexedStack 时期的懒加载语义一致。
    if (!_visited.contains(i)) return const SizedBox.shrink();
    final active = i == widget.index;
    return IgnorePointer(
      ignoring: !active,
      child: TickerMode(
        enabled: active,
        child: AnimatedOpacity(
          opacity: active ? 1 : 0,
          duration: fade,
          curve: AppMotion.standard,
          child: widget.children[i],
        ),
      ),
    );
  }
}
