import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/app_exception.dart';
import '../../data/auth/cas_client.dart';
import '../../data/ecard/ecard_auth.dart';
import '../../data/ecard/ecard_config.dart';
import '../../data/ecard/ecard_session_store.dart';
import '../../services/webview_env.dart';
import '../../widgets/app_progress.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_toast.dart';

/// 校园卡统一身份认证兜底页：仅在 CAS 静默授权不可用时打开，
/// 拦截 `sso/oauth2/magcallback` 提取一次性 `code` 后立即关闭。
class EcardOAuthWebPage extends StatefulWidget {
  const EcardOAuthWebPage({super.key, required this.config});

  final EcardConfig config;

  @override
  State<EcardOAuthWebPage> createState() => _EcardOAuthWebPageState();
}

class _EcardOAuthWebPageState extends State<EcardOAuthWebPage> {
  InAppWebViewController? _controller;
  late final Uri _authorizeUri;
  bool _ready = false;
  bool _supported = false;
  bool _loading = true;
  bool _finishing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _authorizeUri = widget.config.buildAuthorizeUri(
      EcardSessionStore.generateUuidV4(),
    );
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final ok = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _supported = ok;
      if (!ok) _loading = false;
    });
  }

  Future<void> _handleCallbackIfMatched(Uri uri) async {
    if (_finishing) return;
    final code = widget.config.extractOAuthCode(uri);
    if (code == null) return;
    _finishing = true;
    if (mounted) setState(() => _loading = true);
    try {
      await EcardAuth.instance.completeWebOAuth(code);
      if (mounted) Navigator.of(context).pop(true);
    } on AppException catch (e) {
      _finishing = false;
      if (mounted) {
        setState(() => _loading = false);
        AppToast.show(context, e.message);
      }
    } catch (_) {
      _finishing = false;
      if (mounted) {
        setState(() => _loading = false);
        AppToast.show(context, '校园卡授权失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('统一身份认证'),
        actions: <Widget>[
          if (_supported)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '重新加载',
              onPressed: () {
                setState(() {
                  _error = null;
                  _loading = true;
                });
                _controller?.loadUrl(
                  urlRequest: URLRequest(url: WebUri.uri(_authorizeUri)),
                );
              },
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
                  '当前设备暂不支持内置网页认证，请先在「我的」登录教务账号后重试。',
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
                  initialUrlRequest: URLRequest(url: WebUri.uri(_authorizeUri)),
                  initialSettings: InAppWebViewSettings(
                    javaScriptEnabled: true,
                    domStorageEnabled: true,
                    useShouldOverrideUrlLoading: true,
                  ),
                  webViewEnvironment: AppWebViewEnv.environment,
                  onWebViewCreated: (c) => _controller = c,
                  shouldOverrideUrlLoading: (controller, action) async {
                    final raw = action.request.url;
                    if (raw == null) return NavigationActionPolicy.ALLOW;
                    final uri = raw.uriValue;
                    if (widget.config.extractOAuthCode(uri) != null) {
                      unawaited(_handleCallbackIfMatched(uri));
                      return NavigationActionPolicy.CANCEL;
                    }
                    if (!widget.config.isAllowedOAuthUri(uri)) {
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
                      unawaited(_handleCallbackIfMatched(url.uriValue));
                    }
                  },
                  onLoadStop: (controller, url) {
                    if (mounted && !_finishing) {
                      setState(() => _loading = false);
                    }
                  },
                  onReceivedError: (controller, request, error) {
                    if (request.isForMainFrame != true || _finishing) return;
                    if (mounted) {
                      setState(() {
                        _loading = false;
                        _error = '认证页面加载失败（${error.description}）';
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
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpace.xl),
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
                              FilledButton(
                                onPressed: () {
                                  setState(() {
                                    _error = null;
                                    _loading = true;
                                  });
                                  _controller?.loadUrl(
                                    urlRequest: URLRequest(
                                      url: WebUri.uri(_authorizeUri),
                                    ),
                                  );
                                },
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
