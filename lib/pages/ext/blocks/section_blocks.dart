part of '../ext_native_blocks.dart';

class _SectionHeaderWidget extends StatelessWidget {
  const _SectionHeaderWidget({required this.block});

  final ExtNativeSectionHeaderBlock block;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (block.prominent) {
      if (block.trailingText == null) {
        return AppSectionTitle(
          block.title,
          padding: const EdgeInsets.only(
            left: AppSpace.xs,
            bottom: AppSpace.xxs,
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(
          left: AppSpace.xs,
          right: AppSpace.xs,
          bottom: AppSpace.xxs,
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: AppSectionTitle(block.title, padding: EdgeInsets.zero),
            ),
            Text(
              block.trailingText!,
              style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
            ),
          ],
        ),
      );
    }
    if (block.trailingText == null) {
      return AppGroupHeader(
        block.title,
        padding: const EdgeInsets.only(
          left: AppSpace.xs,
          right: AppSpace.xs,
          top: AppSpace.sm,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.xs,
        right: AppSpace.xs,
        top: AppSpace.sm,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              block.title,
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ),
          Text(
            block.trailingText!,
            style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}

class _SectionGroupWidget extends StatefulWidget {
  const _SectionGroupWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeSectionGroupBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  State<_SectionGroupWidget> createState() => _SectionGroupWidgetState();
}

class _PendingSliderCommit {
  _PendingSliderCommit({
    required this.target,
    required this.origin,
    required this.timer,
  });

  final double target;
  final double origin;
  final Timer timer;
}

class _SectionGroupWidgetState extends State<_SectionGroupWidget> {
  final Map<String, GlobalKey> _selectKeys = <String, GlobalKey>{};
  final Map<String, double> _sliderDrafts = <String, double>{};
  final Map<String, _PendingSliderCommit> _sliderPending =
      <String, _PendingSliderCommit>{};
  String? _openSelectId;

  @override
  void didUpdateWidget(covariant _SectionGroupWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    final sliderIds = widget.block.items
        .where((item) => item.kind == ExtNativeGroupItemKind.slider)
        .map((item) => item.id)
        .toSet();
    _sliderDrafts.removeWhere((id, _) => !sliderIds.contains(id));
    _sliderPending.removeWhere((id, pending) {
      if (!sliderIds.contains(id)) {
        pending.timer.cancel();
        return true;
      }
      final rawValue = widget.block.items
          .firstWhere(
            (item) =>
                item.kind == ExtNativeGroupItemKind.slider && item.id == id,
          )
          .value;
      final newVal = rawValue is num && rawValue.isFinite
          ? rawValue.toDouble()
          : null;
      if (newVal != null &&
          ((newVal - pending.target).abs() <= 1e-9 ||
              (newVal - pending.origin).abs() > 1e-9)) {
        pending.timer.cancel();
        return true;
      }
      return false;
    });
  }

  @override
  void dispose() {
    for (final pending in _sliderPending.values) {
      pending.timer.cancel();
    }
    _sliderPending.clear();
    super.dispose();
  }

  GlobalKey _keyFor(String id) =>
      _selectKeys.putIfAbsent(id, () => GlobalKey());

  Future<void> _pickSelect(ExtNativeGroupItem item) async {
    if (item.disabled || item.options.isEmpty) return;
    final current = item.value?.toString() ?? '';
    setState(() => _openSelectId = item.id);
    String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _keyFor(item.id),
        searchable: item.searchable,
        searchHint: '搜索${item.title}',
        items: <FilterOption>[
          for (final opt in item.options)
            FilterOption(
              value: opt.value,
              label: opt.label,
              secondary: opt.secondary,
              selected: opt.value == current,
            ),
        ],
      );
    } finally {
      if (mounted) setState(() => _openSelectId = null);
    }
    if (picked != null) {
      widget.onAction(item.id, value: picked, payload: item.payload);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasLeadingIcon = widget.block.items.any((e) => e.icon != null);
    return AppListGroup(
      bordered: widget.inSheet,
      dividerIndent: hasLeadingIcon ? 52 : AppSpace.lg,
      children: <Widget>[
        for (final item in widget.block.items) _buildRow(p, item),
      ],
    );
  }

  Widget _buildRow(AppPalette p, ExtNativeGroupItem item) {
    final icon = item.icon != null ? extNativeIcon(item.icon) : null;
    switch (item.kind) {
      case ExtNativeGroupItemKind.slider:
        final min = item.min ?? 0.0;
        final max = (item.max != null && item.max! > min)
            ? item.max!
            : (min + 100.0);
        final step = (item.step != null && item.step! > 0) ? item.step! : null;
        double snap(double value) {
          final snapped = step == null
              ? value
              : min + ((value - min) / step).round() * step;
          return snapped.clamp(min, max).toDouble();
        }

        final rawValue = item.value;
        final initialValue = rawValue is num && rawValue.isFinite
            ? rawValue.toDouble()
            : min;
        final draft = _sliderDrafts[item.id];
        final pending = _sliderPending[item.id];
        final value = (draft ?? pending?.target ?? initialValue)
            .clamp(min, max)
            .toDouble();
        final snapped = snap(value);
        final numericText = snapped == snapped.roundToDouble()
            ? snapped.toInt().toString()
            : snapped.toString();
        final displayValue =
            draft == null && pending == null && item.valueText != null
            ? item.valueText!
            : '$numericText${item.unit ?? ''}';
        final enabled = !item.disabled && !item.busy;
        return Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AppTile(
                icon: icon,
                title: item.title,
                subtitle: item.subtitle,
                busy: item.busy,
                trailing: Text(
                  displayValue,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    fontFeatures: AppType.numeric,
                    color: p.textSecondary,
                  ),
                ),
              ),
              AppSliderRow(
                value: value,
                min: min,
                max: max,
                onChanged: enabled
                    ? (v) => setState(() {
                        _sliderPending.remove(item.id)?.timer.cancel();
                        _sliderDrafts[item.id] = v;
                      })
                    : null,
                onChangeEnd: enabled
                    ? (v) {
                        final snapped = snap(v);
                        setState(() {
                          _sliderDrafts.remove(item.id);
                          _sliderPending.remove(item.id)?.timer.cancel();
                          if ((snapped - initialValue).abs() > 1e-9) {
                            _sliderPending[item.id] = _PendingSliderCommit(
                              target: snapped,
                              origin: initialValue,
                              timer: Timer(
                                const Duration(milliseconds: 1500),
                                () {
                                  if (!mounted) return;
                                  setState(
                                    () => _sliderPending.remove(item.id),
                                  );
                                },
                              ),
                            );
                          }
                        });
                        widget.onAction(
                          item.id,
                          value: snapped,
                          payload: item.payload,
                        );
                      }
                    : null,
              ),
              if (item.minLabel != null || item.maxLabel != null)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Text(
                      item.minLabel ?? '',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textMuted,
                      ),
                    ),
                    Text(
                      item.maxLabel ?? '',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
            ],
          ),
        );

