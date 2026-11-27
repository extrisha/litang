import 'package:flutter/widgets.dart';

import 'app_motion.dart';

/// 首次访问才挂载页面；已访问页面保留状态；切页时做一次交叉淡化。
///
/// 隐藏时用 `TickerMode` 停掉页面自己的**动画**（ticker），页面里的 `Timer`
/// （如课表的分钟刷新）仍会继续跑——需要省电时得在页面内部自己控制。
///
/// ## 为什么淡化不用 AnimatedOpacity
///
/// 踩过的坑：把 `AnimatedOpacity` 放在 `TickerMode(enabled: active)` **里面**时，
/// 页面被切走的瞬间 ticker 就被停掉，淡出动画冻结在 opacity 1 —— 旧页面永远
/// 盖在新页面上面（点击能穿透，所以只是"看不见目标页"，表现为"切不了页"）。
///
/// 现在淡化由本组件自己的 [AnimationController] 驱动，用 `Opacity` 铺在
/// `TickerMode` **外面**：控制器不受页面 ticker 影响，而页面内部的动画该停还是停。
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

class _LazyIndexedStackState extends State<LazyIndexedStack>
    with SingleTickerProviderStateMixin {
  final Set<int> _visited = <int>{};

  /// 1 = 完全显示当前页；0 = 刚才那页完全可见。切换时从 0 跑到 1。
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: AppMotion.quick,
    value: 1,
  );

  /// 正在淡出的那一页（切换完成后清空）
  int? _outgoing;
  int _fadeGeneration = 0;

  @override
  void didUpdateWidget(covariant LazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index == widget.index) return;
    if (!_visited.contains(oldWidget.index)) return;
    final gen = ++_fadeGeneration;
    if (AppMotion.reduce(context)) {
      // 系统开了「移除动画」：直接硬切，不启动淡化
      _outgoing = null;
      _fade.value = 1;
      return;
    }
    // build 紧随 didUpdateWidget 执行，这里直接改字段即可，不需要 setState
    _outgoing = oldWidget.index;
    _fade.forward(from: 0).whenComplete(() {
      if (mounted && gen == _fadeGeneration) setState(() => _outgoing = null);
    });
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _visited.add(widget.index);
    return AnimatedBuilder(
      animation: _fade,
      builder: (context, _) {
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            for (var i = 0; i < widget.children.length; i++) _slot(i),
          ],
        );
      },
    );
  }

  Widget _slot(int i) {
    // 没访问过的页不挂载，和 IndexedStack 时期的懒加载语义一致。
    if (!_visited.contains(i)) return const SizedBox.shrink();

    final active = i == widget.index;
    final fadingOut = i == _outgoing;
    // 不参与本次切换的页保持不可见：opacity 0 时框架跳过绘制
    final double opacity = active
        ? _fade.value
        : fadingOut
        ? 1 - _fade.value
        : 0;

    return IgnorePointer(
      // 只有真正在屏上（且是当前页）的那一页吃点击
      ignoring: !active,
      child: ExcludeFocus(
        // 隐藏页移出焦点遍历树，防止桌面端 Tab 键走进不可见 Tab
        excluding: !active,
        child: ExcludeSemantics(
          // 隐藏页移出无障碍语义树，防止读屏同时朗读多个已访问 Tab
          excluding: !active,
          // Opacity 在 TickerMode 外面：它的值来自本组件的控制器，页面自己的 ticker
          // 被停掉也不会影响淡出。opacity 为 0 时框架直接跳过绘制。
          child: Opacity(
            opacity: opacity,
            child: TickerMode(enabled: active, child: widget.children[i]),
          ),
        ),
      ),
    );
  }
}
