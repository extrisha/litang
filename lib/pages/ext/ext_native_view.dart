import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../services/screen_control.dart';
import '../../services/webview_env.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_layout.dart';
import '../../widgets/app_motion.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_segmented_control.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/async_state.dart';
import '../../widgets/filter_panel.dart';
import 'ext_native_blocks.dart';
import 'ext_native_host_mixin.dart';

/// 通用原生声明式扩展主视图（Host API v10）。
class ExtNativeView extends StatefulWidget {
  const ExtNativeView({
    super.key,
    required this.pluginId,
    this.slot = kExtNativeMainSlot,
    this.showHeaderBar = true,
  });

  final String pluginId;
  final String slot;
  final bool showHeaderBar;

  @override
  State<ExtNativeView> createState() => _ExtNativeViewState();
}

class _ExtNativeViewState extends State<ExtNativeView>
    with WidgetsBindingObserver, ExtNativeHostMixin<ExtNativeView> {
  final Object _delegateToken = Object();
  final Object _brightToken = Object();
  final ScrollController _scrollController = ScrollController();
  final ExtTextFieldPool _fieldPool = ExtTextFieldPool();
  final Map<String, GlobalKey> _filterAnchorKeys = <String, GlobalKey>{};

  late ValueNotifier<ExtNativeUiState> _notifier;
  bool _envReady = false;
  bool _envSupported = true;
  bool _mountedDispatched = false;
  bool _wasTickerEnabled = false;
  bool _isAppResumed = true;
  bool _brightActive = false;
  String? _lastWidthClass;
  String? _openFilterId;
  Completer<void>? _refreshCompleter;

  @override
  String get hostPluginId => widget.pluginId;

  ExtRecord? get _record => ExtHost.instance.findRecord(widget.pluginId);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
    _notifier.addListener(_onUiStateChanged);
    _syncBrightness();
    unawaited(_prepare());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (_isAppResumed == resumed) return;
    _isAppResumed = resumed;
    _syncBrightness();
  }

  void _syncBrightness() {
    final page = _notifier.value.pageForSlot(widget.slot);
    final wantBright =
        _wasTickerEnabled &&
        _isAppResumed &&
        (page?.display.highBrightness ?? false);
    if (_brightActive == wantBright) return;
    _brightActive = wantBright;
    unawaited(ScreenControl.setMaxBrightnessFor(_brightToken, wantBright));
  }

  @override
  void didUpdateWidget(covariant ExtNativeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginId != widget.pluginId ||
        oldWidget.slot != widget.slot) {
      _fieldPool.clear();
      _filterAnchorKeys.clear();
      _notifier.removeListener(_onUiStateChanged);
      ExtHost.instance.unregisterNativeDelegate(
        oldWidget.pluginId,
        _delegateToken,
      );
      if (_mountedDispatched) {
        unawaited(
          ExtHost.instance.notifyNativeUnmount(
            oldWidget.pluginId,
            slot: oldWidget.slot,
          ),
        );
        _mountedDispatched = false;
      }
      _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
      _notifier.addListener(_onUiStateChanged);
      _syncMountAndDelegate();
      _syncBrightness();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMountAndDelegate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_brightActive) {
      _brightActive = false;
      unawaited(ScreenControl.setMaxBrightnessFor(_brightToken, false));
    }
    _notifier.removeListener(_onUiStateChanged);
    ExtHost.instance.unregisterNativeDelegate(widget.pluginId, _delegateToken);
    if (_mountedDispatched) {
      unawaited(
        ExtHost.instance.notifyNativeUnmount(
          widget.pluginId,
          slot: widget.slot,
        ),
      );
    }
    _refreshCompleter?.complete();
    _refreshCompleter = null;
    _scrollController.dispose();
    _fieldPool.dispose();
    super.dispose();
  }

  Future<void> _prepare() async {
    await ExtHost.instance.bootstrap();
    final ok = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    setState(() {
      _envReady = true;
      _envSupported = ok;
    });
    _syncMountAndDelegate();
  }

  void _syncMountAndDelegate() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final widthClass = AppLayout.isWide(context) ? 'wide' : 'compact';

    if (tickerEnabled) {
      final isMainSlot = widget.slot == kExtNativeMainSlot;
      ExtHost.instance.registerNativeDelegate(
        widget.pluginId,
        buildNativeHostDelegate(
          token: _delegateToken,
          allowOpenDetail: isMainSlot,
          allowOpenSheet: isMainSlot,
          allowOpenWebPage: isMainSlot,
        ),
      );
      if (!_mountedDispatched ||
          !_wasTickerEnabled ||
          _lastWidthClass != widthClass) {
        _mountedDispatched = true;
        _lastWidthClass = widthClass;
        unawaited(
          ExtHost.instance.notifyNativeMount(
            widget.pluginId,
            slot: widget.slot,
            widthClass: widthClass,
          ),
        );
      }
    } else if (_wasTickerEnabled) {
      ExtHost.instance.unregisterNativeDelegate(
        widget.pluginId,
        _delegateToken,
      );
      if (_mountedDispatched) {
        _mountedDispatched = false;
        unawaited(
          ExtHost.instance.notifyNativeUnmount(
            widget.pluginId,
            slot: widget.slot,
          ),
        );
      }
    }
    _wasTickerEnabled = tickerEnabled;
    _syncBrightness();
  }

  void _onUiStateChanged() {
    if (!mounted) return;
    _syncBrightness();
    final page = _notifier.value.pageForSlot(widget.slot);
    if (page != null && !page.loading) {
      final completer = _refreshCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.complete();
      }
    }
  }

  TextEditingController _searchControllerFor(String id, String serverValue) =>
      _fieldPool.controllerFor(id, serverValue);

  FocusNode _searchFocusFor(String id) => _fieldPool.focusFor(id);

  GlobalKey _anchorKeyFor(String id) =>
      _filterAnchorKeys.putIfAbsent(id, () => GlobalKey());

  void _onSearchChanged(String fieldId, String query) => _fieldPool.onChanged(
    widget.pluginId,
    fieldId,
    query,
    slot: widget.slot,
    isMounted: () => mounted,
  );

  void _dispatchAction(String actionId, {Object? value, Object? payload}) {
    unawaited(
      ExtHost.instance.dispatchNativeAction(
        widget.pluginId,
        actionId: actionId,
        slot: widget.slot,
        value: value,
        payload: payload,
      ),
    );
  }

  Future<void> _handleRefresh(ExtNativePageSpec page) async {
    final actionId = page.refreshActionId ?? 'refresh';
    final completer = Completer<void>();
    _refreshCompleter?.complete();
    _refreshCompleter = completer;
    _dispatchAction(actionId);
    await completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () {},
    );
    if (identical(_refreshCompleter, completer)) {
      _refreshCompleter = null;
    }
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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final record = _record;
    if (record == null || !record.enabled) {
      return _buildUnavailableMessage(
        p,
        record == null ? '未找到该扩展，可能已被卸载' : '该扩展已停用，请先在扩展管理中启用',
      );
    }

    return ValueListenableBuilder<ExtNativeUiState>(
      valueListenable: _notifier,
      builder: (context, state, _) {
        final page = state.pageForSlot(widget.slot);
        if (!_envReady && page == null) {
          return const AsyncStateView(loading: true);
        }
        if (!_envSupported && page == null) {
          return _buildUnavailableMessage(
            p,
            AppWebViewEnv.runtimeMissing
                ? '系统缺少 Microsoft Edge WebView2 运行时，无法运行扩展后台脚本'
                : '当前平台暂不支持运行扩展后台脚本',
          );
        }
        if (page == null) {
          return const AsyncStateView(loading: true, loadingText: '正在加载扩展界面…');
        }
        return _buildPage(context, p, page);
      },
    );
  }

  Widget _buildUnavailableMessage(AppPalette p, String message) => Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpace.xxl),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
      ),
    ),
  );

  bool _showsHeader(ExtNativePageSpec page) =>
      widget.showHeaderBar &&
      (page.title.isNotEmpty || page.headerActions.isNotEmpty);

  Widget _buildPage(
    BuildContext context,
    AppPalette p,
    ExtNativePageSpec page,
  ) {
    final showTopControls =
        _showsHeader(page) ||
        page.segmented != null ||
        page.searchBar != null ||
        page.filterBar != null;

    return ColoredBox(
      color: p.bg,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = AppLayout.horizontalInset(
            constraints.maxWidth,
            maxContentWidth: AppContentWidth.standard,
            minHorizontal: AppSpace.lg,
          );
          final listBody = _buildBody(context, p, page, hPad);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (showTopControls) _buildTopChrome(context, p, page, hPad),
              Expanded(
                child: page.refreshable
                    ? AppRefreshView(
                        onRefresh: () => _handleRefresh(page),
                        child: listBody,
                      )
                    : listBody,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildTopChrome(
    BuildContext context,
    AppPalette p,
    ExtNativePageSpec page,
    double hPad,
  ) {
    final children = <Widget>[];
    void addSection(Widget section) {
      if (children.isNotEmpty) {
        children.add(const SizedBox(height: AppSpace.sm));
      }
      children.add(section);
    }

    if (_showsHeader(page)) {
      addSection(
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                page.title,
                style: TextStyle(
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
            ),
            for (final action in page.headerActions)
              buildExtNativeHeaderAction(context, action, _dispatchAction),
          ],
        ),
      );
    }
    final segmented = page.segmented;
    final filterBar = page.filterBar;
    final resetOnSegmentedRow =
        segmented != null && !segmented.expanded && filterBar != null;
    if (segmented != null) {
      final segWidget = AppSegmentedControl<String>(
        segments: <({String value, String label})>[
          for (final opt in segmented.options)
            (value: opt.value, label: opt.label),
        ],
        selected: segmented.selected,
        expanded: segmented.expanded,
        onChanged: (value) => _dispatchAction(segmented.id, value: value),
      );
      if (segmented.expanded) {
        addSection(segWidget);
      } else if (filterBar != null) {
        addSection(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Flexible(child: segWidget),
              const SizedBox(width: AppSpace.sm),
              _buildAnimatedResetButton(context, p, filterBar),
            ],
          ),
        );
      } else {
        addSection(Align(alignment: Alignment.centerLeft, child: segWidget));
      }
    }
    final searchBar = page.searchBar;
    if (searchBar != null) {
      final trailingAction = searchBar.trailingAction;
      addSection(
        Row(
          children: <Widget>[
            Expanded(
              child: AppSearchField(
                controller: _searchControllerFor(searchBar.id, searchBar.value),
                focusNode: _searchFocusFor(searchBar.id),
                hintText: searchBar.placeholder,
                onChanged: (q) => _onSearchChanged(searchBar.id, q),
              ),
            ),
            if (trailingAction != null) ...<Widget>[
              const SizedBox(width: AppSpace.sm),
              buildExtNativeActionButton(
                context,
                trailingAction,
                _dispatchAction,
                compact: true,
              ),
            ],
          ],
        ),
      );
    }
    if (filterBar != null) {
      addSection(
        _buildFilterBar(context, p, filterBar, showReset: !resetOnSegmentedRow),
      );
    }

    return Padding(
      padding: EdgeInsets.only(
        left: hPad,
        top: AppSpace.md,
        right: hPad,
        bottom: AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _buildResetLabel(AppPalette p, ExtNativeFilterBar bar) => Text(
    bar.resetLabel,
    style: TextStyle(
      fontSize: AppType.footnote,
      fontWeight: FontWeight.w600,
      color: p.usstRedText,
    ),
  );

  Widget _buildAnimatedResetButton(
    BuildContext context,
    AppPalette p,
    ExtNativeFilterBar bar,
  ) {
    final quick = AppMotion.of(context, AppMotion.quick);
    return AnimatedSwitcher(
      duration: quick,
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.92, end: 1).animate(anim),
          child: child,
        ),
      ),
      child: bar.resetActionId != null
          ? AppPressable(
              key: ValueKey<String>('ext-reset:${bar.resetActionId}'),
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => _dispatchAction(bar.resetActionId!),
              builder: (context, pressed) => PressScaleContent(
                pressed: pressed,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.sm,
                    vertical: AppSpace.tight,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Icon(
                        PhosphorIconsRegular.arrowCounterClockwise,
                        size: 15,
                        color: p.usstRedText,
                      ),
                      const SizedBox(width: AppSpace.xs),
                      _buildResetLabel(p, bar),
                    ],
                  ),
                ),
              ),
            )
          : const SizedBox.shrink(key: ValueKey<String>('ext-no-reset')),
    );
  }

  Widget _buildFilterBar(
    BuildContext context,
    AppPalette p,
    ExtNativeFilterBar bar, {
    bool showReset = true,
  }) {
    final showResetButton = showReset && bar.resetActionId != null;
    if (bar.equalWidth) {
      final inlineControls = <ExtNativeFilterControl>[
        for (final c in bar.controls)
          if (!c.fullWidth) c,
      ];
      final fullWidthControls = <ExtNativeFilterControl>[
        for (final c in bar.controls)
          if (c.fullWidth) c,
      ];

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (inlineControls.isNotEmpty)
            Row(
              children: <Widget>[
                for (var i = 0; i < inlineControls.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: AppSpace.sm),
                  _buildFilterControl(inlineControls[i], equalWidth: true),
                ],
              ],
            ),
          MotionSwitcher(
            duration: AppMotion.quick,
            child: fullWidthControls.isNotEmpty
                ? Column(
                    key: ValueKey<String>(
                      fullWidthControls.map((c) => c.id).join(','),
                    ),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      for (final ctrl in fullWidthControls)
                        Padding(
                          padding: const EdgeInsets.only(top: AppSpace.sm),
                          child: Row(
                            children: <Widget>[
                              _buildFilterControl(ctrl, equalWidth: true),
                            ],
                          ),
                        ),
                    ],
                  )
                : const SizedBox.shrink(key: ValueKey<String>('no-full-width')),
          ),
          if (showResetButton)
            Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: Align(
                alignment: Alignment.centerRight,
                child: _buildAnimatedResetButton(context, p, bar),
              ),
            ),
        ],
      );
    }

    return Wrap(
      spacing: AppSpace.sm,
      runSpacing: AppSpace.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        for (final ctrl in bar.controls)
          _buildFilterControl(ctrl, equalWidth: false),
        if (showResetButton)
          AppPressable(
            onTap: () => _dispatchAction(bar.resetActionId!),
            borderRadius: BorderRadius.circular(AppRadius.xs),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm,
                vertical: AppSpace.xs,
              ),
              child: _buildResetLabel(p, bar),
            ),
          ),
      ],
    );
  }

  Widget _buildFilterControl(
    ExtNativeFilterControl ctrl, {
    required bool equalWidth,
  }) {
    final icon = ctrl.icon != null ? extNativeIcon(ctrl.icon) : null;
    if (ctrl.type == ExtNativeFilterControlType.select) {
      final key = _anchorKeyFor(ctrl.id);
      final label = _selectedLabel(ctrl);
      final open = _openFilterId == ctrl.id;
      Future<void> onTap() => _openFilterSelect(ctrl);

      return equalWidth
          ? AppFilterPill(
              key: key,
              icon: icon,
              label: label,
              isFiltered: ctrl.selected,
              open: open,
              onTap: onTap,
            )
          : KeyedSubtree(
              key: key,
              child: AppChoiceChip.filter(
                label: label,
                icon: icon,
                selected: ctrl.selected,
                open: open,
                centered: false,
                fitLabel: false,
                trailingIcon: PhosphorIconsRegular.caretDown,
                onTap: onTap,
              ),
            );
    }

    void onTap() => _dispatchAction(ctrl.id, value: !ctrl.selected);
    if (!equalWidth) {
      return AppChoiceChip(
        label: ctrl.label,
        icon: icon,
        selected: ctrl.selected,
        dense: true,
        onTap: onTap,
      );
    }
    return Expanded(
      child: AppChoiceChip(
        label: ctrl.label,
        icon: icon,
        selected: ctrl.selected,
        tone: AppChoiceTone.brand,
        dense: true,
        radius: AppRadius.md,
        minHeight: 34,
        centered: true,
        fitLabel: true,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
        onTap: onTap,
      ),
    );
  }

  String _selectedLabel(ExtNativeFilterControl ctrl) {
    for (final opt in ctrl.options) {
      if (opt.value == ctrl.value) return opt.label;
    }
    return ctrl.label;
  }

  Widget _buildBody(
    BuildContext context,
    AppPalette p,
    ExtNativePageSpec page,
    double hPad,
  ) {
    final padding = EdgeInsets.only(
      left: hPad,
      right: hPad,
      top: AppSpace.md,
      bottom: AppSpace.xxxl,
    );
    if (page.blocks.isEmpty && (page.loading || page.error != null)) {
      return AppScrollList.children(
        controller: _scrollController,
        physics: kAppListPhysics,
        padding: padding,
        children: <Widget>[
          if (page.loading)
            AsyncStateView(loading: true, loadingText: page.loadingText)
          else
            AsyncStateView(
              error: page.error,
              onRetry: page.retryActionId == null
                  ? null
                  : () => _dispatchAction(page.retryActionId!),
            ),
        ],
      );
    }

    final footer = page.footer;
    final itemCount = page.blocks.length + (footer != null ? 1 : 0);

    return AppScrollList(
      controller: _scrollController,
      physics: kAppListPhysics,
      scrollToTop: true,
      padding: padding,
      itemCount: itemCount,
      separator: const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, index) {
        if (footer != null && index == page.blocks.length) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.only(top: AppSpace.xs),
              child: OutlinedButton(
                onPressed: (footer.disabled || footer.loading)
                    ? null
                    : () => _dispatchAction(footer.actionId),
                child: footer.loading
                    ? const AppSpinner.inline()
                    : Text(footer.label),
              ),
            ),
          );
        }
        return ExtNativeBlockWidget(
          block: page.blocks[index],
          pluginId: widget.pluginId,
          textFieldControllerFor: (b) => _searchControllerFor(b.id, b.value),
          textFieldFocusNodeFor: (b) => _searchFocusFor(b.id),
          onTextFieldChanged: _onSearchChanged,
          onAction: _dispatchAction,
        );
      },
    );
  }
}

