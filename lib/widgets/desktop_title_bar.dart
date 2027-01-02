import 'dart:async';

import 'package:flutter/gestures.dart'
    show kBackMouseButton, kPrimaryMouseButton, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';

/// Windows 桌面端根壳：为位于 `Navigator` 外层的 [DesktopTitleBar] 提供整窗范围的
/// `Overlay`，避免标题栏按钮 `Tooltip` 悬停时触发 `No Overlay widget found`。
class DesktopWindowFrame extends StatefulWidget {
  const DesktopWindowFrame({super.key, required this.child});

  final Widget child;

  /// 全局鼠标侧键（后退）回调，由 `RootScaffold` 注册以同时覆盖根弹窗与内容导航。
  static bool Function()? onBackPressed;
  static bool isMounted = false;

  @override
  State<DesktopWindowFrame> createState() => _DesktopWindowFrameState();
}

class _DesktopWindowFrameState extends State<DesktopWindowFrame> {
  late final OverlayEntry _entry = OverlayEntry(
    builder: (context) => Column(
      children: <Widget>[
        const DesktopTitleBar(),
        Expanded(child: widget.child),
      ],
    ),
  );

  @override
  void initState() {
    super.initState();
    DesktopWindowFrame.isMounted = true;
  }

  @override
  void didUpdateWidget(covariant DesktopWindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child) {
      _entry.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    DesktopWindowFrame.isMounted = false;
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if ((event.buttons & kBackMouseButton) == 0) return;
        DesktopWindowFrame.onBackPressed?.call();
      },
      child: Overlay(initialEntries: <OverlayEntry>[_entry]),
    );
  }
}

