import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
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

  /// 扫码取景框里那条扫描光带的单程时长（往返各一次 [scanSweep]）。
  ///
  /// 它不是"状态切换"，而是一个常驻的"设备正在工作"提示：慢一点才像在扫，
  /// 快了会像故障闪屏。
  static const Duration scanSweep = Duration(milliseconds: 1800);

  /// 轻提示（[AppToast]）的停留时长。
  ///
  /// 它不是动画，但和动效一样属于"观感值"：写死在组件里就又多了一个真值。
  /// 1.8s 是 iOS 上"看一眼就够、不挡操作"的档位。
  static const Duration toast = Duration(milliseconds: 1800);

  /// 同一条 toast 的去重窗口：连点两次（双击、重复点击已选中的项）时，
  /// 第二条在这么短时间内不重复弹，避免刷屏。
  static const Duration toastDedupe = Duration(milliseconds: 600);

  /// 按压缩放的目标比例（0.97）。
  ///
  /// 用在两处：独立小卡片（有自己底色）缩整块；通栏行只缩内容（图标+文字）。
  /// 不能太小（0.985 几乎看不出来），也不能缩整块带底色的卡片——那会把父级
  /// 背景从两侧露出来（见 `PressScaleContent` 的注释）。
  ///
  /// 早先还有一个 0.96 的"入口大卡"档，配套的 `PressableScale`（缩放整个
  /// child）已经删除：入口卡改走 `PressableCard`，缩的是内容不是底色。
  static const double pressScaleRow = 0.97;

  /// 按下的高亮：以手指为圆心的一团柔光（Material 的 state layer 那形状）。
  ///
  /// 圆心就是按下点，向外按 [pressTintStops] 段平滑衰减，所以按左、按右、
  /// 按中间都成立——早先按左右两半直接翻边，按正中间会莫名其妙倒向一侧。
  /// 深端 16% 与 Material 的 pressed state layer 同档，边缘 3% 只保证
  /// "碰到的地方都有反应"。
  static const double pressTintStrong = 0.16;
  static const double pressTintWeak = 0.03;

  /// 桌面端悬停与按下的扁平态层透明度（不走触控径向光晕）。
  static const double hoverTint = 0.05;
  static const double desktopPressTint = 0.11;

  /// 是否为桌面平台（Windows / Linux / macOS）。
  static bool get isDesktop =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// 柔光半径：控件**对角线**的倍数（换算成 `RadialGradient` 要的短边单位）。
  ///
  /// 取 1.0 = 刚好铺到最远的角，衰减跨满整个控件。早先按短边给 2.8 倍，
  /// 手指在一端时 40% 处就到头了，右边一大片是平的，"光"看着像贴了个圆斑。
  static const double pressTintSpread = 1.0;

  /// 衰减采样段数。段数越多越像"真实的光"，3 段会看出折线。
  static const int pressTintStops = 10;

  /// 高亮淡入 / 淡出时长。
  ///
  /// 比按压缩放（110ms）慢一档：缩放是"立刻跟手"，高亮是"缓一下涨上来"。
  /// 两者分开，按下时才有层次，不会像闪一下。
  static const Duration pressTintIn = Duration(milliseconds: 180);
  static const Duration pressTintOut = Duration(milliseconds: 240);

  /// 高亮淡入的曲线：前段涨得快、收尾慢，像"光晕浮上来"。
  static const Curve pressTint = Curves.easeOutCubic;

  /// [MotionAppear] 的起始缩放：iOS 的浮层/菜单是「略微放大到位」，不是飞上来。
  static const double appearScale = 0.96;

  /// 「展开/收起」箭头的翻转时长。
  ///
  /// 之前同一个动作有两套节奏：展开跟着面板走（200ms），收起因为要等面板
  /// 关掉显得更快——同一颗箭头，两个速度就会觉得"展开快、收回慢"。
  /// 统一按**收起**那一档（240ms，和按下高亮的淡出同速）。
  static const Duration arrowFlip = Duration(milliseconds: 240);

  /// 箭头翻转的曲线：两头都缓，中间快，翻过来不会"啪"地一下到位。
  static const Curve arrowFlipCurve = Curves.easeInOut;

  /// 展开/收起面板（章节卡、待办卡）的节奏：**和箭头同一档**。
  ///
  /// 面板原来取 [quick] + [standard]（easeOut）：easeOut 前段就冲到九成，
  /// 反向回放同一条曲线时前段几乎不动——同一次点击，展开看着"一下就开"，
  /// 收回看着"慢半拍"。现在两个方向都用 [arrowFlipCurve]（对称曲线）、
  /// 时长取收回那一档 [arrowFlip]，展开和收回才是一个速度。
  static AnimationStyle disclosure(BuildContext context) => AnimationStyle(
    duration: of(context, arrowFlip),
    curve: arrowFlipCurve,
    reverseDuration: of(context, arrowFlip),
    reverseCurve: arrowFlipCurve,
  );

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
  ///
  /// 用 `maybeDisableAnimationsOf`（只依赖这一个字段）而不是 `MediaQuery.of`：
  /// 后者会让每个调用点在**键盘弹出、旋转、分屏**时都重建一遍——全 App 的
  /// 可点块、弹层、列表都在读这个函数，依赖范围必须收窄到"动画开关"本身。
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// 返回按 [animation] 当前方向动态选择曲线的动画（正向 [forward]，反向 [reverse]），
  /// 不向 [animation] 额外注册持久监听，适合在 `buildTransitions` / `transitionBuilder` 中使用。
  static Animation<double> curve(
    Animation<double> animation, {
    Curve forward = standard,
    Curve reverse = exit,
  }) => animation.drive(
    _AsymmetricCurveTween(
      parent: animation,
      forward: forward,
      reverse: reverse,
    ),
  );

  /// 页面里所有动画时长都过一遍这个函数：
  /// 系统开了「移除动画」就退化成 0ms，而不是继续播。
  static Duration of(BuildContext context, Duration duration) =>
      reduce(context) ? Duration.zero : duration;
}

