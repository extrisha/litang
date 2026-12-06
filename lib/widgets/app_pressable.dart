import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPrimaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import 'app_motion.dart';

/// 给任意可点元素加「按下高亮」的视觉反馈。
///
/// 项目里大量可点元素是裸 `GestureDetector`（筛选 chip、tab、用户卡、标签…），
/// 全局又关掉了水波（`NoSplash`），所以点下去屏幕上什么都不会发生——只有
/// `AppTile` 那种包过的才有反馈。
///
/// 高亮是**跟着手指位置的一团柔光**：`stops` 的中点就是按下的 x 位置，
/// 指下最深、往两边渐淡，所以按左、按右、按中间都成立（早期版本按左右两半
/// 直接翻边，按中间会莫名其妙倒向一侧，也没有过渡）。
///
///   * 用 `DecoratedBox(position: foreground)` 叠在内容之上，不改变布局；
///   * 圆角交给 [borderRadius]，和元素形状对齐；
///   * 用 `Listener` 而不是 `GestureDetector`，不参与手势竞技场，
///     不会抢掉 child 内部自己的点击。
class AppPressable extends StatefulWidget {
  const AppPressable({
    super.key,
    this.child,
    this.builder,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.enabled = true,
    this.pressedColor,
    this.highlight = true,
    this.focusable = true,
    this.tooltip,
    this.tooltipTriggerMode = TooltipTriggerMode.manual,
  }) : assert(child != null || builder != null, '需要 child 或 builder');

  final Widget? child;

  /// 需要"按下时只让内容动、背景不动"时用它。
  ///
  /// [child] 里的东西只能整体缩放 —— 如果 child 自带底色（卡片、行块），
  /// 整块缩下去会把四周的父级底色露出来（浅色卡片上就是白边）。
  /// 用 builder 就能把缩放**只套在图标/文字**上，背景保持原尺寸。
  final Widget Function(BuildContext context, bool pressed)? builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 高亮层的圆角，通常填元素自己的圆角
  final BorderRadius? borderRadius;

  final bool enabled;

  /// 自定义按下色，默认当前主题的 `pressOverlay`
  final Color? pressedColor;

  /// 是否叠按下柔光。默认开。
  ///
  /// 关掉它的是「点击反馈就是动作本身」的按钮——待办卡右上角的展开箭头：
  /// 按下去会看到箭头翻转，再叠一层光影反而像"整块被按亮了"。
  /// 关掉只是不画高亮，热区、`onTap`、无障碍语义都不变。
  final bool highlight;

  /// 桌面端是否参与键盘 Tab 焦点遍历（标题栏按钮设为 false）。
  final bool focusable;

  /// 读屏文案 / 桌面悬停提示。
  ///
  /// **纯图标按钮必须传**（`test/ui_accessibility_test.dart` 会拦）：它的语义
  /// 只有 `Tooltip` 能补上，不然 TalkBack 只念"按钮"。图标 + 文字的按钮不用传，
  /// 文字本身就是语义。
  final String? tooltip;

  /// `Tooltip` 的触发方式，**默认 `manual`**。
  ///
  /// 框架默认是 `longPress`：长按识别器会先赢下手势竞技场——
  ///   * 开关型按钮：`onTap` 要等到抬手才发生（"长按翻转得慢一截"）；
  ///   * **滚动列表里的行**：按住 500ms 再拖，`Scrollable` 的 drag 直接被拒，
  ///     表现就是"按在行上拖不动"（待办行踩过这个坑）。
  ///
  /// `manual` 之后悬停提示（桌面）和读屏语义都照旧，只是长按不再抢手势。
  /// 确实需要"长按看提示"的场景再显式传 `longPress`。
  final TooltipTriggerMode? tooltipTriggerMode;

  static final Expando<bool> _claimedDownEvents = Expando<bool>(
    'app_pressable_claimed',
  );

  /// 阻止子级原生按钮（如卡片内的 `ElevatedButton`）触发祖先 [AppPressable] 的按压柔光与缩放。
  static Widget isolateParent({required Widget child}) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (event) =>
        _claimedDownEvents[event.original ?? event] = true,
    child: child,
  );

  @override
  State<AppPressable> createState() => _AppPressableState();
}