/// Windows 无边框一体化标题栏（类似 Antigravity / VS Code 风格）。
///
/// 通过 `litang/window` 通道对接原生 Win32 拖拽、最小化、最大化/还原、关闭。
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({super.key});

  static const double height = 38;
  static const MethodChannel _channel = MethodChannel('litang/window');

  static Future<void> bringToFront() async {
    try {
      await _channel.invokeMethod<void>('bringToFront');
    } catch (_) {
      // 忽略测试环境或不支持时的缺失实现
    }
  }

  static Future<void> setMinimizeToTray(bool enabled) async {
    try {
      await _channel.invokeMethod<void>('setMinimizeToTray', enabled);
    } catch (_) {
      // 忽略测试环境或不支持时的缺失实现
    }
  }

  static Future<void> hideToTray() async {
    try {
      await _channel.invokeMethod<void>('hideToTray');
    } catch (_) {
      // 忽略测试环境或不支持时的缺失实现
    }
  }

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar>
    with WidgetsBindingObserver {
  bool _maximized = false;
  bool _windowActive = true;
  bool? _lastDark;
  int? _lastBorderRef;
  int? _lastCaptionRef;
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;
  Offset _downPos = Offset.zero;
  bool _dragging = false;

  static int _toColorRef(Color c) {
    final r = (c.r * 255).round() & 0xFF;
    final g = (c.g * 255).round() & 0xFF;
    final b = (c.b * 255).round() & 0xFF;
    return (b << 16) | (g << 8) | r;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    DesktopTitleBar._channel.setMethodCallHandler(_onChannelCall);
    unawaited(_syncMaximized());
    unawaited(_syncFocused());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (_lastDark != isDark) {
      _lastDark = isDark;
      unawaited(
        DesktopTitleBar._channel
            .invokeMethod<void>('setTheme', isDark)
            .catchError((_) {}),
      );
    }
    final p = context.palette;
    final borderRef = _toColorRef(isDark ? p.border : p.borderStrong);
    final captionRef = _toColorRef(p.bg);
    if (_lastBorderRef != borderRef || _lastCaptionRef != captionRef) {
      _lastBorderRef = borderRef;
      _lastCaptionRef = captionRef;
      unawaited(
        DesktopTitleBar._channel
            .invokeMethod<void>('setWindowFrameColors', <String, int>{
              'borderColor': borderRef,
              'captionColor': captionRef,
            })
            .catchError((_) {}),
      );
    }
  }

  @override
  void dispose() {
    DesktopTitleBar._channel.setMethodCallHandler(null);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _onChannelCall(MethodCall call) async {
    if (call.method == 'windowFocusChanged' && call.arguments is bool) {
      final active = call.arguments as bool;
      if (mounted && active != _windowActive) {
        setState(() => _windowActive = active);
      }
    }
  }

  Future<void> _syncFocused() async {
    try {
      final focused = await DesktopTitleBar._channel.invokeMethod<bool>(
        'isFocused',
      );
      if (mounted && focused != null && focused != _windowActive) {
        setState(() => _windowActive = focused);
      }
    } catch (_) {
      // 忽略测试环境或不支持时的缺失实现
    }
  }

  @override
  void didChangeMetrics() {
    unawaited(_syncMaximized());
  }

  Future<void> _syncMaximized() async {
    try {
      final value = await DesktopTitleBar._channel.invokeMethod<bool>(
        'isMaximized',
      );
      if (mounted && value != null && value != _maximized) {
        setState(() => _maximized = value);
      }
    } catch (e) {
      debugPrint('[window] 同步窗口最大化状态失败: $e');
    }
  }

  void _onPointerDown(PointerDownEvent event) {
    if (event.buttons == kSecondaryMouseButton) {
      unawaited(
        DesktopTitleBar._channel
            .invokeMethod<void>('showSystemMenu')
            .catchError((Object e) {
              debugPrint('[window] 打开系统菜单失败: $e');
            }),
      );
      return;
    }
    if (event.buttons != kPrimaryMouseButton) return;
    _downPos = event.position;
    _dragging = false;
    final now = DateTime.now();
    if (now.difference(_lastTapAt) < const Duration(milliseconds: 300) &&
        (event.position - _lastTapPos).distance < 8) {
      _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
      _dragging = true;
      unawaited(_toggleMaximize());
    } else {
      _lastTapAt = now;
      _lastTapPos = event.position;
    }
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (_dragging || event.buttons != kPrimaryMouseButton) return;
    if ((event.position - _downPos).distance > 3) {
      _dragging = true;
      _startDrag();
    }
  }

  void _startDrag() {
    unawaited(
      DesktopTitleBar._channel.invokeMethod<void>('startDrag').catchError((
        Object e,
      ) {
        debugPrint('[window] 启动窗口拖拽失败: $e');
      }),
    );
  }

  Future<void> _toggleMaximize() async {
    try {
      await DesktopTitleBar._channel.invokeMethod<void>('toggleMaximize');
      await _syncMaximized();
    } catch (e) {
      debugPrint('[window] 切换最大化失败: $e');
    }
  }

  void _minimize() {
    unawaited(
      DesktopTitleBar._channel.invokeMethod<void>('minimize').catchError((
        Object e,
      ) {
        debugPrint('[window] 最小化失败: $e');
      }),
    );
  }

  void _close() {
    unawaited(
      DesktopTitleBar._channel.invokeMethod<void>('close').catchError((
        Object e,
      ) {
        debugPrint('[window] 关闭窗口失败: $e');
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.bg,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: Container(
          constraints: const BoxConstraints(minHeight: DesktopTitleBar.height),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.border, width: 0.6)),
          ),
          child: SizedBox(
            height: DesktopTitleBar.height,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Expanded(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: _onPointerDown,
                    onPointerMove: _onPointerMove,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                      ),
                      child: AnimatedOpacity(
                        opacity: _windowActive ? 1.0 : 0.58,
                        duration: AppMotion.of(context, AppMotion.quick),
                        curve: AppMotion.standard,
                        child: Row(
                          children: <Widget>[
                            Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.xs,
                                ),
                                border: Border.all(color: p.border, width: 0.5),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: Image.asset(
                                'assets/icon/app_icon.png',
                                width: 20,
                                height: 20,
                                fit: BoxFit.cover,
                              ),
                            ),
                            const SizedBox(width: AppSpace.sm),
                            Flexible(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  '理堂',
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: AppType.footnote,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                AnimatedOpacity(
                  opacity: _windowActive ? 1.0 : 0.58,
                  duration: AppMotion.of(context, AppMotion.quick),
                  curve: AppMotion.standard,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      _CaptionButton(
                        tooltip: '最小化',
                        icon: PhosphorIconsRegular.minus,
                        iconSize: 16,
                        onPressed: _minimize,
                      ),
                      _CaptionButton(
                        tooltip: _maximized ? '还原' : '最大化',
                        icon: _maximized
                            ? PhosphorIconsRegular.browsers
                            : PhosphorIconsRegular.square,
                        iconSize: _maximized ? 13 : 15,
                        onPressed: _toggleMaximize,
                      ),
                      _CaptionButton(
                        tooltip: '关闭',
                        icon: PhosphorIconsRegular.x,
                        iconSize: 16,
                        isClose: true,
                        onPressed: _close,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CaptionButton extends StatefulWidget {
  const _CaptionButton({
    required this.tooltip,
    required this.icon,
    required this.iconSize,
    required this.onPressed,
    this.isClose = false,
  });

  final String tooltip;
  final IconData icon;
  final double iconSize;
  final VoidCallback onPressed;
  final bool isClose;

  @override
  State<_CaptionButton> createState() => _CaptionButtonState();
}

class _CaptionButtonState extends State<_CaptionButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AppPressable(
        tooltip: widget.tooltip,
        focusable: false,
        highlight: !widget.isClose,
        pressedColor: widget.isClose ? p.danger : null,
        onTap: widget.onPressed,
        child: ColoredBox(
          color: widget.isClose && _hovered ? p.danger : Colors.transparent,
          child: SizedBox(
            width: 46,
            height: DesktopTitleBar.height,
            child: Center(
              child: Icon(
                widget.icon,
                size: widget.iconSize,
                color: widget.isClose && _hovered
                    ? Colors.white
                    : p.textSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
