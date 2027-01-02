import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/auth/cas_client.dart';
import '../../services/ext/ext_sso_helper.dart';
import '../../services/webview_env.dart';
import '../../widgets/app_progress.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/async_state.dart';

/// 通用隔离网页授权页面：拦截命中 [callbackPrefix] 的跳转并返回完整回调 URL。
class ExtWebAuthPage extends StatefulWidget {
  const ExtWebAuthPage({
    super.key,
    required this.initialUri,
    required this.callbackPrefix,
    required this.allowedHosts,
    this.title = '网页授权',
  });

  final Uri initialUri;
  final String callbackPrefix;
  final Set<String> allowedHosts;
  final String title;

  @override
  State<ExtWebAuthPage> createState() => _ExtWebAuthPageState();
}

class _ExtWebAuthPageState extends State<ExtWebAuthPage> {
  InAppWebViewController? _controller;
  bool _ready = false;
  bool _supported = false;
  bool _loading = true;
  bool _done = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    if (ExtSsoHelper.matchesCallbackPrefix(
      widget.initialUri,
      widget.callbackPrefix,
    )) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _handleCallbackIfMatched(widget.initialUri);
      });
      return;
    }
    if (!ExtSsoHelper.isAllowedNavigationUri(
      widget.initialUri,
      widget.allowedHosts,
    )) {
      setState(() {
        _ready = true;
        _loading = false;
        _error = '授权地址不在允许范围内，已阻止加载。';
      });
      return;
    }
    final ok = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _supported = ok;
      if (!ok) _loading = false;
    });
  }

  void _reload() {
    if (_done) return;
    if (_handleCallbackIfMatched(widget.initialUri) ||
        !ExtSsoHelper.isAllowedNavigationUri(
          widget.initialUri,
          widget.allowedHosts,
        )) {
      return;
    }
    setState(() {
      _error = null;
      _loading = true;
    });
    _controller?.loadUrl(
      urlRequest: URLRequest(url: WebUri.uri(widget.initialUri)),
    );
  }

  bool _handleCallbackIfMatched(Uri uri) {
    if (_done) return true;
    if (!ExtSsoHelper.matchesCallbackPrefix(uri, widget.callbackPrefix)) {
      return false;
    }
    _done = true;
    if (mounted) {
      Navigator.of(context).pop(uri.toString());
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          if (_supported)
            IconButton(
              icon: const Icon(PhosphorIconsRegular.arrowClockwise, size: 20),
              tooltip: '重新加载',
              onPressed: _reload,
            ),
        ],
      ),
      body: !_ready
          ? const Center(child: AppSpinner())
          : !_supported
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.xl),
                child: Text(
                  _error ??
                      (AppWebViewEnv.runtimeMissing
                          ? '系统缺少 Microsoft Edge WebView2 运行时，无法打开内置网页授权。'
                          : '当前设备暂不支持内置网页授权。'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.body,
                    color: p.textSecondary,
                  ),
                ),
              ),
            )
          : Stack(
              children: <Widget>[
                InAppWebView(
                  initialUrlRequest: URLRequest(
                    url: WebUri.uri(widget.initialUri),
                  ),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    useShouldOverrideUrlLoading: true,
                    supportMultipleWindows: false,
                  ),
                  webViewEnvironment: AppWebViewEnv.environment,
                  onWebViewCreated: (c) => _controller = c,
                  shouldOverrideUrlLoading: (controller, action) async {
                    final raw = action.request.url;
                    if (raw == null) return NavigationActionPolicy.CANCEL;
                    final uri = raw.uriValue;
                    if (_handleCallbackIfMatched(uri)) {
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (!ExtSsoHelper.isAllowedNavigationUri(
                      uri,
                      widget.allowedHosts,
                    )) {
                      return NavigationActionPolicy.CANCEL;
                    }
                    final upgraded = upgradeCasUrl(uri);
                    if (upgraded.toString() != uri.toString()) {
                      await controller.loadUrl(
                        urlRequest: URLRequest(url: WebUri.uri(upgraded)),
                      );
                      return NavigationActionPolicy.CANCEL;
                    }
                    return NavigationActionPolicy.ALLOW;
                  },
                  onLoadStart: (controller, url) {
                    if (mounted) {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                    }
                    if (url != null) {
                      _handleCallbackIfMatched(url.uriValue);
                    }
                  },
                  onLoadStop: (controller, url) {
                    if (url != null && _handleCallbackIfMatched(url.uriValue)) {
                      return;
                    }
                    if (mounted && !_done) {
                      setState(() => _loading = false);
                    }
                  },
                  onUpdateVisitedHistory: (controller, url, _) {
                    if (url != null) {
                      _handleCallbackIfMatched(url.uriValue);
                    }
                  },
                  onReceivedError: (controller, request, error) {
                    if (request.isForMainFrame != true || _done) return;
                    if (mounted) {
                      setState(() {
                        _loading = false;
                        _error = '授权页面加载失败，请检查网络后重试';
                      });
                    }
                  },
                ),
                if (_loading)
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: AppProgressBar(),
                  ),
                if (_error != null)
                  Positioned.fill(
                    child: ColoredBox(
                      color: p.bg,
                      child: AsyncStateView(
                        loading: false,
                        error: _error,
                        onRetry: _reload,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