      case ExtNativeGroupItemKind.switchItem:
        final checked = item.value == true;
        return AppTile(
          icon: icon,
          title: item.title,
          subtitle: item.subtitle,
          busy: item.busy,
          trailing: Switch(
            value: checked,
            onChanged: item.disabled || item.busy
                ? null
                : (v) =>
                      widget.onAction(item.id, value: v, payload: item.payload),
          ),
          onTap: item.disabled
              ? null
              : () => widget.onAction(
                  item.id,
                  value: !checked,
                  payload: item.payload,
                ),
        );

      case ExtNativeGroupItemKind.select:
        final current = item.value?.toString() ?? '';
        String displayValue = item.valueText ?? '';
        if (displayValue.isEmpty) {
          for (final opt in item.options) {
            if (opt.value == current) {
              displayValue = opt.label;
              break;
            }
          }
        }
        return AppTile(
          icon: icon,
          title: item.title,
          subtitle: item.subtitle,
          busy: item.busy,
          trailing: KeyedSubtree(
            key: _keyFor(item.id),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: AppChoiceChip(
                label: displayValue.isEmpty ? '请选择' : displayValue,
                selected: false,
                dense: true,
                fitLabel: true,
                open: _openSelectId == item.id,
                trailingIcon: PhosphorIconsRegular.caretDown,
              ),
            ),
          ),
          onTap: item.disabled ? null : () => _pickSelect(item),
        );

      case ExtNativeGroupItemKind.kv:
        return AppTile(
          icon: icon,
          title: item.title,
          subtitle: item.subtitle,
          trailing: item.valueText == null
              ? null
              : Text(
                  item.valueText!,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
        );

      case ExtNativeGroupItemKind.action:
        final trailingValue =
            item.valueText ??
            (item.value is String && (item.value as String).trim().isNotEmpty
                ? (item.value as String).trim()
                : null);
        return AppTile(
          icon: icon,
          title: item.title,
          subtitle: item.subtitle,
          destructive: item.destructive,
          busy: item.busy,
          trailing: trailingValue == null
              ? Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: p.textMuted,
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 150),
                      child: Text(
                        trailingValue,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.xs),
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ],
                ),
          onTap: item.disabled
              ? null
              : () => widget.onAction(item.id, payload: item.payload),
        );
    }
  }
}

class _ChipsCardWidget extends StatelessWidget {
  const _ChipsCardWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeChipsCardBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      bordered: inSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (block.title != null) ...<Widget>[
            Text(
              block.title!,
              style: TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: <Widget>[
              for (final opt in block.options)
                AppChoiceChip(
                  label: opt.label,
                  selected: opt.value == block.selected,
                  dense: true,
                  onTap: block.disabled
                      ? null
                      : () => onAction(block.actionId, value: opt.value),
                ),
            ],
          ),
          if (block.note != null) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Text(
              block.note!,
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
                height: AppType.lineNormal,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
