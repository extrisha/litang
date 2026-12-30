import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../data/auth/jwgl_auth.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../data/ext/ext_store.dart';
import '../webview_env.dart';
import 'ext_asset_server.dart';
import 'ext_bridge.dart';
import 'ext_notifications.dart';
import 'ext_sso_helper.dart';

/// 原生 UI 挂载上下文回调：由活跃的 [ExtNativeView] / [ExtNativeDetailPage] 注册，
/// 供 Worker 在前台交互期间触发轻提示或打开内嵌网页。
class ExtNativeHostDelegate {
  const ExtNativeHostDelegate({
    required this.token,
    required this.onToast,
    required this.onOpenBrowser,
    this.onOpenWebAuth,
    this.onScanQr,
    this.onConfirm,
    this.onOpenMain,
    this.onOpenDetail,
    this.onOpenSheet,
    this.onOpenWebPage,
  });

  final Object token;
  final void Function(String message) onToast;
  final Future<void> Function(
    Uri uri, {
    required String title,
    required bool external,
  })
  onOpenBrowser;
  final Future<String?> Function(
    Uri uri, {
    required String callbackPrefix,
    required Set<String> allowedHosts,
    required String title,
  })?
  onOpenWebAuth;
  final Future<String?> Function()? onScanQr;
  final Future<bool> Function({
    required String title,
    String? message,
    required String confirmLabel,
    required String cancelLabel,
    required ExtNativeTone tone,
  })?
  onConfirm;
  final VoidCallback? onOpenMain;
  final VoidCallback? onOpenDetail;
  final VoidCallback? onOpenSheet;
  final VoidCallback? onOpenWebPage;
}

/// 外置扩展运行时宿主：
/// - 冷启动加载并解析已安装的 `.ltplug`
/// - 管理启用中且含 `workerHtml` 的 `HeadlessInAppWebView` 生命周期
/// - 协调 `worker` ↔ `ui` 内存总线与原生界面状态
class ExtHost {
  ExtHost._();

  static final ExtHost instance = ExtHost._();

  final ValueNotifier<List<ExtRecord>> records = ValueNotifier<List<ExtRecord>>(
    const <ExtRecord>[],
  );

  final Map<String, HeadlessInAppWebView> _workers =
      <String, HeadlessInAppWebView>{};
  final Map<String, InAppWebViewController> _workerControllers =
      <String, InAppWebViewController>{};
  final Set<String> _loadedWorkers = <String>{};
  final Map<String, int> _workerGenerations = <String, int>{};
  final Map<String, Future<void>> _startingWorkers = <String, Future<void>>{};
  final Map<String, InAppWebViewController> _uiControllers =
      <String, InAppWebViewController>{};
  final Map<String, int> _timerIntervals = <String, int>{};
  final Map<String, Timer> _timers = <String, Timer>{};
  final Map<String, ValueNotifier<ExtNativeUiState>> _nativeUiStates =
      <String, ValueNotifier<ExtNativeUiState>>{};
  final Map<String, Map<String, String>> _mountedNativeSlots =
      <String, Map<String, String>>{};
  final Map<String, List<ExtNativeHostDelegate>> _nativeDelegates =
      <String, List<ExtNativeHostDelegate>>{};

  bool _bootstrapped = false;
  bool _isPaused = false;
  bool _authListening = false;
  bool _lastAuthLoggedIn = false;
  String _lastAuthStudentId = '';
  Future<void>? _bootstrapping;
  Future<void> _permissionQueue = Future<void>.value();

  @visibleForTesting
  void Function(String pluginId, String event, Map<String, dynamic> data)?
  debugEventObserver;

  late final ExtAssetServer assetServer = ExtAssetServer(
    packageLookup: (id) {
      final record = findRecord(id);
      if (record == null || !record.enabled) return null;
      return record.package;
    },
  );

  /// iOS WKWebView 不支持 `shouldInterceptRequest` 拦截 HTTPS，对多文件 ZIP 扩展使用本地回环服务。
  static bool get usesLoopbackAssetServer =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  Future<void> ensureAssetServerStarted() => assetServer.ensureStarted();

  late final ExtBridge bridge = ExtBridge(
    isPermissionGrantedOverride: isPermissionGranted,
    busPostOverride: _deliverBusMessage,
    timerSetOverride: _setPluginTimer,
    timerClearOverride: _clearPluginTimer,
    uiRenderOverride: _handleUiRender,
    uiOpenDetailOverride: _handleUiOpenDetail,
    uiCloseDetailOverride: _handleUiCloseDetail,
    uiOpenSheetOverride: _handleUiOpenSheet,
    uiCloseSheetOverride: _handleUiCloseSheet,
    uiOpenMainOverride: _handleUiOpenMain,
    uiOpenWebPageOverride: _handleUiOpenWebPage,
    uiCloseWebPageOverride: _handleUiCloseWebPage,
    isNativeUiActiveOverride: isNativeUiActive,
    toastForPluginOverride: _handleNativeToast,
    openBrowserForPluginOverride: _handleNativeBrowserOpen,
    webAuthForPluginOverride: _handleNativeWebAuth,
    scanQrForPluginOverride: _handleScanQr,
    uiConfirmOverride: _handleNativeConfirm,
  );