class _AppPressableState extends State<AppPressable>
    with SingleTickerProviderStateMixin {
  static const double _outOfBoundsSlop = 12.0;

  bool _pressed = false;
  int? _activePointer;
  final ValueNotifier<bool> _hovered = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _focused = ValueNotifier<bool>(false);

  /// 手指位置与控件尺寸：柔光的圆心和半径都从这里算。
  ///
  /// 放在 [ValueNotifier] 里而不是 `setState`：按住滑动时手指每移动一像素都会
  /// 触发一次 `onPointerMove`，走 `setState` 就会把整个 `child`（大卡片里可能是
  /// 整棵内容树）重建一遍——只有**高亮层**需要跟着动。
  /// 按下/抬手的 `pressed` 仍然走 `setState`（[AppPressable.builder] 要用它）。
  final ValueNotifier<_PressGeometry> _geometry = ValueNotifier<_PressGeometry>(
    const _PressGeometry(Offset(0.5, 0.5), Size.zero),
  );

  /// 高亮的淡入/淡出。以前高亮是「按下就整块上色、抬手立刻消失」，
  /// 手感很脆；现在给它一段缓冲：淡入 180ms、淡出 240ms（都带缓动），
  /// 按下像光晕涨起来，抬手慢慢褪掉。
  late final AnimationController _tint = AnimationController(
    vsync: this,
    duration: AppMotion.pressTintIn,
    reverseDuration: AppMotion.pressTintOut,
  );

  /// 淡入走 easeOutCubic（前段涨得快、收尾慢，像"光晕浮上来"），
  /// 抬手淡出走 `AppMotion.exit`（先快后慢地褪掉）。
  late final CurvedAnimation _tintValue = CurvedAnimation(
    parent: _tint,
    curve: AppMotion.pressTint,
    reverseCurve: AppMotion.exit,
  );

  /// 高亮层只订阅这四个：淡入进度 + 触点位置 + 悬停态 + 键盘焦点态。
  late final Listenable _paint = Listenable.merge(<Listenable>[
    _tintValue,
    _geometry,
    _hovered,
    _focused,
  ]);

  /// 祖先滚动视图的 `isScrollingNotifier`：任意外层开始滚动时立刻取消按下态。
  ///
  /// 不用 `GestureDetector.onTapCancel`：用户在静止按钮上横向微滑时 `onTapCancel`
  /// 也会在超过 `kTouchSlop` 后触发，会把「跟着手指走的柔光」直接掐灭；而真正
  /// 抢走手势的往往是内层或外层 `Scrollable`，监听它们的滚动状态最准确。
  final List<ValueNotifier<bool>> _scrollNotifiers = <ValueNotifier<bool>>[];

  bool get _interactive =>
      widget.enabled && (widget.onTap != null || widget.onLongPress != null);

  void _handleDown(PointerDownEvent event) {
    if (!_interactive) return;
    if (event.kind == PointerDeviceKind.mouse &&
        (event.buttons & kPrimaryMouseButton) == 0) {
      return;
    }
    final claimKey = event.original ?? event;
    if (AppPressable._claimedDownEvents[claimKey] == true) return;
    AppPressable._claimedDownEvents[claimKey] = true;
    if (_activePointer != null) return;
    _activePointer = event.pointer;
    // 先更新触点：即使这一帧不重建内容，高亮也要立刻锚到手指下面
    _updateGeometry(event.localPosition);
    if (!_pressed) {
      setState(() => _pressed = true);
      if (widget.highlight) _tint.forward();
    }
  }

  void _clearPressed() {
    _activePointer = null;
    if (!_pressed) return;
    setState(() => _pressed = false);
    if (widget.highlight) _tint.reverse();
  }

  void _handleUp(PointerEvent event) {
    if (event.pointer != _activePointer) return;
    _clearPressed();
  }

  void _setHovered(bool value) {
    if (_hovered.value == value) return;
    _hovered.value = value;
  }

  /// 记下触点（归一化 0..1）和当前尺寸。
  ///
  /// 尺寸只能在指针回调里读：`context.size` 在 build 阶段是上一帧的，构建期
  /// 读它等于拿到旧尺寸（新代码里还会直接抛 "Cannot get size during build"）。
  void _updateGeometry(Offset localPosition) {
    final size = context.size;
    if (size == null || size.isEmpty) return;
    final fraction = Offset(
      (localPosition.dx / size.width).clamp(0.0, 1.0),
      (localPosition.dy / size.height).clamp(0.0, 1.0),
    );
    _geometry.value = _PressGeometry(fraction, size);
  }

  /// 按住后手指在行内滑动：高亮跟着走（不重新起动画、不重建内容）；
  /// 若拖出控件外扩容差范围，则取消按压态。
  void _handleMove(PointerMoveEvent event) {
    if (!_pressed || event.pointer != _activePointer) return;
    final size = context.size;
    if (size != null && !size.isEmpty) {
      final pos = event.localPosition;
      if (pos.dx < -_outOfBoundsSlop ||
          pos.dx > size.width + _outOfBoundsSlop ||
          pos.dy < -_outOfBoundsSlop ||
          pos.dy > size.height + _outOfBoundsSlop) {
        _clearPressed();
        return;
      }
    }
    _updateGeometry(event.localPosition);
  }

  /// 按下时的柔光：以手指为圆心、向外平滑衰减。
  ///
  /// 参考的是 Material 的 state layer / ripple：**圆形、锚在触点**。
  /// 之前用三段线性渐变（左深右淡），按中间会硬判到一侧，而且只有两段
  /// 颜色过渡，边缘能看出折线；这里换成径向 + [AppMotion.pressTintStops]
  /// 段采样，alpha 按 `(1-s)^2.2` 衰减——近处密、远处疏，接近真实光晕。
  ///
  /// `t` 是淡入进度（0..1），所有 stop 的 alpha 一起乘上它，抬手整体褪掉。
  BoxDecoration? _pressedDecoration(AppPalette p, double t) {
    final base = widget.pressedColor ?? p.pressOverlay;
    if (AppMotion.isDesktop) {
      final baseAlpha = widget.highlight && _hovered.value
          ? AppMotion.hoverTint
          : 0.0;
      final alpha = widget.highlight
          ? baseAlpha + (AppMotion.desktopPressTint - baseAlpha) * t
          : 0.0;
      final focused = _focused.value;
      if (alpha <= 0 && !focused) return null;
      return BoxDecoration(
        borderRadius: widget.borderRadius,
        color: alpha > 0 ? base.withValues(alpha: alpha) : null,
        border: focused
            ? Border.all(color: p.usstRed.withValues(alpha: 0.65), width: 1.5)
            : null,
      );
    }
    if (!widget.highlight) return null;
    if (t <= 0) {
      if (!_hovered.value) return null;
      return BoxDecoration(
        borderRadius: widget.borderRadius,
        color: base.withValues(alpha: AppMotion.hoverTint),
      );
    }
    final geometry = _geometry.value;
    final stops = <double>[];
    final colors = <Color>[];
    for (var i = 0; i < AppMotion.pressTintStops; i++) {
      final s = i / (AppMotion.pressTintStops - 1);
      final falloff = math.pow(1 - s, 2.2).toDouble();
      final alpha =
          AppMotion.pressTintWeak +
          (AppMotion.pressTintStrong - AppMotion.pressTintWeak) * falloff;
      stops.add(s);
      colors.add(base.withValues(alpha: alpha * t));
    }
    return BoxDecoration(
      borderRadius: widget.borderRadius,
      gradient: RadialGradient(
        center: Alignment(
          geometry.fraction.dx * 2 - 1,
          geometry.fraction.dy * 2 - 1,
        ),
        radius: _tintRadius(geometry.size),
        colors: colors,
        stops: stops,
      ),
    );
  }

  /// `RadialGradient.radius` 的单位是**短边**，这里换算成「对角线 × spread」，
  /// 让衰减正好铺到最远的那个角：不管控件是 360×56 的长条还是 88×88 的格子，
  /// 光都能铺满，不会在中间出现一条"到头了"的平段。
  double _tintRadius(Size size) {
    if (size.isEmpty) return 1;
    final shortSide = math.min(size.width, size.height);
    if (shortSide <= 0) return 1;
    final diagonal = math.sqrt(
      size.width * size.width + size.height * size.height,
    );
    return (diagonal / shortSide) * AppMotion.pressTintSpread;
  }

  @override
  void didUpdateWidget(AppPressable oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 按下途中被禁用（转圈、鉴权失败）：`onPointerUp` 不会再进来，
    // 不复位就会永久停在「高亮」那一帧。build 紧随其后，不需要 setState。
    if (!_interactive &&
        (_pressed ||
            _hovered.value ||
            _focused.value ||
            _tint.value > 0 ||
            _tint.isAnimating)) {
      _activePointer = null;
      _pressed = false;
      _hovered.value = false;
      _focused.value = false;
      _tint.value = 0;
    }
    if (!widget.focusable && _focused.value) {
      _focused.value = false;
    }
    if (!widget.highlight && (_tint.value > 0 || _tint.isAnimating)) {
      _tint.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncScrollNotifiers();
  }

  void _syncScrollNotifiers() {
    _clearScrollNotifiers();
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final scrollable = element.state as ScrollableState;
        final notifier = scrollable.position.isScrollingNotifier;
        notifier.addListener(_onAncestorScrollChanged);
        _scrollNotifiers.add(notifier);
      }
      return true;
    });
  }

  void _clearScrollNotifiers() {
    for (final notifier in _scrollNotifiers) {
      notifier.removeListener(_onAncestorScrollChanged);
    }
    _scrollNotifiers.clear();
  }

  void _onAncestorScrollChanged() {
    if (!_pressed) return;
    for (final notifier in _scrollNotifiers) {
      if (notifier.value) {
        _clearPressed();
        break;
      }
    }
  }

  @override
  void dispose() {
    _clearScrollNotifiers();
    _tintValue.dispose();
    _tint.dispose();
    _geometry.dispose();
    _hovered.dispose();
    _focused.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final reduce = AppMotion.reduce(context);
    final desktop = AppMotion.isDesktop;
    final tintDuration = reduce
        ? Duration.zero
        : (desktop ? AppMotion.press : AppMotion.pressTintIn);
    final tintReverse = reduce
        ? Duration.zero
        : (desktop ? AppMotion.press : AppMotion.pressTintOut);
    if (_tint.duration != tintDuration ||
        _tint.reverseDuration != tintReverse) {
      _tint.duration = tintDuration;
      _tint.reverseDuration = tintReverse;
    }

    Widget child =
        widget.builder?.call(context, _pressed) ??
        widget.child ??
        const SizedBox.shrink();

    // **内容缩放不在这里做**：整块缩放会把父级底色从两侧露出来（浅色卡片上
    // 就是白边）。需要"按下时内收"的地方用 builder 把 `PressScaleContent` 套在
    // 图标/文字上（`PressableCard` 已经这么做）。早先的 `scale:` 参数和
    // `PressableScale` 组件已删除——它们缩的是整块。

    // 高亮层铺在内容**上面**（DecorationPosition.foreground），尺寸跟着内容走，
    // 所以内容缩下去也不会让高亮层缩出白边。
    //
    // 只订阅 `_paint`（淡入进度 + 触点位置）：按住滑动时重建的只有这层
    // `DecoratedBox`，`child` 作为 AnimatedBuilder 的 child 原样复用。
    Widget content = AnimatedBuilder(
      animation: _paint,
      builder: (context, inner) {
        final decoration = _pressedDecoration(p, _tintValue.value);
        if (decoration == null) return inner!;
        return DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: decoration,
          child: inner,
        );
      },
      child: child,
    );

    if (!_interactive) {
      Widget disabled = content;
      final tooltip = widget.tooltip;
      if (tooltip != null) {
        disabled = Tooltip(
          message: tooltip,
          triggerMode: widget.tooltipTriggerMode,
          child: disabled,
        );
      }
      if (!widget.enabled || tooltip != null) {
        disabled = Semantics(button: true, enabled: false, child: disabled);
      }
      return disabled;
    }

    final basePressable = Semantics(
      // 补上「按钮」角色：GestureDetector 只给点击动作，读屏不会说这是按钮。
      button: true,
      enabled: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        child: Listener(
          onPointerDown: _handleDown,
          onPointerMove: _handleMove,
          onPointerUp: _handleUp,
          onPointerCancel: _handleUp,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            onLongPress: widget.onLongPress,
            child: SelectionContainer.disabled(child: content),
          ),
        ),
      ),
    );

    final pressable = desktop && widget.focusable
        ? FocusableActionDetector(
            enabled: _interactive,
            shortcuts: const <ShortcutActivator, Intent>{
              SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
              SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
            },
            actions: <Type, Action<Intent>>{
              ActivateIntent: CallbackAction<ActivateIntent>(
                onInvoke: (_) {
                  widget.onTap?.call();
                  return null;
                },
              ),
            },
            onShowFocusHighlight: (value) {
              if (_focused.value != value) {
                _focused.value = value;
              }
            },
            child: basePressable,
          )
        : basePressable;

    final tooltip = widget.tooltip;
    if (tooltip == null) return pressable;
    // Tooltip 同时是"纯图标按钮"的无障碍标签来源：读屏会念 message，
    // 桌面端还顺带得到悬停提示。
    return Tooltip(
      message: tooltip,
      // 默认 longPress 会抢走点击（开关型按钮长按松手才翻转，节奏和点一下不同）
      triggerMode: widget.tooltipTriggerMode,
      child: pressable,
    );
  }
}

