import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_palette.dart';
import '../../app_skin.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_asset_server.dart';
import '../../services/ext/ext_bridge.dart';
import '../../services/ext/ext_host.dart';
import '../../services/webview_env.dart';
import '../../widgets/app_motion.dart';
import '../../widgets/app_progress.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_toast.dart';
import '../qr_scan_page.dart';
import '../simple_web_page.dart';
import 'ext_native_blocks.dart';
import 'ext_native_view.dart';
import 'ext_web_auth_page.dart';

/// 嵌入式扩展沙箱视图：可直接用于独立详情页 [ExtViewPage]，也可嵌入主导航槽位。
class ExtEmbeddedView extends StatefulWidget {
  const ExtEmbeddedView({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtEmbeddedView> createState() => ExtEmbeddedViewState();
}

class ExtEmbeddedViewState extends State<ExtEmbeddedView> {
  static const String _webView2DownloadUrl =
      'https://developer.microsoft.com/microsoft-edge/webview2/#download-section';

  InAppWebViewController? _controller;
  Animation<double>? _routeAnim;
  bool _allowWebView = false;
  bool _envReady = false;
  bool _envSupported = false;
  bool _loading = true;
  bool _loopbackStarting = false;
  bool _loopbackScheduled = false;
  bool _loopbackStartFailed = false;
  Object? _lastThemeSignature;
  Object? _cachedHtmlKey;
  String? _cachedSdkScript;
  String? _cachedSandboxedHtml;
  Uint8List? _cachedSandboxedHtmlBytes;

  final Object _delegateToken = Object();

  ExtRecord? get _record => ExtHost.instance.findRecord(widget.pluginId);

  void _registerDelegate(String pluginId) {
    ExtHost.instance.registerNativeDelegate(
      pluginId,
      ExtNativeHostDelegate(
        token: _delegateToken,
        onToast: (msg) {
          if (mounted) AppToast.show(context, msg);
        },
        onOpenBrowser: _openBrowser,
        onOpenWebAuth: _openWebAuth,
        onScanQr: _scanQr,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    ExtHost.instance.assetServer.loopbackRevision.addListener(
      _onAssetServerChanged,
    );
    _registerDelegate(widget.pluginId);
    unawaited(_prepare());
  }

  void _onAssetServerChanged() {
    if (!mounted || !ExtHost.usesLoopbackAssetServer) return;
    final pkg = _record?.package;
    if (pkg == null || !pkg.isArchive) return;
    _loopbackStartFailed = false;
    _loading = true;
    final oldController = _controller;
    if (oldController != null) {
      ExtHost.instance.detachUiController(pkg.id, oldController);
      _controller = null;
    }
    setState(() {});
  }

  @override
  void didUpdateWidget(covariant ExtEmbeddedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginId != widget.pluginId) {
      final oldController = _controller;
      if (oldController != null) {
        ExtHost.instance.detachUiController(oldWidget.pluginId, oldController);
        _controller = null;
      }
      ExtHost.instance.unregisterNativeDelegate(
        oldWidget.pluginId,
        _delegateToken,
      );
      _registerDelegate(widget.pluginId);
      _loading = true;
      _loopbackStartFailed = false;
      unawaited(_ensureLoopbackIfNeeded());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRouteAnimation();
    final brightness = Theme.of(context).brightness;
    final p = context.palette;
    final skin = context.skin;
    final sig = (
      brightness,
      skin.id,
      skin.searchFilled,
      p.usstRed.toARGB32(),
      p.bg.toARGB32(),
      p.card.toARGB32(),
      p.surfaceMuted.toARGB32(),
      p.textPrimary.toARGB32(),
      p.border.toARGB32(),
      p.borderStrong.toARGB32(),
    );
    if (_lastThemeSignature != null && _lastThemeSignature != sig) {
      unawaited(_pushTheme());
    }
    _lastThemeSignature = sig;
  }

  void _syncRouteAnimation() {
    final route = ModalRoute.of(context);
    final anim = (route == null || route.isFirst) ? null : route.animation;
    if (identical(_routeAnim, anim)) {
      if (anim == null && !_allowWebView) {
        _allowWebView = true;
      }
      return;
    }
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = anim;
    if (anim == null) {
      _allowWebView = true;
      return;
    }
    anim.addStatusListener(_onRouteAnimStatus);
    _allowWebView = anim.status == AnimationStatus.completed;
  }

  void _onRouteAnimStatus(AnimationStatus status) {
    if (!mounted) return;
    final shouldShow = status == AnimationStatus.completed;
    if (shouldShow == _allowWebView) return;
    if (!shouldShow) {
      final c = _controller;
      if (c != null) {
        ExtHost.instance.detachUiController(widget.pluginId, c);
        _controller = null;
      }
      setState(() {
        _allowWebView = false;
        _loading = true;
      });
    } else {
      setState(() {
        _allowWebView = true;
        _loading = true;
      });
    }
  }

  @override
  void dispose() {
    ExtHost.instance.assetServer.loopbackRevision.removeListener(
      _onAssetServerChanged,
    );
    _routeAnim?.removeStatusListener(_onRouteAnimStatus);
    _routeAnim = null;
    final c = _controller;
    if (c != null) {
      ExtHost.instance.detachUiController(widget.pluginId, c);
    }
    ExtHost.instance.unregisterNativeDelegate(widget.pluginId, _delegateToken);
    super.dispose();
  }

  Future<void> _prepare() async {
    await ExtHost.instance.bootstrap();
    final ok = await AppWebViewEnv.ensureInitialized();
    if (ok) {
      await _ensureLoopbackIfNeeded();
    }
    if (!mounted) return;
    setState(() {
      _envReady = true;
      _envSupported = ok;
    });
  }

  void _scheduleLoopbackEnsure() {
    if (_loopbackStarting || _loopbackScheduled || _loopbackStartFailed) {
      return;
    }
    _loopbackScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loopbackScheduled = false;
      if (!mounted) return;
      unawaited(_ensureLoopbackIfNeeded());
    });
  }

  Future<void> _ensureLoopbackIfNeeded() async {
    final pkg = _record?.package;
    if (pkg == null ||
        !pkg.isArchive ||
        !ExtHost.usesLoopbackAssetServer ||
        ExtHost.instance.assetServer.isRunning ||
        _loopbackStarting) {
      return;
    }
    _loopbackStarting = true;
    try {
      await ExtHost.instance.ensureAssetServerStarted();
      _loopbackStartFailed = false;
    } catch (_) {
      // 标记失败，避免在 build 内无限重试。
      _loopbackStartFailed = true;
    } finally {
      _loopbackStarting = false;
      if (mounted) setState(() {});
    }
  }

  Future<String?> _scanQr() async {
    if (!mounted) return null;
    final record = _record;
    return Navigator.of(context).push<String>(
      appRoute<String>(
        (_) =>
            QrScanPage(title: record?.package.name ?? '扫码', hint: '扫描二维码以传回扩展'),
      ),
    );
  }

  Future<void> _openBrowser(
    Uri uri, {
    required String title,
    required bool external,
  }) async {
    if (external) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      appRoute<void>((_) => SimpleWebPage(title: title, url: uri.toString())),
    );
  }

  Future<String?> _openWebAuth(
    Uri uri, {
    required String callbackPrefix,
    required Set<String> allowedHosts,
    required String title,
  }) async {
    if (!mounted) return null;
    return Navigator.of(context).push<String>(
      appRoute<String>(
        (_) => ExtWebAuthPage(
          initialUri: uri,
          callbackPrefix: callbackPrefix,
          allowedHosts: allowedHosts,
          title: title,
        ),
      ),
    );
  }

  Map<String, dynamic> _themePayload(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    String hex(Color color) {
      final rgb = color.toARGB32() & 0x00FFFFFF;
      return '#${rgb.toRadixString(16).padLeft(6, '0')}';
    }

    return <String, dynamic>{
      'hostApiVersion': kExtHostApiVersion,
      'dark': Theme.of(context).brightness == Brightness.dark,
      'skin': <String, dynamic>{
        'id': skin.id,
        'name': skin.name,
        'usesMultiAccent': skin.usesMultiAccent,
        'cardBordered': skin.cardBordered,
        'navPillIndicator': skin.navPillIndicator,
        'searchFilled': skin.searchFilled,
      },
      'palette': <String, String>{
        'bg': hex(p.bg),
        'card': hex(p.card),
        'surfaceMuted': hex(p.surfaceMuted),
        'surfaceSubtle': hex(p.surfaceSubtle),
        'textPrimary': hex(p.textPrimary),
        'textSecondary': hex(p.textSecondary),
        'textMuted': hex(p.textMuted),
        'accent': hex(p.usstRed),
        'accentText': hex(p.usstRedText),
        'accentBg': hex(p.redTintBg),
        'border': hex(p.border),
        'borderStrong': hex(p.borderStrong),
        'divider': hex(p.divider),
        'danger': hex(p.danger),
        'success': hex(p.successText),
      },
    };
  }

  Future<void> _pushTheme() async {
    final c = _controller;
    if (c == null || !mounted) return;
    final data = _themePayload(context);
    try {
      await c.evaluateJavascript(
        source:
            'window.__litangDispatch && '
            'window.__litangDispatch("theme", ${jsonEncode(data)});',
      );
    } catch (_) {
      // 忽略页面尚未就绪或已销毁的情况
    }
  }

  Future<void> reload() async {
    final c = _controller;
    final pkg = _record?.package;
    final html = pkg?.uiHtml;
    if (c == null) {
      if (pkg != null &&
          pkg.isArchive &&
          ExtHost.usesLoopbackAssetServer &&
          !ExtHost.instance.assetServer.isRunning) {
        _loopbackStartFailed = false;
        await _ensureLoopbackIfNeeded();
      }
      return;
    }
    if (pkg == null || html == null) return;
    try {
      final handled = await c.evaluateJavascript(
        source:
            'Boolean(window.__litangDispatch && '
            'window.__litangDispatch("refresh", {}))',
      );
      if (handled == true || handled == 'true') {
        return;
      }
    } catch (_) {
      // 页面尚未就绪或脚本不支持软刷新时回退到整页重载
    }
    final origin = ExtHost.pluginOrigin(pkg.id);
    if (mounted) setState(() => _loading = true);
    if (pkg.isArchive) {
      if (ExtHost.usesLoopbackAssetServer) {
        _loopbackStartFailed = false;
        await ExtHost.instance.ensureAssetServerStarted();
        final entryUri = ExtHost.instance.assetServer.loopbackEntryUri(
          pkg,
          ExtEndpointSource.ui,
        );
        await c.loadUrl(urlRequest: URLRequest(url: entryUri));
      } else {
        final entryUri = ExtAssetServer.virtualEntryUri(
          pkg,
          ExtEndpointSource.ui,
          origin,
        );
        await c.loadUrl(urlRequest: URLRequest(url: entryUri));
      }
      return;
    }
    await c.loadData(
      data: ExtBridge.buildSandboxedHtml(
        html,
        sdkScript: ExtBridge.buildSdkScript(pkg, ExtEndpointSource.ui),
      ),
      baseUrl: origin,
      historyUrl: origin,
    );
  }

  Future<void> _openWebView2Download() async {
    final uri = Uri.tryParse(_webView2DownloadUrl);
    if (uri == null) return;
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) AppToast.show(context, '打开系统浏览器失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final record = _record;
    if (!_envReady) {
      return ColoredBox(
        color: p.bg,
        child: const Align(
          alignment: Alignment.topCenter,
          child: AppProgressBar(),
        ),
      );
    }
    if (record == null || !record.enabled) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(
            record == null ? '未找到该扩展，可能已被卸载' : '该扩展已停用，请先在扩展管理中启用',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
          ),
        ),
      );
    }
    if (record.package.isTheme) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(
            '该扩展为纯声明式主题皮肤，请在「设置 → 外观 → 界面风格」中切换',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
          ),
        ),
      );
    }
    final uiHtml = record.package.uiHtml;
    if (uiHtml == null || uiHtml.trim().isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(
            '该扩展仅包含后台脚本，没有交互界面',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
          ),
        ),
      );
    }
    if (!_envSupported) {
      final missingRuntime = AppWebViewEnv.runtimeMissing;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                missingRuntime
                    ? '系统缺少 Microsoft Edge WebView2 运行时，无法渲染扩展界面'
                    : '当前平台暂不支持运行扩展界面',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.body,
                  color: p.textSecondary,
                ),
              ),
              if (missingRuntime) ...<Widget>[
                const SizedBox(height: AppSpace.sm),
                TextButton(
                  onPressed: _openWebView2Download,
                  child: const Text('下载 WebView2 运行时'),
                ),
              ],
            ],
          ),
        ),
      );
    }

    if (!_allowWebView) {
      final isEntering = _routeAnim?.status == AnimationStatus.forward;
      return ColoredBox(
        color: p.bg,
        child: isEntering
            ? const Align(
                alignment: Alignment.topCenter,
                child: AppProgressBar(),
              )
            : const SizedBox.expand(),
      );
    }

    final pkg = record.package;
    final origin = ExtHost.pluginOrigin(pkg.id);
    final useLoopback = pkg.isArchive && ExtHost.usesLoopbackAssetServer;
    if (useLoopback && !ExtHost.instance.assetServer.isRunning) {
      if (_loopbackStartFailed) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.xxl),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  '本地资源服务启动失败，请重试',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.body,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.sm),
                TextButton(
                  onPressed: () {
                    setState(() => _loopbackStartFailed = false);
                    unawaited(_ensureLoopbackIfNeeded());
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        );
      }
      _scheduleLoopbackEnsure();
      return ColoredBox(
        color: p.bg,
        child: const Align(
          alignment: Alignment.topCenter,
          child: AppProgressBar(),
        ),
      );
    }
    _loopbackStartFailed = false;

    final useIntercept = !useLoopback && pkg.isArchive;
    final loopbackPrefix = useLoopback
        ? ExtHost.instance.assetServer.prefixUrlFor(pkg, ExtEndpointSource.ui)
        : null;
    final entryUri = useLoopback
        ? ExtHost.instance.assetServer.loopbackEntryUri(
            pkg,
            ExtEndpointSource.ui,
          )
        : ExtAssetServer.virtualEntryUri(pkg, ExtEndpointSource.ui, origin);
    final csp = pkg.isArchive
        ? ExtBridge.buildArchiveCsp(selfSource: loopbackPrefix ?? "'self'")
        : ExtBridge.pluginCsp;
    final htmlCacheKey = (
      pkg.id,
      pkg.sha256Fingerprint,
      useIntercept,
      loopbackPrefix,
    );
    if (_cachedHtmlKey != htmlCacheKey) {
      final sdk = ExtBridge.buildSdkScript(pkg, ExtEndpointSource.ui);
      final html = ExtBridge.buildSandboxedHtml(
        uiHtml,
        sdkScript: sdk,
        csp: csp,
      );
      _cachedHtmlKey = htmlCacheKey;
      _cachedSdkScript = sdk;
      _cachedSandboxedHtml = html;
      _cachedSandboxedHtmlBytes = useIntercept
          ? Uint8List.fromList(utf8.encode(html))
          : null;
    }
    final sdkScript = _cachedSdkScript!;
    final sandboxedHtml = _cachedSandboxedHtml!;
    final sandboxedHtmlBytes = _cachedSandboxedHtmlBytes;

    return Stack(
      children: <Widget>[
        InAppWebView(
          key: ValueKey<String>(
            'ext-webview-${pkg.id}-${pkg.sha256Fingerprint}-${loopbackPrefix ?? ''}',
          ),
          webViewEnvironment: AppWebViewEnv.environment,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            useShouldOverrideUrlLoading: true,
            useShouldInterceptRequest: useIntercept,
            supportMultipleWindows: false,
          ),
          initialUserScripts: UnmodifiableListView<UserScript>(<UserScript>[
            UserScript(
              source: sdkScript,
              injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            ),
          ]),
          shouldInterceptRequest: useIntercept && sandboxedHtmlBytes != null
              ? (controller, request) => ExtAssetServer.interceptPluginRequest(
                  package: pkg,
                  source: ExtEndpointSource.ui,
                  origin: origin,
                  sandboxedEntryBytes: sandboxedHtmlBytes,
                  requestUrl: request.url,
                  csp: csp,
                  method: request.method,
                )
              : null,
          onWebViewCreated: (controller) {
            _controller = controller;
            ExtHost.instance.attachUiController(pkg.id, controller);
            controller.addJavaScriptHandler(
              handlerName: 'litangBridge',
              callback: (args) async {
                final req = args.isNotEmpty && args.first is Map
                    ? (args.first as Map).map(
                        (k, v) => MapEntry(k.toString(), v),
                      )
                    : const <String, dynamic>{};
                final method = '${req['method'] ?? ''}';
                final rawParams = req['params'];
                final params = rawParams is Map
                    ? rawParams.map((k, v) => MapEntry(k.toString(), v))
                    : const <String, dynamic>{};
                final result = await ExtHost.instance.bridge.handleCall(
                  pkg,
                  ExtEndpointSource.ui,
                  method,
                  params,
                );
                if (method == 'host.info' &&
                    result['ok'] == true &&
                    result['data'] is Map &&
                    mounted) {
                  final info = Map<String, dynamic>.from(result['data'] as Map);
                  info['theme'] = _themePayload(this.context);
                  result['data'] = info;
                }
                return result;
              },
            );
            unawaited(
              (useLoopback || useIntercept)
                  ? controller.loadUrl(urlRequest: URLRequest(url: entryUri))
                  : controller.loadData(
                      data: sandboxedHtml,
                      baseUrl: origin,
                      historyUrl: origin,
                    ),
            );
          },
          onLoadStop: (controller, url) async {
            if (!mounted) return;
            await _pushTheme();
            if (!mounted) return;
            setState(() => _loading = false);
          },
          shouldOverrideUrlLoading: (controller, action) async {
            final uri = action.request.url;
            if (ExtHost.isAllowedPluginUri(
              uri,
              origin,
              allowedPrefix: loopbackPrefix,
            )) {
              return NavigationActionPolicy.ALLOW;
            }
            return NavigationActionPolicy.CANCEL;
          },
        ),
        Positioned.fill(
          child: IgnorePointer(
            ignoring: !_loading,
            child: AnimatedOpacity(
              opacity: _loading ? 1.0 : 0.0,
              duration: AppMotion.of(context, AppMotion.quick),
              curve: AppMotion.standard,
              child: ColoredBox(
                color: p.bg,
                child: const Align(
                  alignment: Alignment.topCenter,
                  child: AppProgressBar(),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 渲染已安装扩展 `uiHtml` 的独立沙箱页面。
class ExtViewPage extends StatefulWidget {
  const ExtViewPage({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtViewPage> createState() => _ExtViewPageState();
}

class _ExtViewPageState extends State<ExtViewPage> {
  final GlobalKey<ExtEmbeddedViewState> _viewKey =
      GlobalKey<ExtEmbeddedViewState>();

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final record = ExtHost.instance.findRecord(widget.pluginId);
    final title = record?.package.name ?? '扩展';

    if (record != null && record.package.isNativeUi) {
      return ValueListenableBuilder<ExtNativeUiState>(
        valueListenable: ExtHost.instance.nativeUiNotifier(widget.pluginId),
        builder: (context, state, _) {
          final page = state.pageForSlot(kExtNativeMainSlot);
          final effectiveTitle = (page != null && page.title.isNotEmpty)
              ? page.title
              : title;
          return Scaffold(
            backgroundColor: p.bg,
            appBar: AppBar(
              title: Text(effectiveTitle),
              actions: <Widget>[
                if (page != null)
                  for (final action in page.headerActions)
                    buildExtNativeHeaderAction(
                      context,
                      action,
                      (actionId, {value, payload}) => unawaited(
                        ExtHost.instance.dispatchNativeAction(
                          widget.pluginId,
                          actionId: actionId,
                          value: value,
                          payload: payload,
                        ),
                      ),
                    ),
              ],
            ),
            body: ExtNativeView(
              pluginId: widget.pluginId,
              showHeaderBar: false,
            ),
          );
        },
      );
    }

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(title),
        actions: <Widget>[
          if (record != null && record.enabled && record.package.hasWebUi)
            IconButton(
              icon: const Icon(PhosphorIconsRegular.arrowClockwise),
              iconSize: 20,
              tooltip: '重新加载',
              onPressed: () => unawaited(
                _viewKey.currentState?.reload() ?? Future<void>.value(),
              ),
            ),
        ],
      ),
      body: ExtEmbeddedView(key: _viewKey, pluginId: widget.pluginId),
    );
  }
}

/// 由原生界面通过 `ui.openWebPage` 推入的沙箱网页二级页（承载 `uiHtml`）。
class ExtWebSubPage extends StatefulWidget {
  const ExtWebSubPage({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtWebSubPage> createState() => _ExtWebSubPageState();
}

class _ExtWebSubPageState extends State<ExtWebSubPage> {
  final GlobalKey<ExtEmbeddedViewState> _viewKey =
      GlobalKey<ExtEmbeddedViewState>();
  late final ValueNotifier<ExtNativeUiState> _notifier;
  bool _popping = false;

  @override
  void initState() {
    super.initState();
    _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
    _notifier.addListener(_onStateChanged);
  }

  @override
  void dispose() {
    _notifier.removeListener(_onStateChanged);
    ExtHost.instance.clearNativeWebPage(widget.pluginId);
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted || _popping) return;
    if (_notifier.value.webPageTitle == null) {
      _popping = true;
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final record = ExtHost.instance.findRecord(widget.pluginId);
    return ValueListenableBuilder<ExtNativeUiState>(
      valueListenable: _notifier,
      builder: (context, state, _) {
        final title = state.webPageTitle ?? record?.package.name ?? '扩展';
        final isMobilePlatform =
            defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS;
        return Scaffold(
          backgroundColor: p.bg,
          appBar: AppBar(
            title: Text(title),
            actions: <Widget>[
              if (!isMobilePlatform &&
                  record != null &&
                  record.enabled &&
                  record.package.hasWebUi)
                IconButton(
                  icon: const Icon(PhosphorIconsRegular.arrowClockwise),
                  iconSize: 20,
                  tooltip: '重新加载',
                  onPressed: () => unawaited(
                    _viewKey.currentState?.reload() ?? Future<void>.value(),
                  ),
                ),
            ],
          ),
          body: ExtEmbeddedView(key: _viewKey, pluginId: widget.pluginId),
        );
      },
    );
  }
}