  @visibleForTesting
  bool get hasActiveTimers => _timers.isNotEmpty;

  @visibleForTesting
  int? timerIntervalOf(String pluginId) => _timerIntervals[pluginId];

  @visibleForTesting
  Future<void> debugReset() async {
    // ignore: invalid_use_of_visible_for_testing_member
    ExtStore.instance.debugReset();
    if (_authListening) {
      JwglAuth.instance.removeListener(_onJwglAuthChanged);
      _authListening = false;
    }
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _timerIntervals.clear();
    for (final id in _workers.keys.toList()) {
      await _disposeWorker(id);
    }
    _loadedWorkers.clear();
    _workerGenerations.clear();
    _startingWorkers.clear();
    await assetServer.stop();
    ExtAssetServer.clearStaticCache();
    _uiControllers.clear();
    for (final n in _nativeUiStates.values) {
      n.value = const ExtNativeUiState();
      n.dispose();
    }
    _nativeUiStates.clear();
    _mountedNativeSlots.clear();
    _nativeDelegates.clear();
    debugEventObserver = null;
    records.value = const <ExtRecord>[];
    _bootstrapped = false;
    _isPaused = false;
    _lastAuthLoggedIn = false;
    _lastAuthStudentId = '';
    _bootstrapping = null;
    ExtSsoHelper.clearCachedCookies();
  }

  static WebUri pluginOrigin(String pluginId) =>
      WebUri('https://$pluginId.plugin.litang.invalid/');

  /// 放行当前扩展虚拟源、iOS 回环隔离前缀，以及 Windows WebView2 `NavigateToString` 使用的 `about:blank`。
  static bool isAllowedPluginUri(
    WebUri? uri,
    WebUri origin, {
    String? allowedPrefix,
  }) {
    if (uri == null) return false;
    if (allowedPrefix != null && allowedPrefix.isNotEmpty) {
      return uri.toString().startsWith(allowedPrefix);
    }
    if (uri.host == origin.host) return true;
    return uri.toString().toLowerCase() == 'about:blank';
  }

  Future<void> bootstrap() {
    if (_bootstrapped) return Future<void>.value();
    return _bootstrapping ??= _bootstrapInternal().whenComplete(() {
      _bootstrapping = null;
    });
  }

  Future<void> _bootstrapInternal() async {
    try {
      if (!_authListening) {
        _authListening = true;
        _lastAuthLoggedIn = JwglAuth.instance.isLoggedIn;
        _lastAuthStudentId = JwglAuth.instance.activeAccount;
        JwglAuth.instance.addListener(_onJwglAuthChanged);
      }
      await ExtStore.instance.seedBundledExtensions();
      final loaded = await ExtStore.instance.loadAll();
      records.value = List<ExtRecord>.unmodifiable(loaded);
      _bootstrapped = true;

      if (!AppWebViewEnv.isSupported) return;
      final needsWorker = loaded.any((r) => r.enabled && r.package.hasWorker);
      if (!needsWorker) return;

      final envOk = await AppWebViewEnv.ensureInitialized();
      if (!envOk) return;
      final toStart = <ExtPackage>[
        for (final record in loaded)
          if (record.enabled && record.package.hasWorker) record.package,
      ];
      // 有界并发（每次最多 2 个 Worker），兼顾多插件冷启速度与 WebView 内存峰值。
      const maxConcurrency = 2;
      for (var i = 0; i < toStart.length; i += maxConcurrency) {
        final end = (i + maxConcurrency) < toStart.length
            ? i + maxConcurrency
            : toStart.length;
        await Future.wait(<Future<void>>[
          for (var j = i; j < end; j++) _startWorker(toStart[j]),
        ]);
      }
    } catch (e) {
      debugPrint('[ext] 扩展宿主启动失败: ${e.runtimeType}');
    }
  }

  Future<ExtInstallResult> installFromFileWithResult(
    File sourceFile, {
    Set<ExtPermission>? grantedHighRiskPermissions,
    ExtPackage? preverifiedPreview,
  }) async {
    final result = await ExtStore.instance.installFileWithResult(
      sourceFile,
      grantedHighRiskPermissions: grantedHighRiskPermissions,
      preverifiedPreview: preverifiedPreview,
    );
    await _applyInstalledRecord(result);
    return result;
  }

  Future<ExtInstallResult> installFromBytesWithResult(
    Uint8List rawBytes, {
    Set<ExtPermission>? grantedHighRiskPermissions,
    ExtPackage? preverifiedPreview,
  }) async {
    final result = await ExtStore.instance.installBytesWithResult(
      rawBytes,
      grantedHighRiskPermissions: grantedHighRiskPermissions,
      preverifiedPreview: preverifiedPreview,
    );
    await _applyInstalledRecord(result);
    return result;
  }

