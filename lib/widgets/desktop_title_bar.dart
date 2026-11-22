import 'dart:async';

import 'package:flutter/gestures.dart'
    show kPrimaryMouseButton, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_pressable.dart';

/// Windows 桌面端根壳：为位于 `Navigator` 外层的 [DesktopTitleBar] 提供整窗范围的
/// `Overlay`，避免标题栏按钮 `Tooltip` 悬停时触发 `No Overlay widget found`。
class DesktopWindowFrame extends StatefulWidget {
  const DesktopWindowFrame({super.key, required this.child});

  final Widget child;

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
  void didUpdateWidget(covariant DesktopWindowFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.child != widget.child) {
      _entry.markNeedsBuild();
    }
  }

  @override
  void dispose() {
    _entry.remove();
    _entry.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Overlay(initialEntries: <OverlayEntry>[_entry]);
  }
}

/// Windows 无边框一体化标题栏（类似 Antigravity / VS Code 风格）。
///
/// 通过 `litang/window` 通道对接原生 Win32 拖拽、最小化、最大化/还原、关闭。
class DesktopTitleBar extends StatefulWidget {
  const DesktopTitleBar({super.key});

  static const double height = 38;
  static const MethodChannel _channel = MethodChannel('litang/window');

  @override
  State<DesktopTitleBar> createState() => _DesktopTitleBarState();
}

class _DesktopTitleBarState extends State<DesktopTitleBar>
    with WidgetsBindingObserver {
  bool _maximized = false;
  DateTime _lastTapAt = DateTime.fromMillisecondsSinceEpoch(0);
  Offset _lastTapPos = Offset.zero;
  Offset _downPos = Offset.zero;
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_syncMaximized());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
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
      color: p.card,
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.25,
        child: Container(
          constraints: const BoxConstraints(minHeight: DesktopTitleBar.height),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: p.border, width: 0.6)),
          ),
          child: Row(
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
                    child: Row(
                      children: <Widget>[
                        Container(
                          width: 20,
                          height: 20,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: p.usstRed,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                          ),
                          child: const FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '理',
                              style: TextStyle(
                                fontSize: AppType.caption2,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                                height: 1,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Text(
                          '理堂',
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _CaptionButton(
                tooltip: '最小化',
                icon: Icons.remove_rounded,
                iconSize: 16,
                onPressed: _minimize,
              ),
              _CaptionButton(
                tooltip: _maximized ? '还原' : '最大化',
                icon: _maximized
                    ? Icons.filter_none_rounded
                    : Icons.crop_square_rounded,
                iconSize: _maximized ? 13 : 15,
                onPressed: _toggleMaximize,
              ),
              _CaptionButton(
                tooltip: '关闭',
                icon: Icons.close_rounded,
                iconSize: 16,
                isClose: true,
                onPressed: _close,
              ),
            ],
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