/// 页面转场：**淡入淡出**（和底部切 tab 那套交叉淡化同源）。
///
/// 以前这里委派的是 `CupertinoPageTransitionsBuilder`（整屏右滑入 + 下页左退
/// 1/3）。滑动转场的问题是全屏位移会让人先"看动画"再看内容，而且它和 App 里
/// 其它动效（按压柔光、面板淡入缩放、切 tab 交叉淡化）不是同一种语言。
/// 现在整屏跳转也走淡化：新页淡入盖住旧页，返回时反过来。
///
/// 通过 `ThemeData.pageTransitionsTheme` 全局生效，**调用点不用改**——
/// 现有的 `Navigator.push(appRoute(...))` 全部自动套用。
///
/// 两处例外：
///   1. 系统开了「移除动画」→ 直接切页；
///   2. 首屏（`route.isFirst`）不做入场。
class AppPageTransitionsBuilder extends PageTransitionsBuilder {
  const AppPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (AppMotion.reduce(context) || route.isFirst) return child;
    // 用 drive 而不是 CurvedAnimation：buildTransitions 会随键盘/环境变化多次重建，
    // 直接构造 CurvedAnimation 会在 parent animation 上累积监听。
    return FadeTransition(
      opacity: AppMotion.curve(animation),
      // 淡化结束后不再包一层 offstage：FadeTransition 在 opacity 0/1 时会自己
      // 跳过绘制，多包一层会让 route 的 hit-test 语义变复杂。
      child: child,
    );
  }
}

/// 正向/反向分别套不同曲线，但不向 [parent] 注册额外持久监听。
class _AsymmetricCurveTween extends Animatable<double> {
  const _AsymmetricCurveTween({
    required this.parent,
    required this.forward,
    required this.reverse,
  });

  final Animation<double> parent;
  final Curve forward;
  final Curve reverse;

  @override
  double transform(double t) {
    if (t == 0.0 || t == 1.0) return t;
    final curve = parent.status == AnimationStatus.reverse ? reverse : forward;
    return curve.transform(t);
  }
}

/// 按下时只缩放**内容**，不缩放承载它的底色。
///
/// 用在 [AppPressable.builder] 里（或直接用 `PressableCard`）：底色的 `Container`
/// 留在外面不动，里面的图标/文字轻微内收。直接给 `AppPressable` 传 `scale:`
/// 会把整块（含底色）一起缩小，卡片边缘会露出父级底色（浅色下就是白边）。
///
/// 这段逻辑之前在三处各写了一遍（`life_course_card` / `life_todo_card` /
/// 我的页入口格），漏掉 reduce 判断就会在「系统移除动画」下继续缩放。
class PressScaleContent extends StatelessWidget {
  const PressScaleContent({
    super.key,
    required this.pressed,
    required this.child,
    this.scale = AppMotion.pressScaleRow,
  });

  final bool pressed;
  final Widget child;

  /// 按下时的缩放目标，默认 0.97（行 / 小卡片档）
  final double scale;

  @override
  Widget build(BuildContext context) {
    final reduce = AppMotion.reduce(context);
    return AnimatedScale(
      scale: pressed && !reduce && !AppMotion.isDesktop ? scale : 1,
      duration: reduce ? Duration.zero : AppMotion.press,
      curve: AppMotion.standard,
      child: child,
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