  Future<ExtInstallResult> installFromJsonWithResult(
    String rawJson, {
    Set<ExtPermission>? grantedHighRiskPermissions,
  }) async {
    final result = await ExtStore.instance.installWithResult(
      rawJson,
      grantedHighRiskPermissions: grantedHighRiskPermissions,
    );
    await _applyInstalledRecord(result);
    return result;
  }

  Future<void> _applyInstalledRecord(ExtInstallResult result) async {
    final record = result.record;
    final next = List<ExtRecord>.of(records.value)
      ..removeWhere((r) => r.id == record.id)
      ..add(record);
    next.sort((a, b) => a.installedAt.compareTo(b.installedAt));
    records.value = List<ExtRecord>.unmodifiable(next);

    if (result.changed) {
      assetServer.invalidate(
        record.id,
        unpackedRootPath: record.package.unpackedRootPath,
      );
      await _disposeWorker(record.id);
      if (record.enabled &&
          record.package.hasWorker &&
          AppWebViewEnv.isSupported) {
        if (await AppWebViewEnv.ensureInitialized()) {
          await _startWorker(record.package);
        }
      }
    } else if (record.enabled &&
        record.package.hasWorker &&
        !_workers.containsKey(record.id) &&
        !_startingWorkers.containsKey(record.id) &&
        AppWebViewEnv.isSupported) {
      if (await AppWebViewEnv.ensureInitialized()) {
        await _startWorker(record.package);
      }
    }
  }

  Future<ExtRecord> installFromJson(String rawJson) async {
    final result = await installFromJsonWithResult(rawJson);
    return result.record;
  }

  bool isPermissionGranted(String pluginId, ExtPermission permission) =>
      findRecord(pluginId)?.isPermissionGranted(permission) ?? false;

  Future<void> setHighRiskPermission(
    String id,
    ExtPermission permission,
    bool granted,
  ) {
    // 连续切换不同开关时，在上次写入完成后再读取授权集。
    final update = _permissionQueue.then((_) async {
      final record = findRecord(id);
      if (record == null ||
          !permission.isHighRisk ||
          !record.package.hasPermission(permission)) {
        return;
      }
      final next = record.grantedHighRiskPermissions.toSet();
      if (granted) {
        next.add(permission);
      } else {
        next.remove(permission);
      }
      await ExtStore.instance.setHighRiskPermissions(id, next);
      records.value = List<ExtRecord>.unmodifiable([
        for (final current in records.value)
          if (current.id == id)
            current.copyWith(grantedHighRiskPermissions: Set.unmodifiable(next))
          else
            current,
      ]);
    });
    _permissionQueue = update.catchError((Object _) {});
    return update;
  }

  Future<void> setEnabled(String id, bool enabled) async {
    await ExtStore.instance.setEnabled(id, enabled);
    ExtPackage? pkg;
    final next = <ExtRecord>[
      for (final r in records.value)
        if (r.id == id)
          (() {
            pkg = r.package;
            return r.copyWith(enabled: enabled);
          })()
        else
          r,
    ];
    records.value = List<ExtRecord>.unmodifiable(next);

    if (!enabled) {
      await _disposeWorker(id);
      await ExtNotifications.instance.cancelForPlugin(id);
    } else if (pkg != null && pkg!.hasWorker && AppWebViewEnv.isSupported) {
      if (await AppWebViewEnv.ensureInitialized()) {
        await _startWorker(pkg!);
      }
    }
  }

  Future<void> uninstall(String id) async {
    final existingRoot = findRecord(id)?.package.unpackedRootPath;
    assetServer.invalidate(id, unpackedRootPath: existingRoot);
    await _disposeWorker(id);
    await ExtNotifications.instance.cancelForPlugin(id);
    await ExtStore.instance.uninstall(id);
    records.value = List<ExtRecord>.unmodifiable(
      records.value.where((r) => r.id != id).toList(),
    );
  }

