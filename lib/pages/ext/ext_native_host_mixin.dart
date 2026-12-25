import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_toast.dart';
import '../simple_web_page.dart';
import 'ext_native_blocks.dart';
import 'ext_native_detail_page.dart';
import 'ext_native_sheet.dart';
import 'ext_view_page.dart';
import 'ext_web_auth_page.dart';

/// 扩展原生界面通用的输入框控制器池：统一管理聚焦、IME 防覆盖与防抖派发。
class ExtTextFieldPool {
  ExtTextFieldPool({
    this.debounce = const Duration(milliseconds: 150),
    this.immediateOnEmpty = false,
  });

  final Duration debounce;
  final bool immediateOnEmpty;

  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  final Map<String, FocusNode> _focusNodes = <String, FocusNode>{};
  final Map<String, Timer> _timers = <String, Timer>{};
  final Map<String, String> _lastSent = <String, String>{};

  FocusNode focusFor(String id) =>
      _focusNodes.putIfAbsent(id, () => FocusNode());

  TextEditingController controllerFor(String id, String serverValue) {
    final existing = _controllers[id];
    final focus = focusFor(id);
    if (existing != null) {
      final composing = existing.value.composing;
      if (!focus.hasFocus &&
          (!composing.isValid || composing.isCollapsed) &&
          existing.text != serverValue &&
          serverValue != _lastSent[id]) {
        existing.text = serverValue;
        _lastSent[id] = serverValue;
      }
      return existing;
    }
    _lastSent[id] = serverValue;
    return _controllers[id] = TextEditingController(text: serverValue);
  }

  void onChanged(
    String pluginId,
    String fieldId,
    String query, {
    String? slot,
    bool Function()? isMounted,
  }) {
    _lastSent[fieldId] = query;
    _timers[fieldId]?.cancel();
    if (immediateOnEmpty && query.isEmpty) {
      _timers.remove(fieldId);
      unawaited(
        ExtHost.instance.dispatchNativeQueryChanged(
          pluginId,
          fieldId: fieldId,
          query: query,
          slot: slot,
        ),
      );
      return;
    }
    _timers[fieldId] = Timer(debounce, () {
      _timers.remove(fieldId);
      if (isMounted != null && !isMounted()) return;
      _lastSent[fieldId] = query;
      unawaited(
        ExtHost.instance.dispatchNativeQueryChanged(
          pluginId,
          fieldId: fieldId,
          query: query,
          slot: slot,
        ),
      );
    });
  }

  void clear() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    _focusNodes.clear();
    _lastSent.clear();
  }

  void dispose() => clear();
}

/// 扩展原生宿主界面共享的前台交互能力（弹窗、浏览器、授权、二级页与浮层导航）。
///
/// 由 `ExtNativeView`、`ExtSlotCards`、`ExtNativeDetailPage` 共用，
/// 替代早先分散在多处的 Epoch 导航状态机与重复委托实现。
mixin ExtNativeHostMixin<T extends StatefulWidget> on State<T> {
  String get hostPluginId;

  bool _mainPageOpen = false;
  bool _detailOpen = false;
  bool _sheetOpen = false;
  bool _webPageOpen = false;
  bool _pendingDetailAfterSheet = false;
  bool _pendingWebPageAfterSheet = false;

  ExtNativeHostDelegate buildNativeHostDelegate({
    required Object token,
    bool allowOpenMain = false,
    bool allowOpenDetail = false,
    bool allowOpenSheet = true,
    bool allowOpenWebPage = false,
  }) {
    return ExtNativeHostDelegate(
      token: token,
      onToast: showExtToast,
      onOpenBrowser: openExtBrowser,
      onOpenWebAuth: openExtWebAuth,
      onConfirm: confirmExtDialog,
      onOpenMain: allowOpenMain ? openExtMain : null,
      onOpenDetail: allowOpenDetail ? openExtDetail : null,
      onOpenSheet: allowOpenSheet ? openExtSheet : null,
      onOpenWebPage: allowOpenWebPage ? openExtWebPage : null,
    );
  }

  void showExtToast(String message) {
    if (mounted) AppToast.show(context, message);
  }

  Future<void> openExtBrowser(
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

  Future<String?> openExtWebAuth(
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

  Future<bool> confirmExtDialog({
    required String title,
    String? message,
    required String confirmLabel,
    required String cancelLabel,
    required ExtNativeTone tone,
  }) {
    if (!mounted) return Future<bool>.value(false);
    return showExtNativeConfirmDialog(
      context,
      title: title,
      message: message,
      confirmLabel: confirmLabel,
      cancelLabel: cancelLabel,
      tone: tone,
    );
  }

  void _runNavigation(Future<void> Function() action) {
    final phase = WidgetsBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(action()));
      WidgetsBinding.instance.scheduleFrame();
    } else {
      unawaited(action());
    }
  }

  void openExtMain() {
    if (!mounted || _mainPageOpen) return;
    _mainPageOpen = true;
    _runNavigation(() async {
      if (!mounted) {
        _mainPageOpen = false;
        return;
      }
      try {
        await Navigator.of(context).push<void>(
          appRoute<void>((_) => ExtViewPage(pluginId: hostPluginId)),
        );
      } finally {
        _mainPageOpen = false;
      }
    });
  }

  void openExtDetail() {
    if (!mounted || _detailOpen) return;
    if (_sheetOpen &&
        ExtHost.instance.nativeUiNotifier(hostPluginId).value.sheet == null) {
      _pendingDetailAfterSheet = true;
      return;
    }
    _detailOpen = true;
    _runNavigation(() async {
      if (!mounted) {
        _detailOpen = false;
        return;
      }
      try {
        await Navigator.of(context).push<void>(
          appRoute<void>((_) => ExtNativeDetailPage(pluginId: hostPluginId)),
        );
      } finally {
        _detailOpen = false;
      }
    });
  }

  void openExtSheet() {
    if (!mounted || _sheetOpen) return;
    _sheetOpen = true;
    _runNavigation(() async {
      if (!mounted) {
        _sheetOpen = false;
        return;
      }
      try {
        await showAppSheet<void>(
          context: context,
          builder: (_) => ExtNativeSheet(pluginId: hostPluginId),
        );
      } finally {
        _sheetOpen = false;
      }
      if (!mounted) return;
      final state = ExtHost.instance.nativeUiNotifier(hostPluginId).value;
      if (_pendingDetailAfterSheet) {
        _pendingDetailAfterSheet = false;
        if (state.detail != null) openExtDetail();
      } else if (_pendingWebPageAfterSheet) {
        _pendingWebPageAfterSheet = false;
        if (state.webPageTitle != null) openExtWebPage();
      }
    });
  }

  void openExtWebPage() {
    if (!mounted || _webPageOpen) return;
    if (_sheetOpen &&
        ExtHost.instance.nativeUiNotifier(hostPluginId).value.sheet == null) {
      _pendingWebPageAfterSheet = true;
      return;
    }
    _webPageOpen = true;
    _runNavigation(() async {
      if (!mounted) {
        _webPageOpen = false;
        return;
      }
      try {
        await Navigator.of(context).push<void>(
          appRoute<void>((_) => ExtWebSubPage(pluginId: hostPluginId)),
        );
      } finally {
        _webPageOpen = false;
      }
    });
  }
}
