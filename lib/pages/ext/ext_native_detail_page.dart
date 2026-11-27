import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../simple_web_page.dart';
import 'ext_native_blocks.dart';

/// 扩展原生二级详情页（对应 `ui.openDetail`）。
class ExtNativeDetailPage extends StatefulWidget {
  const ExtNativeDetailPage({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtNativeDetailPage> createState() => _ExtNativeDetailPageState();
}

class _ExtNativeDetailPageState extends State<ExtNativeDetailPage> {
  final Object _delegateToken = Object();
  late final ValueNotifier<ExtNativeUiState> _notifier;
  bool _popping = false;

  @override
  void initState() {
    super.initState();
    _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
    _notifier.addListener(_onStateChanged);
    ExtHost.instance.registerNativeDelegate(
      widget.pluginId,
      ExtNativeHostDelegate(
        token: _delegateToken,
        onToast: _showToast,
        onOpenBrowser: _openBrowser,
      ),
    );
  }

  @override
  void dispose() {
    _notifier.removeListener(_onStateChanged);
    ExtHost.instance.unregisterNativeDelegate(widget.pluginId, _delegateToken);
    ExtHost.instance.clearNativeDetail(widget.pluginId);
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted || _popping) return;
    if (_notifier.value.detail == null) {
      _popping = true;
      Navigator.of(context).maybePop();
    }
  }

  void _showToast(String message) {
    if (mounted) AppToast.show(context, message);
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

  void _dispatchAction(String actionId, {Object? value, Object? payload}) {
    unawaited(
      ExtHost.instance.dispatchNativeAction(
        widget.pluginId,
        actionId: actionId,
        value: value,
        payload: payload,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return ValueListenableBuilder<ExtNativeUiState>(
      valueListenable: _notifier,
      builder: (context, state, _) {
        final detail = state.detail;
        if (detail == null) {
          return Scaffold(backgroundColor: p.bg, appBar: AppBar());
        }
        return Scaffold(
          backgroundColor: p.bg,
          appBar: AppBar(
            title: Text(detail.title),
            actions: <Widget>[
              for (final action in detail.headerActions)
                buildExtNativeHeaderAction(context, action, _dispatchAction),
            ],
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final hPad = desktopHorizontalInset(
                constraints.maxWidth,
                maxContentWidth: 820,
                minHorizontal: AppSpace.lg,
              );
              return AppScrollList.children(
                physics: kAppListPhysics,
                padding: EdgeInsets.only(
                  left: hPad,
                  right: hPad,
                  top: AppSpace.md,
                  bottom: AppSpace.xxxl,
                ),
                children: <Widget>[
                  for (var i = 0; i < detail.blocks.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: AppSpace.snug),
                    ExtNativeBlockWidget(
                      block: detail.blocks[i],
                      onAction: _dispatchAction,
                    ),
                  ],
                ],
              );
            },
          ),
          bottomNavigationBar: detail.bottomActions.isEmpty
              ? null
              : _DetailBottomBar(
                  actions: detail.bottomActions,
                  onAction: _dispatchAction,
                ),
        );
      },
    );
  }
}

class _DetailBottomBar extends StatelessWidget {
  const _DetailBottomBar({required this.actions, required this.onAction});

  final List<ExtNativeAction> actions;
  final ExtNativeActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.divider, width: 0.6)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          child: Row(
            children: <Widget>[
              for (var i = 0; i < actions.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: AppSpace.sm),
                if (actions[i].tone == ExtNativeTone.accent)
                  Expanded(
                    child: buildExtNativeActionButton(
                      context,
                      actions[i],
                      onAction,
                    ),
                  )
                else
                  buildExtNativeActionButton(context, actions[i], onAction),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
