import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../services/screen_control.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_layout.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_segmented_control.dart';
import '../../widgets/async_state.dart';
import '../../widgets/filter_panel.dart';
import 'ext_native_blocks.dart';
import 'ext_native_host_mixin.dart';

/// 扩展原生二级详情页（对应 `ui.openDetail`）。
class ExtNativeDetailPage extends StatefulWidget {
  const ExtNativeDetailPage({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtNativeDetailPage> createState() => _ExtNativeDetailPageState();
}

class _ExtNativeDetailPageState extends State<ExtNativeDetailPage>
    with
        WidgetsBindingObserver,
        RouteAware,
        ExtNativeHostMixin<ExtNativeDetailPage> {
  final Object _delegateToken = Object();
  final Object _brightToken = Object();
  final ExtTextFieldPool _fieldPool = ExtTextFieldPool();
  final Map<String, GlobalKey> _filterAnchorKeys = <String, GlobalKey>{};
  late final ValueNotifier<ExtNativeUiState> _notifier;
  ExtNativeDetailSpec? _lastDetail;
  PageRoute<dynamic>? _subscribedRoute;
  bool _popping = false;
  bool _isAppResumed = true;
  bool _routeVisible = true;
  bool _brightActive = false;
  String? _openFilterId;

  @override
  String get hostPluginId => widget.pluginId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
    _lastDetail = _notifier.value.detail;
    _notifier.addListener(_onStateChanged);
    _syncBrightness();
    ExtHost.instance.registerNativeDelegate(
      widget.pluginId,
      buildNativeHostDelegate(
        token: _delegateToken,
        allowOpenSheet: true,
        allowOpenWebPage: true,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && !identical(route, _subscribedRoute)) {
      if (_subscribedRoute != null) {
        appRouteObserver.unsubscribe(this);
      }
      _subscribedRoute = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didPushNext() {
    _routeVisible = false;
    _syncBrightness();
  }

  @override
  void didPopNext() {
    _routeVisible = true;
    _syncBrightness();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_isAppResumed == resumed) return;
    _isAppResumed = resumed;
    _syncBrightness();
  }

  void _syncBrightness() {
    final wantBright =
        _isAppResumed &&
        _routeVisible &&
        (_notifier.value.detail?.display.highBrightness ?? false);
    if (_brightActive == wantBright) return;
    _brightActive = wantBright;
    unawaited(ScreenControl.setMaxBrightnessFor(_brightToken, wantBright));
  }

  @override
  void dispose() {
    if (_subscribedRoute != null) {
      appRouteObserver.unsubscribe(this);
      _subscribedRoute = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    if (_brightActive) {
      _brightActive = false;
      unawaited(ScreenControl.setMaxBrightnessFor(_brightToken, false));
    }
    _notifier.removeListener(_onStateChanged);
    _fieldPool.dispose();
    ExtHost.instance.unregisterNativeDelegate(widget.pluginId, _delegateToken);
    final closedDetail = _lastDetail;
    final pluginId = widget.pluginId;
    final notifier = _notifier;
    Future<void>.microtask(() {
      if (identical(notifier.value.detail, closedDetail)) {
        ExtHost.instance.clearNativeDetail(pluginId, notifyWorker: true);
      }
    });
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted || _popping) return;
    _syncBrightness();
    final detail = _notifier.value.detail;
    if (detail == null) {
      _popping = true;
      Navigator.of(context).maybePop();
      return;
    }
    _lastDetail = detail;
  }

  TextEditingController _controllerFor(String id, String serverValue) =>
      _fieldPool.controllerFor(id, serverValue);

  FocusNode _focusFor(String id) => _fieldPool.focusFor(id);

  void _onQueryChanged(String fieldId, String value) => _fieldPool.onChanged(
    widget.pluginId,
    fieldId,
    value,
    isMounted: () => mounted,
  );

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

  GlobalKey _anchorKeyFor(String id) =>
      _filterAnchorKeys.putIfAbsent(id, () => GlobalKey());

  String _selectedLabel(ExtNativeFilterControl ctrl) {
    for (final opt in ctrl.options) {
      if (opt.value == ctrl.value) return opt.label;
    }
    return ctrl.label;
  }

  Future<void> _openFilterSelect(ExtNativeFilterControl ctrl) async {
    if (ctrl.options.isEmpty || _openFilterId != null) return;
    setState(() => _openFilterId = ctrl.id);
    String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _anchorKeyFor(ctrl.id),
        searchable: ctrl.searchable,
        searchHint: '搜索${ctrl.label}',
        items: <FilterOption>[
          for (final opt in ctrl.options)
            FilterOption(
              value: opt.value,
              label: opt.label,
              secondary: opt.secondary,
              selected: opt.value == ctrl.value,
            ),
        ],
      );
    } finally {
      if (mounted) setState(() => _openFilterId = null);
    }
    if (picked != null) {
      _dispatchAction(ctrl.id, value: picked);
    }
  }

  Widget _buildFilterBar(BuildContext context, ExtNativeFilterBar bar) {
    final p = context.palette;
    if (bar.equalWidth) {
      final inlineControls = <ExtNativeFilterControl>[
        for (final c in bar.controls)
          if (!c.fullWidth) c,
      ];
      return Row(
        children: <Widget>[
          for (var i = 0; i < inlineControls.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: AppSpace.sm),
            if (inlineControls[i].type == ExtNativeFilterControlType.select)
              AppFilterPill(
                key: _anchorKeyFor(inlineControls[i].id),
                icon: inlineControls[i].icon != null
                    ? extNativeIcon(inlineControls[i].icon)
                    : null,
                label: _selectedLabel(inlineControls[i]),
                isFiltered: inlineControls[i].selected,
                open: _openFilterId == inlineControls[i].id,
                onTap: () => _openFilterSelect(inlineControls[i]),
              )
            else
              Expanded(
                child: AppChoiceChip(
                  label: inlineControls[i].label,
                  icon: inlineControls[i].icon != null
                      ? extNativeIcon(inlineControls[i].icon)
                      : null,
                  selected: inlineControls[i].selected,
                  tone: AppChoiceTone.brand,
                  dense: true,
                  radius: AppRadius.md,
                  minHeight: 34,
                  centered: true,
                  fitLabel: true,
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  onTap: () => _dispatchAction(
                    inlineControls[i].id,
                    value: !inlineControls[i].selected,
                  ),
                ),
              ),
          ],
        ],
      );
    }

    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final ctrl in bar.controls)
          if (ctrl.type == ExtNativeFilterControlType.select)
            KeyedSubtree(
              key: _anchorKeyFor(ctrl.id),
              child: AppChoiceChip.filter(
                label: _selectedLabel(ctrl),
                icon: ctrl.icon != null ? extNativeIcon(ctrl.icon) : null,
                selected: ctrl.selected,
                open: _openFilterId == ctrl.id,
                centered: false,
                fitLabel: false,
                trailingIcon: PhosphorIconsRegular.caretDown,
                onTap: () => _openFilterSelect(ctrl),
              ),
            )
          else
            AppChoiceChip(
              label: ctrl.label,
              icon: ctrl.icon != null ? extNativeIcon(ctrl.icon) : null,
              selected: ctrl.selected,
              dense: true,
              onTap: () => _dispatchAction(ctrl.id, value: !ctrl.selected),
            ),
        if (bar.resetActionId != null)
          AppPressable(
            onTap: () => _dispatchAction(bar.resetActionId!),
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm,
                vertical: AppSpace.xs,
              ),
              child: Text(
                bar.resetLabel,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.usstRedText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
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
              final hPad = AppLayout.horizontalInset(
                constraints.maxWidth,
                maxContentWidth: AppContentWidth.standard,
                minHorizontal: AppSpace.lg,
              );
              if (detail.loading && detail.blocks.isEmpty) {
                return AsyncStateView(loading: true, loadingText: '正在加载…');
              }
              if (detail.error != null && detail.blocks.isEmpty) {
                return AsyncStateView(
                  error: detail.error,
                  onRetry: detail.retryActionId == null
                      ? null
                      : () => _dispatchAction(detail.retryActionId!),
                );
              }

              return AppScrollList.children(
                physics: kAppListPhysics,
                padding: EdgeInsets.only(
                  left: hPad,
                  right: hPad,
                  top: AppSpace.md,
                  bottom: AppSpace.xxxl,
                ),
                children: <Widget>[
                  if (detail.segmented != null) ...<Widget>[
                    AppSegmentedControl<String>(
                      segments: <({String value, String label})>[
                        for (final opt in detail.segmented!.options)
                          (value: opt.value, label: opt.label),
                      ],
                      selected: detail.segmented!.selected,
                      expanded: detail.segmented!.expanded,
                      onChanged: (val) =>
                          _dispatchAction(detail.segmented!.id, value: val),
                    ),
                    const SizedBox(height: AppSpace.snug),
                  ],
                  if (detail.searchBar != null) ...<Widget>[
                    AppSearchField(
                      controller: _controllerFor(
                        detail.searchBar!.id,
                        detail.searchBar!.value,
                      ),
                      focusNode: _focusFor(detail.searchBar!.id),
                      hintText: detail.searchBar!.placeholder,
                      onChanged: (v) =>
                          _onQueryChanged(detail.searchBar!.id, v),
                    ),
                    const SizedBox(height: AppSpace.snug),
                  ],
                  if (detail.filterBar != null) ...<Widget>[
                    _buildFilterBar(context, detail.filterBar!),
                    const SizedBox(height: AppSpace.snug),
                  ],
                  for (var i = 0; i < detail.blocks.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: AppSpace.snug),
                    ExtNativeBlockWidget(
                      block: detail.blocks[i],
                      pluginId: widget.pluginId,
                      textFieldControllerFor: (b) =>
                          _controllerFor(b.id, b.value),
                      textFieldFocusNodeFor: (b) => _focusFor(b.id),
                      onTextFieldChanged: _onQueryChanged,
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
