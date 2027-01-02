import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/chaoxing/web_cookie_bridge.dart';
import '../services/webview_env.dart';
import 'app_progress.dart';
import 'app_toast.dart';

/// 带 cookie 注入的通用内嵌网页（Android / iOS / Windows 统一走 `flutter_inappwebview`）。
class CookieWebView extends StatefulWidget {
  const CookieWebView({
    super.key,
    required this.url,
    this.cookies = const <CasCookie>[],
    this.html,
    this.onNavigationChanged,
  });

  final String url;
  final List<CasCookie> cookies;

  /// 已经抓到的 HTML。给了就直接渲染它（baseUrl 用 [url]），
  /// 用来绕开"某些站点在 WebView 里认不出 cookie、跳登录页"的问题。
  final String? html;

  /// 导航状态变化回调（供外层标题栏更新后退/前进按钮与当前 URL）。
  final VoidCallback? onNavigationChanged;

  @override
  State<CookieWebView> createState() => CookieWebViewState();
}

class CookieWebViewState extends State<CookieWebView> {
  static const String _webView2DownloadUrl =
      'https://developer.microsoft.com/microsoft-edge/webview2/#download-section';

  InAppWebViewController? _controller;
  bool _envReady = false;
  bool _envSupported = false;
  bool _loading = true;
  String? _error;
  late String _currentUrl = widget.url;
  bool _canGoBack = false;
  bool _canGoForward = false;

  String get currentUrl => _currentUrl;
  bool get canGoBack => _canGoBack;
  bool get canGoForward => _canGoForward;

  void reload() => _controller?.reload();

  Future<void> goBack() async {
    final c = _controller;
    if (c != null && await c.canGoBack()) {
      await c.goBack();
    }
  }

  Future<void> goForward() async {
    final c = _controller;
    if (c != null && await c.canGoForward()) {
      await c.goForward();
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final ok = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _envReady = true;
        _envSupported = false;
        _loading = false;
      });
      return;
    }
    if (widget.cookies.isNotEmpty && widget.url.isNotEmpty) {
      await WebCookieBridge.writeCasCookies(widget.cookies, widget.url);
    }
    if (!mounted) return;
    setState(() {
      _envReady = true;
      _envSupported = true;
    });
  }

  Future<void> _syncNavState(InAppWebViewController controller) async {
    try {
      final url = (await controller.getUrl())?.toString();
      final back = await controller.canGoBack();
      final forward = await controller.canGoForward();
      if (!mounted) return;
      final nextUrl = (url != null && url.isNotEmpty) ? url : _currentUrl;
      if (nextUrl != _currentUrl ||
          back != _canGoBack ||
          forward != _canGoForward) {
        setState(() {
          _currentUrl = nextUrl;
          _canGoBack = back;
          _canGoForward = forward;
        });
        widget.onNavigationChanged?.call();
      }
    } catch (e) {
      debugPrint('[webview] 同步导航状态失败: $e');
    }
  }

  Future<void> _openExternal(String rawUrl) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppToast.show(context, '未能打开系统浏览器');
      }
    } catch (e) {
      debugPrint('[webview] 打开外部浏览器失败: $e');
      if (mounted) AppToast.show(context, '打开系统浏览器失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!_envReady) {
      return const AppProgressBar();
    }
    if (!_envSupported) {
      return _buildUnsupportedView(p);
    }

    final initialHtml = widget.html;
    final hasHtml = initialHtml != null && initialHtml.isNotEmpty;
    final initialUrl = WebUri(widget.url);

    return Stack(
      children: <Widget>[
        InAppWebView(
          webViewEnvironment: AppWebViewEnv.environment,
          initialUrlRequest: hasHtml ? null : URLRequest(url: initialUrl),
          initialData: hasHtml
              ? InAppWebViewInitialData(
                  data: initialHtml,
                  baseUrl: initialUrl,
                  historyUrl: initialUrl,
                )
              : null,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            useShouldOverrideUrlLoading: true,
            supportMultipleWindows: false,
            mediaPlaybackRequiresUserGesture: false,
          ),
          onWebViewCreated: (controller) {
            _controller = controller;
          },
          onLoadStart: (controller, url) {
            if (!mounted) return;
            setState(() {
              _loading = true;
              _error = null;
              if (url != null && url.toString().isNotEmpty) {
                _currentUrl = url.toString();
              }
            });
            widget.onNavigationChanged?.call();
          },
          onLoadStop: (controller, url) async {
            if (!mounted) return;
            setState(() => _loading = false);
            await _syncNavState(controller);
          },
          onUpdateVisitedHistory: (controller, url, isReload) async {
            await _syncNavState(controller);
          },
          onReceivedError: (controller, request, error) {
            if (!mounted) return;
            if (request.isForMainFrame ?? true) {
              debugPrint('[webview] 页面加载失败: ${error.description}');
              setState(() {
                _loading = false;
                _error = '页面加载失败，请检查网络后重试';
              });
            }
          },
          shouldOverrideUrlLoading: (controller, navigationAction) async {
            final uri = navigationAction.request.url;
            if (uri == null) return NavigationActionPolicy.CANCEL;
            final scheme = uri.scheme.toLowerCase();
            if (scheme == 'http' ||
                scheme == 'https' ||
                scheme == 'about' ||
                scheme == 'data' ||
                scheme == 'blob') {
              return NavigationActionPolicy.ALLOW;
            }
            // 拦截非 http/https 协议（如 tel:, mailto:, intent:// 等），交给外部系统处理
            if (await canLaunchUrl(uri)) {
              try {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              } catch (e) {
                debugPrint('[webview] 打开外部协议失败: $e');
              }
            }
            return NavigationActionPolicy.CANCEL;
          },
        ),
        if (_loading) const AppProgressBar(),
        if (_error != null)
          Positioned.fill(
            child: ColoredBox(
              color: p.card,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.xxl),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.body,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                      OutlinedButton.icon(
                        onPressed: reload,
                        icon: const Icon(
                          PhosphorIconsRegular.arrowClockwise,
                          size: 18,
                        ),
                        label: const Text('重试'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildUnsupportedView(AppPalette p) {
    final uri = Uri.tryParse(widget.url);
    final canOpenExternally =
        uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    final missingRuntime = AppWebViewEnv.runtimeMissing;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              missingRuntime
                  ? '系统缺少 Microsoft Edge WebView2 运行时，无法在应用内打开网页'
                  : '当前平台暂不支持内嵌网页',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
            ),
            if (canOpenExternally) ...<Widget>[
              const SizedBox(height: AppSpace.md),
              OutlinedButton.icon(
                onPressed: () => _openExternal(widget.url),
                icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 18),
                label: const Text('在浏览器中打开'),
              ),
            ],
            if (missingRuntime) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              TextButton(
                onPressed: () => _openExternal(_webView2DownloadUrl),
                child: const Text('下载 WebView2 运行时'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 把 [cookies] 注入内嵌 WebView 的 Cookie 存储（支持父域 `Domain` 与 `httpOnly`）。
Future<int> injectWebViewCookies(List<CasCookie> cookies, String targetUrl) =>
    WebCookieBridge.writeCasCookies(cookies, targetUrl);