/// Phase 3：页面内嵌入式原生卡片槽位（无匹配启用扩展时零高度、零渲染开销）。
class ExtSlotCards extends StatelessWidget {
  const ExtSlotCards({
    super.key,
    required this.slot,
    this.topSpacing = AppSpace.md,
  });

  final String slot;
  final double topSpacing;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<ExtRecord>>(
      valueListenable: ExtHost.instance.records,
      builder: (context, _, _) {
        final records = ExtHost.instance.activeCardSlotRecords(slot);
        if (records.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            for (final record in records)
              _ExtSlotCardMount(
                key: ValueKey<String>('${record.id}:$slot'),
                pluginId: record.id,
                slot: slot,
                topSpacing: topSpacing,
              ),
          ],
        );
      },
    );
  }
}

class _ExtSlotCardMount extends StatefulWidget {
  const _ExtSlotCardMount({
    super.key,
    required this.pluginId,
    required this.slot,
    required this.topSpacing,
  });

  final String pluginId;
  final String slot;
  final double topSpacing;

  @override
  State<_ExtSlotCardMount> createState() => _ExtSlotCardMountState();
}

class _ExtSlotCardMountState extends State<_ExtSlotCardMount>
    with ExtNativeHostMixin<_ExtSlotCardMount> {
  final Object _delegateToken = Object();
  final ExtTextFieldPool _fieldPool = ExtTextFieldPool(
    debounce: const Duration(milliseconds: 120),
    immediateOnEmpty: true,
  );
  late ValueNotifier<ExtNativeUiState> _notifier;
  bool _mountedDispatched = false;
  bool _wasTickerEnabled = false;
  String? _lastWidthClass;

  @override
  String get hostPluginId => widget.pluginId;

  @override
  void initState() {
    super.initState();
    _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
  }

  @override
  void didUpdateWidget(covariant _ExtSlotCardMount oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pluginId != widget.pluginId ||
        oldWidget.slot != widget.slot) {
      _fieldPool.clear();
      ExtHost.instance.unregisterNativeDelegate(
        oldWidget.pluginId,
        _delegateToken,
      );
      if (_mountedDispatched) {
        unawaited(
          ExtHost.instance.notifyNativeUnmount(
            oldWidget.pluginId,
            slot: oldWidget.slot,
          ),
        );
        _mountedDispatched = false;
      }
      _notifier = ExtHost.instance.nativeUiNotifier(widget.pluginId);
      _syncMountAndDelegate();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMountAndDelegate();
  }

  @override
  void dispose() {
    ExtHost.instance.unregisterNativeDelegate(widget.pluginId, _delegateToken);
    _fieldPool.dispose();
    if (_mountedDispatched) {
      unawaited(
        ExtHost.instance.notifyNativeUnmount(
          widget.pluginId,
          slot: widget.slot,
        ),
      );
    }
    super.dispose();
  }

  void _syncMountAndDelegate() {
    if (!mounted) return;
    final tickerEnabled = TickerMode.valuesOf(context).enabled;
    final widthClass = AppLayout.isWide(context) ? 'wide' : 'compact';

    if (tickerEnabled) {
      ExtHost.instance.registerNativeDelegate(
        widget.pluginId,
        buildNativeHostDelegate(
          token: _delegateToken,
          allowOpenMain: true,
          allowOpenDetail: true,
          allowOpenSheet: true,
          allowOpenWebPage: true,
        ),
      );
      if (!_mountedDispatched ||
          !_wasTickerEnabled ||
          _lastWidthClass != widthClass) {
        _mountedDispatched = true;
        _lastWidthClass = widthClass;
        unawaited(
          ExtHost.instance.notifyNativeMount(
            widget.pluginId,
            slot: widget.slot,
            widthClass: widthClass,
          ),
        );
      }
    } else if (_wasTickerEnabled) {
      ExtHost.instance.unregisterNativeDelegate(
        widget.pluginId,
        _delegateToken,
      );
      if (_mountedDispatched) {
        _mountedDispatched = false;
        unawaited(
          ExtHost.instance.notifyNativeUnmount(
            widget.pluginId,
            slot: widget.slot,
          ),
        );
      }
    }
    _wasTickerEnabled = tickerEnabled;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ExtNativeUiState>(
      valueListenable: _notifier,
      builder: (context, state, _) {
        final page = state.pageForSlot(widget.slot);
        if (page == null || page.blocks.isEmpty) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: EdgeInsets.only(top: widget.topSpacing),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < page.blocks.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AppSpace.snug),
                ExtNativeBlockWidget(
                  block: page.blocks[i],
                  pluginId: widget.pluginId,
                  textFieldControllerFor: (b) =>
                      _fieldPool.controllerFor(b.id, b.value),
                  textFieldFocusNodeFor: (b) => _fieldPool.focusFor(b.id),
                  onTextFieldChanged: (fieldId, query) => _fieldPool.onChanged(
                    widget.pluginId,
                    fieldId,
                    query,
                    slot: widget.slot,
                    isMounted: () => mounted,
                  ),
                  onAction: (actionId, {value, payload}) => unawaited(
                    ExtHost.instance.dispatchNativeAction(
                      widget.pluginId,
                      actionId: actionId,
                      slot: widget.slot,
                      value: value,
                      payload: payload,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
