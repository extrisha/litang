part of '../ext_native_blocks.dart';

class _MetricGridWidget extends StatelessWidget {
  const _MetricGridWidget({required this.block, required this.inSheet});

  final ExtNativeMetricGridBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var cols = block.columns;
          if (textScale >= 1.25 && cols > 2) cols = 2;
          if (constraints.maxWidth < 260 && cols > 2) cols = 2;
          final maxW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 320.0;
          final cellWidth = (maxW - (cols - 1) * AppSpace.sm) / cols;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                const SizedBox(height: AppSpace.md),
              ],
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: <Widget>[
                  for (final metric in block.items)
                    SizedBox(
                      width: cellWidth > 0 ? cellWidth : null,
                      child: Container(
                        padding: _insetPanelPadding,
                        decoration: _insetPanelDecoration(p),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                metric.value,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: AppType.title3,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                  fontFeatures: AppType.numeric,
                                  height: AppType.lineTight,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpace.xxs),
                            Text(
                              metric.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProgressCardWidget extends StatelessWidget {
  const _ProgressCardWidget({required this.block, required this.inSheet});

  final ExtNativeProgressCardBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, _, _) = extNativeToneColors(p, block.tone);
    final pct = (block.value * 100).round();
    final valueLabel = block.valueLabel ?? '$pct%';
    return Semantics(
      label: '${block.title}，$valueLabel',
      value: '$pct%',
      child: AppCard(
        bordered: inSheet,
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        block.title,
                        style: TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      if (block.subtitle != null) ...<Widget>[
                        const SizedBox(height: AppSpace.xxs),
                        Text(
                          block.subtitle!,
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Text(
                  valueLabel,
                  style: TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    fontFeatures: AppType.numeric,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            AppProgressBar(value: block.value, minHeight: 6, color: fg),
            if (block.footnote != null) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              Text(
                block.footnote!,
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TextFieldBlockWidget extends StatelessWidget {
  const _TextFieldBlockWidget({
    required this.block,
    required this.inSheet,
    this.inPanel = false,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onAction,
  });

  final ExtNativeTextFieldBlock block;
  final bool inSheet;
  final bool inPanel;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ExtNativeTextFieldChangedCallback? onChanged;
  final ExtNativeActionCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final borderRadius = BorderRadius.circular(AppRadius.md);
    final border = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: p.border),
    );
    final Widget inputField;
    if (block.searchStyle && controller != null) {
      inputField = AppSearchField(
        controller: controller!,
        focusNode: focusNode,
        hintText: block.placeholder.isEmpty ? '搜索' : block.placeholder,
        autofocus: block.autofocus,
        onChanged: (value) => onChanged?.call(block.id, value),
        onClear: () => onChanged?.call(block.id, ''),
      );
    } else {
      inputField = TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: block.autofocus,
        maxLines: block.maxLines,
        cursorColor: p.usstRedText,
        style: TextStyle(fontSize: AppType.body, color: p.textPrimary),
        decoration: InputDecoration(
          hintText: block.placeholder,
          hintStyle: TextStyle(fontSize: AppType.footnote, color: p.textMuted),
          filled: true,
          fillColor: p.surfaceSubtle,
          contentPadding: _insetPanelPadding,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: p.usstRed),
          ),
        ),
        onChanged: (value) => onChanged?.call(block.id, value),
      );
    }

    final trailing = block.trailingAction;
    final inputRow = trailing == null
        ? inputField
        : Row(
            children: <Widget>[
              Expanded(child: inputField),
              const SizedBox(width: AppSpace.sm),
              AppPressable(
                highlight: false,
                tooltip:
                    trailing.tooltip ??
                    (trailing.label.isNotEmpty ? trailing.label : trailing.id),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: onAction == null
                    ? null
                    : _actionOnTap(trailing, onAction!),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: block.trailingActive ? p.redTintBg : p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Center(
                    child: trailing.loading
                        ? const AppSpinner.inline()
                        : Icon(
                            extNativeIcon(trailing.icon),
                            size: 20,
                            color: block.trailingActive
                                ? p.usstRedText
                                : p.textSecondary,
                          ),
                  ),
                ),
              ),
            ],
          );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (block.label != null) ...<Widget>[
          Text(
            block.label!,
            style: TextStyle(
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        inputRow,
      ],
    );
    if (inPanel) return body;
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.md),
      child: body,
    );
  }
}

class _ImageBlockWidget extends StatelessWidget {
  const _ImageBlockWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
    this.inPanel = false,
  });

  final ExtNativeImageBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;
  final bool inPanel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final img = Center(
      child: AppDataImage(
        dataUri: block.dataUri,
        size: block.size,
        background: _mapImageBackground(block.background),
        semanticLabel: block.tooltip ?? block.caption ?? '图片',
        onTap: block.actionId == null
            ? null
            : () => onAction(block.actionId!, payload: block.payload),
      ),
    );
    if (block.caption == null) {
      return img;
    }
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        img,
        const SizedBox(height: AppSpace.md),
        Text(
          block.caption!,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
        ),
      ],
    );
    if (inPanel) return inner;
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: inner,
    );
  }
}
