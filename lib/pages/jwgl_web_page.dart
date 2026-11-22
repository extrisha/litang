import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/chaoxing/web_cookie_bridge.dart';
import '../services/webview_env.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_toast.dart';

/// 免密进入教务系统网页版：先注入当前会话 cookie，再打开 jwglxt 首页。
class JwglWebPage extends StatefulWidget {
  const JwglWebPage({super.key});

  static const String homeUrl =
      'https://jwgl.usst.edu.cn/jwglxt/xtgl/index_initMenu.html?jsdm=xs';

  /// 仅允许教务系统与校内认证域名的导航，防止在教务宿主内打开外部恶意网页
  static bool isAllowedUrl(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'jwgl.usst.edu.cn' ||
        host == 'ids6.usst.edu.cn' ||
        host.endsWith('.usst.edu.cn');
  }

  @override
  State<JwglWebPage> createState() => _JwglWebPageState();
}

class _JwglWebPageState extends State<JwglWebPage> {
  InAppWebViewController? _controller;
  bool _ready = false;
  bool _supported = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    final envOk = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    if (!envOk) {
      setState(() {
        _ready = true;
        _supported = false;
        _loading = false;
      });
      return;
    }

    final client = JwglAuth.instance.client;
    if (client == null) {
      setState(() {
        _ready = true;
        _supported = true;
        _loading = false;
        _error = '登录状态已失效，请回 App 重新登录';
      });
      return;
    }

    await WebCookieBridge.writeCasCookies(
      client.jar.cookies,
      JwglWebPage.homeUrl,
    );
    if (!mounted) return;
    setState(() {
      _ready = true;
      _supported = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('教务系统'),
        actions: <Widget>[
          if (_controller != null)
            IconButton(
              tooltip: '刷新',
              icon: const Icon(Icons.refresh, size: 20),
              onPressed: () => _controller?.reload(),
            ),
        ],
      ),
      body: !_ready
          ? const AppProgressBar()
          : !_supported
          ? _unsupportedFallback()
          : Stack(
              children: <Widget>[
                if (_error == null)
                  InAppWebView(
                    webViewEnvironment: AppWebViewEnv.environment,
                    initialUrlRequest: URLRequest(
                      url: WebUri(JwglWebPage.homeUrl),
                    ),
                    initialSettings: InAppWebViewSettings(
                      javaScriptEnabled: true,
                      useShouldOverrideUrlLoading: true,
                      supportMultipleWindows: false,
                    ),
                    onWebViewCreated: (controller) {
                      _controller = controller;
                      if (mounted) setState(() {});
                    },
                    onLoadStart: (controller, url) {
                      if (mounted) setState(() => _loading = true);
                    },
                    onLoadStop: (controller, url) {
                      if (mounted) setState(() => _loading = false);
                    },
                    onReceivedError: (controller, request, error) {
                      if (!mounted) return;
                      if (request.isForMainFrame ?? true) {
                        setState(() {
                          _loading = false;
                          _error = '页面加载失败：${error.description}';
                        });
                      }
                    },
                    shouldOverrideUrlLoading: (controller, action) async {
                      final uri = action.request.url;
                      if (uri == null) return NavigationActionPolicy.CANCEL;
                      final url = uri.toString();
                      if (JwglWebPage.isAllowedUrl(url)) {
                        return NavigationActionPolicy.ALLOW;
                      }
                      // 外部链接或非校内域名：在系统外部浏览器中安全打开，防止在教务宿主内钓鱼或会话泄露
                      if (uri.scheme == 'http' || uri.scheme == 'https') {
                        try {
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        } catch (e) {
                          debugPrint('[jwgl_web] 打开外部链接失败: $e');
                        }
                      }
                      return NavigationActionPolicy.CANCEL;
                    },
                  ),
                if (_loading) const AppProgressBar(),
                if (_error != null)
                  Positioned.fill(
                    child: ColoredBox(color: p.card, child: _message(_error!)),
                  ),
              ],
            ),
    );
  }

  Widget _unsupportedFallback() {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              AppWebViewEnv.runtimeMissing
                  ? '系统缺少 Microsoft Edge WebView2 运行时，无法在应用内打开教务系统'
                  : '当前平台暂不支持内嵌教务网页',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
            ),
            const SizedBox(height: AppSpace.md),
            OutlinedButton.icon(
              onPressed: () async {
                final uri = Uri.parse(JwglWebPage.homeUrl);
                try {
                  final ok = await launchUrl(
                    uri,
                    mode: LaunchMode.externalApplication,
                  );
                  if (!ok && mounted) {
                    AppToast.show(context, '未能打开系统浏览器');
                  }
                } catch (e) {
                  debugPrint('[jwgl_web] 打开外部浏览器失败: $e');
                  if (mounted) AppToast.show(context, '打开系统浏览器失败');
                }
              },
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: const Text('在浏览器中打开'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _message(String text) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
        ),
      ),
    );
  }
}