/// 「整块柔光 + 只缩内容」的可点卡片。
///
/// 底色、圆角、边框画在表面的 `Material` 上（不是 Container）：卡片里经常放
/// `ListTile` / `InkWell`，它们会把背景和水波画在**最近的 Material 祖先**上；
/// 表面要是带 `BoxDecoration` 的 Container，debug 下直接抛「ink splashes may
/// be invisible」，release 下点击反馈静默消失。
///
/// 按下时整块叠径向柔光（`AppPressable`，圆心跟着手指），只有里面的内容缩到
/// 0.97。为什么不缩整块：卡片缩下去会把**卡片背后的父级背景**露出来——白卡片上
/// 就是左右两条白边（我的页入口格、校园页快捷工具都踩过）。
///
/// 用在：我的页入口格、校园页快捷工具、待办作业行、课程卡、首页通知、
/// 以及所有 `AppCard(onTap: …)`。
class PressableCard extends StatelessWidget {
  const PressableCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.color,
    this.borderColor,
    this.borderRadius = AppRadius.card,
    this.padding = EdgeInsets.zero,
    this.margin,
    this.width,
    this.constraints,
    this.clipBehavior = Clip.none,
    this.scale = AppMotion.pressScaleRow,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 卡片底色，默认 `palette.card`
  final Color? color;

