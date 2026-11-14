import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

/// 全 App 共用的动效参数，按 iOS 观感统一。
///
/// 时长/曲线集中在这一处，别在页面里直接写 `Duration(milliseconds: 250)`；
/// 页面转场统一用 [AppPageTransitionsBuilder]（框架的 iOS 实现），
/// 内容切换用 [MotionSwitcher]，一次性入场用 [MotionAppear]。
///
/// 取值依据是 Apple HIG：控件反馈取 200ms 上下的短端，内容出现/消失取
/// 300ms 上下；曲线用 iOS 系统动画那几条（ease-out 为主，不是 Material 的
/// 强调曲线）——这样和系统 App 放在一起不会显得"快一档"或"弹一下"。
class AppMotion {
  AppMotion._();

  // ---------------------------------------------------------------- 时长
  //
  //   quick  局部状态切换（分段控件、chip、开关、选中态）
  //   base   内容区块出现/消失（列表、卡片、空态、加载↔内容）
  //   page   页面转场（仅 Apple 平台用得上，见 app_routes.dart）
  //
  // 页面转场时长在 MaterialPageRoute 上改不了（框架固定 300ms），所以只有走
  // CupertinoPageRoute 的 Apple 平台能拿到下面这个值；Android 仍是 300ms，
  // 差异落在不同设备上，看不出来。

  static const Duration quick = Duration(milliseconds: 200);
  static const Duration base = Duration(milliseconds: 300);

  /// iOS push 的原生档位（Flutter 默认给 500ms，偏慢）。
  static const Duration page = Duration(milliseconds: 350);

  /// 按压反馈：按下缩小，松手回弹。iOS 的按压反馈很快，别拖。
  static const Duration press = Duration(milliseconds: 110);

  /// 地图相机飞行（定位到自己、跳到某栋楼）的时长。
  ///
  /// 比 UI 转场长一档：镜头要有"飞过去"的距离感，太快会像瞬移。
  static const Duration mapFly = Duration(milliseconds: 420);

  /// 按压缩放的目标比例（0.96，比 Material 的 0.97 略深一点）。
  static const double pressScale = 0.96;

  /// [MotionAppear] 的起始缩放：iOS 的浮层/菜单是「略微放大到位」，不是飞上来。
  static const double appearScale = 0.96;

  /// 弹窗（alert）的起始缩放：iOS 的 alert 是「略微缩小落位」，比浮层更明显。
  static const double dialogScale = 1.15;

  // ---------------------------------------------------------------- 曲线

  /// 页面入场：iOS push 用的就是这条（先快后慢）。
  static const Curve entrance = Curves.fastLinearToSlowEaseIn;

  /// 绝大多数「进入」：iOS 最常用的 ease-out。
  static const Curve standard = Curves.easeOut;

  /// 需要更利落的强调（分段滑块、面板展开）。
  static const Curve emphasized = Curves.fastEaseInToSlowEaseOut;

  /// 退出统一用这条，别另选。
  static const Curve exit = Curves.easeIn;

  /// 地图镜头飞行专用：起手与落位都慢、中段快。用 [standard]（easeOut）
  /// 会一上来就冲出去，看着像被甩了一下，不像镜头推进。
  static const Curve mapFlyCurve = Curves.easeInOutCubic;

  /// 内容出现时轻微上移的距离（占自身高度比例），只在 [MotionSwitcher.slide]
  /// 打开时用；iOS 的内容切换默认是纯淡入淡出，不带位移。
  static const Offset riseOffset = Offset(0, 0.03);

  /// 系统开了「移除动画」时用这个判断，别自己读无障碍设置。
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeOf(context)?.disableAnimations ?? false;

  /// 页面里所有动画时长都过一遍这个函数：
  /// 系统开了「移除动画」就退化成 0ms，而不是继续播。
  static Duration of(BuildContext context, Duration duration) =>
      reduce(context) ? Duration.zero : duration;
}

/// 页面转场：iOS 原生那套（新页整屏右滑入、下页左退 1/3、顶部投影）。
///
/// 通过 `ThemeData.pageTransitionsTheme` 全局生效，**调用点不用改**——
/// 现有的 `Navigator.push(MaterialPageRoute(...))` 全部自动套用。
///
/// 转场本体直接委派框架的 [CupertinoPageTransitionsBuilder]，自己只加两件事：
///   1. 系统开了「移除动画」时直接切页（框架那个 builder 不读这个开关）；
///   2. 首屏不做入场。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  static const PageTransitionsBuilder _ios = CupertinoPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduce(context) || route.isFirst) {
      return child;
    }
    return _ios.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

