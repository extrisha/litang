import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_segmented_control.dart';
import '../../widgets/async_state.dart';
import 'ext_native_blocks.dart';

/// 扩展原生半屏浮层（对应 `ui.openSheet` / `showAppSheet`）。
class ExtNativeSheet extends StatefulWidget {
  const ExtNativeSheet({super.key, required this.pluginId});

  final String pluginId;

  @override
  State<ExtNativeSheet> createState() => _ExtNativeSheetState();
}

class _ExtNativeSheetState extends State<ExtNativeSheet> {
  static const Duration _debounceDelay = Duration(milliseconds: 150);

  late final ValueNotifier<ExtNativeUiState> _notifier;
  final ScrollController _scrollController = ScrollController();
  final Map<String, TextEditingController> _controllers =
      <String, TextEditingController>{};
  final Map<String, FocusNode> _focusNodes = <String, FocusNode>{};
  final Map<String, Timer> _debounceTimers = <String, Timer>{};
  final Map<String, String> _lastSentQuery = <String, String>{};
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
    _scrollController.dispose();
    for (final t in _debounceTimers.values) {
      t.cancel();
    }
    for (final c in _controllers.values) {
      c.dispose();
    }
    for (final f in _focusNodes.values) {
      f.dispose();
    }
    ExtHost.instance.clearNativeSheet(widget.pluginId);
    super.dispose();
  }

  void _onStateChanged() {
    if (!mounted || _popping) return;
    if (_notifier.value.sheet == null) {
      _popping = true;
      Navigator.of(context).maybePop();
    }
  }

  TextEditingController _controllerFor(String id, String serverValue) {
    final existing = _controllers[id];
    final focus = _focusNodes.putIfAbsent(id, () => FocusNode());
    if (existing != null) {
      final composing = existing.value.composing;
      if (!focus.hasFocus &&
          (!composing.isValid || composing.isCollapsed) &&
          existing.text != serverValue &&
          serverValue != _lastSentQuery[id]) {
        existing.text = serverValue;
        _lastSentQuery[id] = serverValue;
      }
      return existing;
    }
    final created = TextEditingController(text: serverValue);
    _controllers[id] = created;
    _lastSentQuery[id] = serverValue;
    return created;
  }

  FocusNode _focusFor(String id) =>
      _focusNodes.putIfAbsent(id, () => FocusNode());

  void _onQueryChanged(String fieldId, String value) {
    _debounceTimers[fieldId]?.cancel();
    _debounceTimers[fieldId] = Timer(_debounceDelay, () {
      _lastSentQuery[fieldId] = value;
      unawaited(
        ExtHost.instance.dispatchNativeQueryChanged(
          widget.pluginId,
          fieldId: fieldId,
          query: value,
        ),
      );
    });
  }

  void _onTextFieldChanged(String fieldId, String value) {
    _lastSentQuery[fieldId] = value;
    _debounceTimers[fieldId]?.cancel();
    _debounceTimers[fieldId] = Timer(_debounceDelay, () {
      unawaited(
        ExtHost.instance.dispatchNativeQueryChanged(
          widget.pluginId,
          fieldId: fieldId,
          query: value,
        ),
      );
    });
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
    final viewInsets = MediaQuery.viewInsetsOf(context).bottom;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.82;

    return ValueListenableBuilder<ExtNativeUiState>(
      valueListenable: _notifier,
      builder: (context, state, _) {
        final sheet = state.sheet;
        if (sheet == null) {
          return const SizedBox.shrink();
        }
        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: Padding(
            padding: EdgeInsets.only(bottom: viewInsets),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(
                    left: AppSpace.lg,
                    right: AppSpace.sm,
                    top: AppSpace.sm,
                    bottom: AppSpace.xs,
                  ),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          sheet.title,
                          style: TextStyle(
                            fontSize: AppType.headline,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: '关闭',
                        iconSize: 20,
                        onPressed: () => Navigator.of(context).maybePop(),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                ),
                if (sheet.segmented != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.xs,
                    ),
                    child: sheet.segmented!.expanded
                        ? AppSegmentedControl<String>(
                            segments: <({String value, String label})>[
                              for (final opt in sheet.segmented!.options)
                                (value: opt.value, label: opt.label),
                            ],
                            selected: sheet.segmented!.selected,
                            expanded: true,
                            onChanged: (value) => _dispatchAction(
                              sheet.segmented!.id,
                              value: value,
                            ),
                          )
                        : Align(
                            alignment: Alignment.centerLeft,
                            child: AppSegmentedControl<String>(
                              segments: <({String value, String label})>[
                                for (final opt in sheet.segmented!.options)
                                  (value: opt.value, label: opt.label),
                              ],
                              selected: sheet.segmented!.selected,
                              onChanged: (value) => _dispatchAction(
                                sheet.segmented!.id,
                                value: value,
                              ),
                            ),
                          ),
                  ),
                if (sheet.searchBar != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.sm,
                    ),
                    child: Row(
                      children: <Widget>[
                        Expanded(
                          child: AppSearchField(
                            controller: _controllerFor(
                              sheet.searchBar!.id,
                              sheet.searchBar!.value,
                            ),
                            focusNode: _focusFor(sheet.searchBar!.id),
                            hintText: sheet.searchBar!.placeholder,
                            onChanged: (q) =>
                                _onQueryChanged(sheet.searchBar!.id, q),
                          ),
                        ),
                        if (sheet.searchBar!.trailingAction !=
                            null) ...<Widget>[
                          const SizedBox(width: AppSpace.sm),
                          buildExtNativeActionButton(
                            context,
                            sheet.searchBar!.trailingAction!,
                            _dispatchAction,
                            compact: true,
                          ),
                        ],
                      ],
                    ),
                  ),
                if (sheet.notice != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.xs,
                    ),
                    child: ExtNativeBlockWidget(
                      block: sheet.notice!,
                      onAction: _dispatchAction,
                    ),
                  ),
                Flexible(
                  child: sheet.loading && sheet.blocks.isEmpty
                      ? AsyncStateView(
                          loading: true,
                          compact: true,
                          loadingText: sheet.loadingText,
                        )
                      : AppScrollList.children(
                          controller: _scrollController,
                          shrinkWrap: true,
                          physics: kAppListPhysics,
                          padding: const EdgeInsets.only(
                            left: AppSpace.lg,
                            right: AppSpace.lg,
                            top: AppSpace.sm,
                            bottom: AppSpace.lg,
                          ),
                          children: <Widget>[
                            for (
                              var i = 0;
                              i < sheet.blocks.length;
                              i++
                            ) ...<Widget>[
                              if (i > 0) const SizedBox(height: AppSpace.snug),
                              ExtNativeBlockWidget(
                                block: sheet.blocks[i],
                                inSheet: true,
                                onAction: _dispatchAction,
                                textFieldControllerFor: (f) =>
                                    _controllerFor(f.id, f.value),
                                onTextFieldChanged: _onTextFieldChanged,
                              ),
                            ],
                          ],
                        ),
                ),
                if (sheet.footerActions.isNotEmpty)
                  Container(
                    decoration: BoxDecoration(
                      color: p.card,
                      border: Border(
                        top: BorderSide(color: p.divider, width: 0.6),
                      ),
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
                            for (
                              var i = 0;
                              i < sheet.footerActions.length;
                              i++
                            ) ...<Widget>[
                              if (i > 0) const SizedBox(width: AppSpace.sm),
                              if (sheet.footerActions[i].tone ==
                                  ExtNativeTone.accent)
                                Expanded(
                                  child: buildExtNativeActionButton(
                                    context,
                                    sheet.footerActions[i],
                                    _dispatchAction,
                                  ),
                                )
                              else
                                buildExtNativeActionButton(
                                  context,
                                  sheet.footerActions[i],
                                  _dispatchAction,
                                ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