  ExtRecord? findRecord(String id) {
    for (final r in records.value) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// 返回当前正在接管指定主导航槽位（如 `nav.slot3`）的已启用扩展。
  ExtRecord? activeNavSlotRecord(String slot) {
    for (final r in records.value) {
      if (r.enabled && r.package.hasUi && r.package.navSlot?.slot == slot) {
        return r;
      }
    }
    return null;
  }

  bool hasNavSlotOverride(String slot) => activeNavSlotRecord(slot) != null;

  /// 返回声明了指定嵌入式卡片槽位（如 `life.cards`）的已启用原生扩展。
  List<ExtRecord> activeCardSlotRecords(String slot) {
    return <ExtRecord>[
      for (final r in records.value)
        if (r.enabled &&
            r.package.isNativeUi &&
            r.package.hasWorker &&
            r.package.cardSlots.contains(slot))
          r,
    ];
  }

  /// 返回已启用的主题扩展列表。
  List<ExtRecord> activeThemeRecords() {
    return <ExtRecord>[
      for (final r in records.value)
        if (r.enabled && r.package.isTheme) r,
    ];
  }

  /// 查找指定 ID 的已启用主题扩展。
  ExtRecord? findActiveThemeRecord(String pluginId) {
    for (final r in records.value) {
      if (r.enabled && r.id == pluginId && r.package.isTheme) return r;
    }
    return null;
  }

  /// 获取或创建指定扩展的原生 UI 状态监听器。
  ValueNotifier<ExtNativeUiState> nativeUiNotifier(String pluginId) {
    return _nativeUiStates.putIfAbsent(
      pluginId,
      () => ValueNotifier<ExtNativeUiState>(const ExtNativeUiState()),
    );
  }

  @visibleForTesting
  void setNativeUiStateForTesting(String pluginId, ExtNativeUiState state) {
    nativeUiNotifier(pluginId).value = state;
  }

  bool isNativeUiActive(String pluginId) {
    final list = _nativeDelegates[pluginId];
    return list != null && list.isNotEmpty;
  }

  void registerNativeDelegate(String pluginId, ExtNativeHostDelegate delegate) {
    final list = _nativeDelegates.putIfAbsent(
      pluginId,
      () => <ExtNativeHostDelegate>[],
    );
    list.removeWhere((d) => identical(d.token, delegate.token));
    list.add(delegate);
  }

  void unregisterNativeDelegate(String pluginId, Object token) {
    final list = _nativeDelegates[pluginId];
    if (list == null) return;
    list.removeWhere((d) => identical(d.token, token));
    if (list.isEmpty) {
      _nativeDelegates.remove(pluginId);
    }
  }

  ExtNativeHostDelegate? _topNativeDelegate(String pluginId) {
    final list = _nativeDelegates[pluginId];
    if (list == null || list.isEmpty) return null;
    return list.last;
  }

  void _handleNativeToast(String pluginId, String message) {
    _topNativeDelegate(pluginId)?.onToast(message);
  }

  Future<void> _handleNativeBrowserOpen(
    String pluginId,
    Uri uri, {
    required String title,
    required bool external,
  }) async {
    final delegate = _topNativeDelegate(pluginId);
    if (delegate == null) {
      throw const ExtException.unknown('当前无活跃的扩展界面上下文');
    }
    await delegate.onOpenBrowser(uri, title: title, external: external);
  }

  Future<String?> _handleNativeWebAuth(
    String pluginId,
    Uri uri, {
    required String callbackPrefix,
    required Set<String> allowedHosts,
    required String title,
  }) async {
    final delegate = _topNativeDelegate(pluginId);
    final handler = delegate?.onOpenWebAuth;
    if (handler == null) {
      throw const ExtException.unknown('当前无活跃的扩展界面上下文');
    }
    return handler(
      uri,
      callbackPrefix: callbackPrefix,
      allowedHosts: allowedHosts,
      title: title,
    );
  }

  Future<String?> _handleScanQr(String pluginId) async {
    final handler = _topNativeDelegate(pluginId)?.onScanQr;
    if (handler == null) {
      throw const ExtException.unknown('当前无活跃的扩展界面上下文');
    }
    return handler();
  }

  Future<bool> _handleNativeConfirm(
    String pluginId, {
    required String title,
    String? message,
    required String confirmLabel,
    required String cancelLabel,
    required ExtNativeTone tone,
  }) async {
    final delegate = _topNativeDelegate(pluginId);
    final handler = delegate?.onConfirm;
    if (handler == null) {
      throw const ExtException.unknown('当前无活跃的扩展界面上下文');
    }
    return handler(
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      tone: tone,
    );
  }

  Future<void> _handleUiRender(
    String pluginId,
    String slot,
    ExtNativePageSpec page,
  ) async {
    final notifier = nativeUiNotifier(pluginId);
    final nextSlots = Map<String, ExtNativePageSpec>.from(notifier.value.slots);
    nextSlots[slot] = page;
    notifier.value = notifier.value.copyWith(
      slots: Map<String, ExtNativePageSpec>.unmodifiable(nextSlots),
    );
  }

  Future<void> _handleUiOpenDetail(
    String pluginId,
    ExtNativeDetailSpec detail,
  ) async {
    final notifier = nativeUiNotifier(pluginId);
    notifier.value = notifier.value.copyWith(detail: detail);
    _topNativeDelegate(pluginId)?.onOpenDetail?.call();
  }

  Future<void> _handleUiCloseDetail(String pluginId) async {
    clearNativeDetail(pluginId);
  }

  Future<void> _handleUiOpenSheet(
    String pluginId,
    ExtNativeSheetSpec sheet,
  ) async {
    final notifier = nativeUiNotifier(pluginId);
    notifier.value = notifier.value.copyWith(sheet: sheet);
    _topNativeDelegate(pluginId)?.onOpenSheet?.call();
  }

  Future<void> _handleUiCloseSheet(String pluginId) async {
    clearNativeSheet(pluginId);
  }

  Future<void> _handleUiOpenMain(String pluginId) async {
    _topNativeDelegate(pluginId)?.onOpenMain?.call();
  }

  Future<void> _handleUiOpenWebPage(String pluginId, String title) async {
    final notifier = nativeUiNotifier(pluginId);
    notifier.value = notifier.value.copyWith(webPageTitle: title);
    _topNativeDelegate(pluginId)?.onOpenWebPage?.call();
  }

  Future<void> _handleUiCloseWebPage(String pluginId) async {
    clearNativeWebPage(pluginId);
  }

  void clearNativeWebPage(String pluginId) {
    final notifier = _nativeUiStates[pluginId];
    if (notifier == null || notifier.value.webPageTitle == null) return;
    notifier.value = notifier.value.copyWith(webPageTitle: null);
  }

  void clearNativeDetail(String pluginId, {bool notifyWorker = false}) {
    final notifier = _nativeUiStates[pluginId];
    if (notifier == null || notifier.value.detail == null) return;
    notifier.value = notifier.value.copyWith(detail: null);
    if (notifyWorker) {
      unawaited(
        _dispatchPluginEvent(pluginId, 'ui.unmount', const <String, dynamic>{
          'slot': 'detail',
        }),
      );
    }
  }

  void clearNativeSheet(String pluginId, {bool notifyWorker = false}) {
    final notifier = _nativeUiStates[pluginId];
    if (notifier == null || notifier.value.sheet == null) return;
    notifier.value = notifier.value.copyWith(sheet: null);
    if (notifyWorker) {
      unawaited(
        _dispatchPluginEvent(pluginId, 'ui.unmount', const <String, dynamic>{
          'slot': 'sheet',
        }),
      );
    }
  }

  Future<void> notifyNativeMount(
    String pluginId, {
    String slot = kExtNativeMainSlot,
    required String widthClass,
  }) async {
    final slots = _mountedNativeSlots.putIfAbsent(
      pluginId,
      () => <String, String>{},
    );
    slots[slot] = widthClass;

    final record = findRecord(pluginId);
    if (record != null &&
        record.enabled &&
        record.package.hasWorker &&
        !_workers.containsKey(pluginId) &&
        !_startingWorkers.containsKey(pluginId) &&
        AppWebViewEnv.isSupported) {
      unawaited(_ensureWorkerRunning(record.package));
    }

    // 若真实 Worker 已创建但尚未触发 onLoadStop，交由 onLoadStop 统一派发一次 ui.mount 防双发；
    // 若无真实控制器（测试环境）或已加载完成，正常派发。
    final waitingInitialLoad =
        _workerControllers.containsKey(pluginId) &&
        !_loadedWorkers.contains(pluginId);
    if (!waitingInitialLoad) {
      await _dispatchPluginEvent(pluginId, 'ui.mount', <String, dynamic>{
        'slot': slot,
        'widthClass': widthClass,
      });
    }
  }

  Future<void> notifyNativeUnmount(
    String pluginId, {
    String slot = kExtNativeMainSlot,
  }) async {
    final slots = _mountedNativeSlots[pluginId];
    slots?.remove(slot);
    if (slots != null && slots.isEmpty) {
      _mountedNativeSlots.remove(pluginId);
    }
    await _dispatchPluginEvent(pluginId, 'ui.unmount', <String, dynamic>{
      'slot': slot,
    });
  }

  /// 通知当前挂载在指定卡片槽位 [slot] 的所有扩展执行刷新（如宿主页面下拉刷新）。
  Future<void> notifySlotRefresh(String slot) async {
    final targetIds = <String>{
      for (final entry in _mountedNativeSlots.entries)
        if (entry.value.containsKey(slot)) entry.key,
      for (final record in records.value)
        if (record.enabled &&
            record.package.cardSlots.contains(slot) &&
            _workerControllers.containsKey(record.id))
          record.id,
    };
    if (targetIds.isEmpty) return;
    await Future.wait(<Future<void>>[
      for (final id in targetIds)
        _dispatchPluginEvent(id, 'ui.refresh', <String, dynamic>{'slot': slot}),
    ]);
  }

  Future<void> dispatchNativeAction(
    String pluginId, {
    required String actionId,
    String? slot,
    Object? value,
    Object? payload,
  }) {
    return _dispatchPluginEvent(pluginId, 'ui.action', <String, dynamic>{
      'actionId': actionId,
      'slot': ?slot,
      'value': ?value,
      'payload': ?payload,
    });
  }

  Future<void> dispatchNativeQueryChanged(
    String pluginId, {
    required String fieldId,
    required String query,
    String? slot,
  }) {
    return _dispatchPluginEvent(pluginId, 'ui.queryChanged', <String, dynamic>{
      'fieldId': fieldId,
      'query': query,
      'slot': ?slot,
    });
  }

  Future<void> _dispatchPluginEvent(
    String pluginId,
    String event,
    Map<String, dynamic> data,
  ) async {
    debugEventObserver?.call(pluginId, event, data);
    final controller = _workerControllers[pluginId];
    if (controller == null) return;
    await _dispatchEvent(controller, event, data);
  }

  void attachUiController(String pluginId, InAppWebViewController controller) {
    _uiControllers[pluginId] = controller;
  }

  void detachUiController(String pluginId, InAppWebViewController controller) {
    if (identical(_uiControllers[pluginId], controller)) {
      _uiControllers.remove(pluginId);
    }
  }

  Future<void> _startWorker(ExtPackage package) async {
    if (InAppWebViewPlatform.instance == null) return;
    final workerHtml = package.workerHtml;
    if (workerHtml == null || workerHtml.trim().isEmpty) return;

    while (true) {
      final existingStart = _startingWorkers[package.id];
      if (existingStart == null) break;
      await existingStart;
    }

    final gen = (_workerGenerations[package.id] ?? 0) + 1;
    _workerGenerations[package.id] = gen;

    bool isStale() {
      if (_workerGenerations[package.id] != gen) return true;
      final rec = findRecord(package.id);
      if (rec != null &&
          (!rec.enabled ||
              rec.package.sha256Fingerprint != package.sha256Fingerprint)) {
        return true;
      }
      return false;
    }

    final completer = Completer<void>();
    _startingWorkers[package.id] = completer.future;
    try {
      await _disposeWorkerInternal(package.id, bumpGeneration: false);
      if (isStale()) return;

      final origin = pluginOrigin(package.id);
      final useLoopback = package.isArchive && usesLoopbackAssetServer;
      final useIntercept =
          !useLoopback && (package.isArchive || AppWebViewEnv.isWindows);
      String? loopbackPrefix;
      late final WebUri entryUri;
      if (useLoopback) {
        await ensureAssetServerStarted();
        if (isStale()) return;
        loopbackPrefix = assetServer.prefixUrlFor(
          package,
          ExtEndpointSource.worker,
        );
        entryUri = assetServer.loopbackEntryUri(
          package,
          ExtEndpointSource.worker,
        );
      } else {
        entryUri = ExtAssetServer.virtualEntryUri(
          package,
          ExtEndpointSource.worker,
          origin,
        );
      }

      final csp = package.isArchive
          ? ExtBridge.buildArchiveCsp(selfSource: loopbackPrefix ?? "'self'")
          : ExtBridge.pluginCsp;
      final sdkScript = ExtBridge.buildSdkScript(
        package,
        ExtEndpointSource.worker,
      );
      final sandboxedHtml = ExtBridge.buildSandboxedHtml(
        workerHtml,
        sdkScript: sdkScript,
        csp: csp,
      );
      final sandboxedHtmlBytes = useIntercept
          ? Uint8List.fromList(utf8.encode(sandboxedHtml))
          : null;
      final headless = HeadlessInAppWebView(
        webViewEnvironment: AppWebViewEnv.environment,
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          useShouldOverrideUrlLoading: true,
          useShouldInterceptRequest: useIntercept,
          mediaPlaybackRequiresUserGesture: false,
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
                package: package,
                source: ExtEndpointSource.worker,
                origin: origin,
                sandboxedEntryBytes: sandboxedHtmlBytes,
                requestUrl: request.url,
                csp: csp,
                method: request.method,
              )
            : null,
        onWebViewCreated: (controller) {
          if (isStale()) return;
          _workerControllers[package.id] = controller;
          controller.addJavaScriptHandler(
            handlerName: 'litangBridge',
            callback: (args) async {
              final req = args.isNotEmpty && args.first is Map
                  ? (args.first as Map).map((k, v) => MapEntry(k.toString(), v))
                  : const <String, dynamic>{};
              final method = '${req['method'] ?? ''}';
              final rawParams = req['params'];
              final params = rawParams is Map
                  ? rawParams.map((k, v) => MapEntry(k.toString(), v))
                  : const <String, dynamic>{};
              return bridge.handleCall(
                package,
                ExtEndpointSource.worker,
                method,
                params,
              );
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
        onLoadStop: (controller, _) async {
          if (isStale()) return;
          _loadedWorkers.add(package.id);
          await _dispatchEvent(controller, 'lifecycle', <String, dynamic>{
            'state': _isPaused ? 'paused' : 'resumed',
          });
          final mounted = _mountedNativeSlots[package.id];
          if (mounted != null) {
            for (final entry in mounted.entries.toList()) {
              await _dispatchEvent(controller, 'ui.mount', <String, dynamic>{
                'slot': entry.key,
                'widthClass': entry.value,
              });
            }
          }
        },
        shouldOverrideUrlLoading: (controller, action) async {
          final uri = action.request.url;
          if (isAllowedPluginUri(uri, origin, allowedPrefix: loopbackPrefix)) {
            return NavigationActionPolicy.ALLOW;
          }
          return NavigationActionPolicy.CANCEL;
        },
      );

      if (isStale()) return;
      _workers[package.id] = headless;
      try {
        await headless.run();
        if (isStale()) {
          await _disposeWorkerInternal(package.id, bumpGeneration: false);
        }
      } catch (e) {
        debugPrint('[ext] 启动扩展后台脚本失败 ${package.id}: ${e.runtimeType}');
        await _disposeWorkerInternal(package.id, bumpGeneration: false);
      }
    } finally {
      if (identical(_startingWorkers[package.id], completer.future)) {
        _startingWorkers.remove(package.id);
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  Future<void> _disposeWorker(String id) =>
      _disposeWorkerInternal(id, bumpGeneration: true);

  Future<void> _disposeWorkerInternal(
    String id, {
    required bool bumpGeneration,
  }) async {
    if (bumpGeneration) {
      _workerGenerations[id] = (_workerGenerations[id] ?? 0) + 1;
    }
    _loadedWorkers.remove(id);
    _timers.remove(id)?.cancel();
    _timerIntervals.remove(id);
    _workerControllers.remove(id);
    final uiState = _nativeUiStates[id];
    if (uiState != null) {
      uiState.value = const ExtNativeUiState();
    }
    final headless = _workers.remove(id);
    if (headless != null) {
      try {
        await headless.dispose();
      } catch (_) {
        // 忽略释放异常
      }
    }
  }

  Future<void> _setPluginTimer(String pluginId, int intervalSeconds) async {
    _timerIntervals[pluginId] = intervalSeconds;
    _timers.remove(pluginId)?.cancel();
    if (_isPaused) return;
    _timers[pluginId] = Timer.periodic(
      Duration(seconds: intervalSeconds),
      (_) => _dispatchTick(pluginId),
    );
  }

  Future<void> _clearPluginTimer(String pluginId) async {
    _timerIntervals.remove(pluginId);
    _timers.remove(pluginId)?.cancel();
  }

  void _dispatchTick(String pluginId) {
    if (_isPaused) return;
    final c = _workerControllers[pluginId];
    if (c == null) return;
    unawaited(
      _dispatchEvent(c, 'tick', <String, dynamic>{
        'now': DateTime.now().toIso8601String(),
      }),
    );
  }

  void _onJwglAuthChanged() {
    final loggedIn = JwglAuth.instance.isLoggedIn;
    final studentId = JwglAuth.instance.activeAccount;
    if (loggedIn == _lastAuthLoggedIn && studentId == _lastAuthStudentId) {
      return;
    }
    final shouldClear = shouldClearAccountDataOnTransition(
      previousStudentId: _lastAuthStudentId,
      loggedIn: loggedIn,
      studentId: studentId,
    );
    unawaited(
      onAccountChanged(
        loggedIn: loggedIn,
        studentId: studentId,
        clearAccountData: shouldClear,
      ),
    );
  }

  /// 仅在明确登出（已无活跃学号）或切换账号时清理扩展账号级缓存，
  /// 校外离线/教务会话超时导致 `loggedIn` 暂落为 false 时保留插件长效会话。
  @visibleForTesting
  static bool shouldClearAccountDataOnTransition({
    required String previousStudentId,
    required bool loggedIn,
    required String studentId,
  }) {
    final prev = previousStudentId.trim();
    final next = studentId.trim();
    final loggedOut = !loggedIn && next.isEmpty;
    final switchedAccount = prev.isNotEmpty && next.isNotEmpty && prev != next;
    return loggedOut || switchedAccount;
  }

  Future<void> _ensureWorkerRunning(ExtPackage package) async {
    if (!package.hasWorker || !AppWebViewEnv.isSupported) return;
    if (_workers.containsKey(package.id)) return;
    if (await AppWebViewEnv.ensureInitialized()) {
      await _startWorker(package);
    }
  }

  Future<void> _deliverBusMessage(
    String pluginId,
    ExtEndpointSource source,
    String channel,
    Object? payload,
  ) async {
    if (source == ExtEndpointSource.ui &&
        _workerControllers[pluginId] == null) {
      final record = findRecord(pluginId);
      if (record != null &&
          record.enabled &&
          record.package.hasWorker &&
          !_workers.containsKey(pluginId) &&
          AppWebViewEnv.isSupported) {
        unawaited(_ensureWorkerRunning(record.package));
      }
    }
    final target = source == ExtEndpointSource.worker
        ? _uiControllers[pluginId]
        : _workerControllers[pluginId];
    if (target == null) return;
    await _dispatchEvent(target, 'bus', <String, dynamic>{
      'from': source.name,
      'channel': channel,
      'payload': payload,
    });
  }

  Future<void> _dispatchEvent(
    InAppWebViewController controller,
    String event,
    Map<String, dynamic> data,
  ) async {
    try {
      await controller.evaluateJavascript(
        source:
            'window.__litangDispatch && '
            'window.__litangDispatch(${jsonEncode(event)}, ${jsonEncode(data)});',
      );
    } catch (_) {
      // WebView 已销毁或未就绪时忽略
    }
  }

  void onAppResumed() {
    _isPaused = false;
    if (usesLoopbackAssetServer &&
        (assetServer.isRunning || _hasActiveArchiveLoopbackConsumer())) {
      unawaited(_recoverAssetServerOnResume());
    }
    for (final entry in _timerIntervals.entries) {
      final id = entry.key;
      if (_timers.containsKey(id)) continue;
      if (!_workerControllers.containsKey(id) && !_workers.containsKey(id)) {
        continue;
      }
      _timers[id] = Timer.periodic(
        Duration(seconds: entry.value),
        (_) => _dispatchTick(id),
      );
    }
    for (final c in _workerControllers.values) {
      unawaited(
        _dispatchEvent(c, 'lifecycle', const <String, dynamic>{
          'state': 'resumed',
        }),
      );
    }
  }

  bool _hasActiveArchiveLoopbackConsumer() {
    for (final record in records.value) {
      if (record.enabled &&
          record.package.isArchive &&
          (_workers.containsKey(record.id) ||
              _startingWorkers.containsKey(record.id) ||
              _uiControllers.containsKey(record.id) ||
              _mountedNativeSlots.containsKey(record.id))) {
        return true;
      }
    }
    return false;
  }

  Future<void> _recoverAssetServerOnResume() async {
    try {
      final restarted = await assetServer.recoverIfDead();
      if (!restarted) return;
      for (final record in records.value) {
        if (record.enabled &&
            record.package.isArchive &&
            record.package.hasWorker &&
            (_workers.containsKey(record.id) ||
                _startingWorkers.containsKey(record.id)) &&
            AppWebViewEnv.isSupported) {
          unawaited(_startWorker(record.package));
        }
      }
    } catch (e) {
      debugPrint('[ext] 恢复回环资源服务失败: ${e.runtimeType}');
    }
  }

  void onAppPaused() {
    _isPaused = true;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final c in _workerControllers.values) {
      unawaited(
        _dispatchEvent(c, 'lifecycle', const <String, dynamic>{
          'state': 'paused',
        }),
      );
    }
  }

  Future<void> onAccountChanged({
    required bool loggedIn,
    required String studentId,
    bool clearAccountData = false,
  }) async {
    final sameState =
        loggedIn == _lastAuthLoggedIn && studentId == _lastAuthStudentId;
    _lastAuthLoggedIn = loggedIn;
    _lastAuthStudentId = studentId;
    if (clearAccountData) {
      ExtSsoHelper.clearCachedCookies();
      await ExtStore.instance.clearAllAccountScopedKv();
    }
    if (sameState && !clearAccountData) return;
    for (final entry in _workerControllers.entries) {
      final canReadProfile = isPermissionGranted(
        entry.key,
        ExtPermission.dataProfile,
      );
      unawaited(
        _dispatchEvent(entry.value, 'account', <String, dynamic>{
          'loggedIn': loggedIn,
          'studentId': canReadProfile ? studentId : '',
          'cleared': clearAccountData,
        }),
      );
    }
    for (final entry in _uiControllers.entries) {
      final canReadProfile = isPermissionGranted(
        entry.key,
        ExtPermission.dataProfile,
      );
      unawaited(
        _dispatchEvent(entry.value, 'account', <String, dynamic>{
          'loggedIn': loggedIn,
          'studentId': canReadProfile ? studentId : '',
          'cleared': clearAccountData,
        }),
      );
    }
  }

  /// 返回所有已启用、非主题且声明了 `data:schedule` 权限的扩展记录（供「今日」页导出弹窗快捷跳转）。
  List<ExtRecord> scheduleSyncRecords() {
    return records.value
        .where(
          (r) =>
              r.enabled &&
              !r.package.isTheme &&
              r.package.hasPermission(ExtPermission.dataSchedule),
        )
        .toList(growable: false);
  }

  /// 当课表、考试、作业或校历缓存更新时，向声明了 `data:schedule` 的已启用扩展派发静默同步事件。
  void notifyScheduleUpdated({String reason = 'update'}) {
    final payload = <String, dynamic>{
      'reason': reason,
      'timestamp': DateTime.now().toIso8601String(),
    };
    for (final record in records.value) {
      if (!record.enabled ||
          !record.package.hasPermission(ExtPermission.dataSchedule)) {
        continue;
      }
      debugEventObserver?.call(record.id, 'schedule.updated', payload);
      final worker = _workerControllers[record.id];
      if (worker != null) {
        unawaited(_dispatchEvent(worker, 'schedule.updated', payload));
      }
      final ui = _uiControllers[record.id];
      if (ui != null) {
        unawaited(_dispatchEvent(ui, 'schedule.updated', payload));
      }
    }
  }
}