  /// 描边色；不传则不画边框
  final Color? borderColor;

  final double borderRadius;
  final EdgeInsetsGeometry padding;

  /// 卡片外边距（`AppCard` 的 `margin` 走这里）
  final EdgeInsetsGeometry? margin;

  /// 固定宽度（例如课程卡的 148）；不传则由父级约束决定
  final double? width;

  final BoxConstraints? constraints;

  /// 需要裁掉溢出内容时传 `Clip.antiAlias`
  final Clip clipBehavior;

  /// 按下时内容缩到多少，默认 0.97（行 / 小卡片档）
  final double scale;

  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final effectiveBorder =
        borderColor ?? (skin.cardBordered ? p.border : null);
    final radius = BorderRadius.circular(borderRadius);
    final interactive = enabled && (onTap != null || onLongPress != null);
    final card = AppPressable(
      borderRadius: radius,
      onTap: onTap,
      onLongPress: onLongPress,
      enabled: interactive,
      builder: (context, pressed) => Container(
        width: width,
        constraints: constraints,
        child: Material(
          color: color ?? p.card,
          elevation: 0,
          clipBehavior: clipBehavior,
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: effectiveBorder == null
                ? BorderSide.none
                : BorderSide(color: effectiveBorder),
          ),
          child: Padding(
            padding: padding,
            child: PressScaleContent(
              pressed: pressed,
              scale: scale,
              child: child,
            ),
          ),
        ),
      ),
    );
    // [margin] 必须画在**可点区之外**。
    //
    // 留在里面的后果是很具体的：柔光层是铺在 builder 内容上的前景装饰，
    // 而已命中的区域也包含那圈外边距——于是列表里两张卡之间的空隙也算"这张卡"，
    // 点空白会触发卡片、按下时高亮还会溢出卡片下沿 10~12px（看起来就是
    // "点击反馈比卡片大一圈"）。用 Padding 包在外面，命中与高亮就都只覆盖卡面。
    if (margin == null) return card;
    return Padding(padding: margin!, child: card);
  }
}

/// 柔光要的两个量：触点位置（归一化 0..1）和按下时的控件尺寸。
///
/// 单独一个不可变对象，是为了让 [ValueNotifier] 只在真的变了才通知——
/// 手指在一行里移动时每帧都会来一次 `onPointerMove`，重建范围越小越稳。
@immutable
class _PressGeometry {
  const _PressGeometry(this.fraction, this.size);

  final Offset fraction;
  final Size size;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _PressGeometry &&
          other.fraction == fraction &&
          other.size == size;

  @override
  int get hashCode => Object.hash(fraction, size);
}
