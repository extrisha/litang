import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_palette.dart';
import '../data/auth/cas_client.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_toast.dart';
import '../widgets/cookie_web_view.dart';

/// 通用内嵌网页（如校园通知、学工一体化、学工系统）。
///
/// 需要登录的页面会跳转学校登录页，用户在页面里登录一次即可（WebView cookie 会保留）。
class SimpleWebPage extends StatefulWidget {
  const SimpleWebPage({
    super.key,
    required this.title,
    required this.url,
    this.cookies = const <CasCookie>[],
  });

  final String title;
  final String url;

  /// 打开前注入的 cookie（如学工登录态）。
  final List<CasCookie> cookies;

  @override
  State<SimpleWebPage> createState() => _SimpleWebPageState();
}

class _SimpleWebPageState extends State<SimpleWebPage> {
  final GlobalKey<CookieWebViewState> _webKey = GlobalKey<CookieWebViewState>();
  bool _keyHandlerAttached = false;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
  }

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (isTextInputFocused()) return false;
    final hw = HardwareKeyboard.instance;
    final isF5 =
        event.logicalKey == LogicalKeyboardKey.f5 &&
        !hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed;
    final isCtrlR =
        event.logicalKey == LogicalKeyboardKey.keyR &&
        hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed;
    if (!isF5 && !isCtrlR) return false;
    if (!isPageRouteTopmost(context) || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    _webKey.currentState?.reload();
    return true;
  }

  String get _activeUrl {
    final current = _webKey.currentState?.currentUrl;
    if (current != null && current.isNotEmpty) return current;
    return widget.url;
  }

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: _activeUrl));
    if (mounted) AppToast.show(context, '已复制链接');
  }

  Future<void> _openExternal() async {
    final uri = Uri.tryParse(_activeUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppToast.show(context, '未能打开系统浏览器');
      }
    } catch (e) {
      debugPrint('[simple_web] 打开外部浏览器失败: $e');
      if (mounted) AppToast.show(context, '打开系统浏览器失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final web = _webKey.currentState;
    final canBack = web?.canGoBack ?? false;
    final canForward = web?.canGoForward ?? false;

    return PopScope(
      canPop: !canBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canBack) {
          unawaited(_webKey.currentState?.goBack());
        }
      },
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(
          title: Text(widget.title),
          actions: <Widget>[
            if (AppMotion.isDesktop) ...<Widget>[
              IconButton(
                tooltip: '网页后退',
                icon: const Icon(PhosphorIconsRegular.caretLeft, size: 22),
                onPressed: canBack
                    ? () => unawaited(_webKey.currentState?.goBack())
                    : null,
              ),
              IconButton(
                tooltip: '网页前进',
                icon: const Icon(PhosphorIconsRegular.caretRight, size: 22),
                onPressed: canForward
                    ? () => unawaited(_webKey.currentState?.goForward())
                    : null,
              ),
            ],
            IconButton(
              tooltip: '刷新',
              icon: const Icon(PhosphorIconsRegular.arrowClockwise, size: 20),
              onPressed: () => _webKey.currentState?.reload(),
            ),
            IconButton(
              tooltip: '复制链接',
              icon: const Icon(PhosphorIconsRegular.link, size: 20),
              onPressed: _copyLink,
            ),
            IconButton(
              tooltip: '在浏览器打开',
              icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 20),
              onPressed: _openExternal,
            ),
          ],
        ),
        body: CookieWebView(
          key: _webKey,
          url: widget.url,
          cookies: widget.cookies,
          onNavigationChanged: () {
            if (mounted) setState(() {});
          },
        ),
      ),
    );
  }
}