/// 按一下缩一点，松手回弹。
///
/// 用 `Listener` 而不是 `GestureDetector`：不参与手势竞争，包在 `InkWell`
/// 外面也不会把点击抢走。
///
/// 注意 `Listener` 走的是 `deferToChild`：child 必须是**可命中**的（`InkWell`、
/// `Material`、带 `color` 的 `Container` 都行）。纯 `SizedBox`/`Padding` 这类
/// 不参与命中测试的壳会让按压完全不触发，看起来像「动画坏了」。
class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.enabled = true,
    this.pressedScale = AppMotion.pressScale,
  });

  final Widget child;
  final bool enabled;
  final double pressedScale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  void didUpdateWidget(PressableScale oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 按下途中被禁用（转圈、鉴权失败）时 onPointerUp 会被 _setPressed 丢掉，
    // 不复位就会永久缩在 pressedScale 上。这里强制回到 1。
    if (!widget.enabled && _pressed) {
      _pressed = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.reduce(context);
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: MouseRegion(
        // 桌面端没有水波纹也没有按下态时，至少让指针变成"可点"
        cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
        child: AnimatedScale(
          scale: _pressed && !reduce ? widget.pressedScale : 1,
          duration: reduce ? Duration.zero : AppMotion.press,
          curve: AppMotion.standard,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 内容切换的通用壳：淡入淡出（iOS 的 cross-dissolve）。
///
/// 用法：把「当前状态」整块作为 child 传进来，并给它一个随状态变化的 key，
/// 这样加载→内容、内容→空态、筛选后重排都不会「啪」地闪一下。iOS 的内容
/// 切换不带位移，所以默认 `slide = false`；个别地方想要"上浮"再打开。
class MotionSwitcher extends StatelessWidget {
  const MotionSwitcher({
    super.key,
    required this.child,
    this.duration = AppMotion.base,
    this.slide = false,
  });

  final Widget child;
  final Duration duration;
  final bool slide;

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: AppMotion.of(context, duration),
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      // 两代内容同时在树上时 Stack 取最大尺寸，加载态（48px 内边距）切到内容态
      // 会在淡出那一帧猛缩一下。外面套 AnimatedSize 让容器高度跟着平滑收敛。
      //
      // 时长真的为 0（系统移除动画 / 调用方传 0）时必须绕开 AnimatedSize：
      // RenderAnimatedSize 在 duration 为 0 时会于自身 performLayout 里重新
      // 标脏，直接触发 "mutated in its own performLayout" 断言。
      layoutBuilder: (current, previous) {
        final stack = Stack(
          alignment: Alignment.center,
          children: <Widget>[...previous, ?current],
        );
        final effective = AppMotion.of(context, duration);
        if (effective == Duration.zero) return stack;
        return AnimatedSize(
          duration: effective,
          curve: AppMotion.standard,
          alignment: Alignment.topCenter,
          child: stack,
        );
      },
      transitionBuilder: (child, animation) {
        final faded = FadeTransition(opacity: animation, child: child);
        if (!slide) return faded;
        return SlideTransition(
          position: Tween<Offset>(
            begin: AppMotion.riseOffset,
            end: Offset.zero,
          ).animate(animation),
          child: faded,
        );
      },
      child: child,
    );
  }
}

/// 一次性入场：放大到位 + 淡入（iOS 的浮层、菜单、卡片观感）。
///
/// 起始缩放取 [AppMotion.appearScale]，比"从下方飞入"更像系统控件。
///
/// 整屏遮罩（点外面关闭用的那层）要传 `scale: false`：缩放一层铺满屏幕的
/// 纯色会在首帧露出四条边，看起来像闪了一下。
class MotionAppear extends StatelessWidget {
  const MotionAppear({
    super.key,
    required this.child,
    this.delay = Duration.zero,
    this.scale = true,
  });

  final Widget child;
  final Duration delay;

  /// 是否带起始缩放；整屏遮罩关掉
  final bool scale;

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.reduce(context);
    final total = delay + AppMotion.base;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: reduce ? Duration.zero : total,
      curve: Interval(
        total.inMilliseconds == 0
            ? 0
            : delay.inMilliseconds / total.inMilliseconds,
        1,
        curve: AppMotion.standard,
      ),
      builder: (context, value, child) {
        final t = value.clamp(0.0, 1.0);
        if (!scale) return Opacity(opacity: t, child: child);
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: AppMotion.appearScale + (1 - AppMotion.appearScale) * t,
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}
