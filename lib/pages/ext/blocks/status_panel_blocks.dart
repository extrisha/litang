part of '../ext_native_blocks.dart';

class _StatusCardWidget extends StatelessWidget {
  const _StatusCardWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
    this.inPanel = false,
  });

  final ExtNativeStatusCardBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;
  final bool inPanel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg, _) = extNativeToneColors(p, block.tone);
    final upperBody = Padding(
      padding: inPanel ? EdgeInsets.zero : const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              if (block.icon != null)
                AppIconBadge(
                  icon: extNativeIcon(block.icon),
                  tone: _iconToneOf(block.tone),
                  size: 36,
                )
              else
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
                ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            block.title,
                            style: TextStyle(
                              fontSize: AppType.callout,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                              height: AppType.lineSnug,
                            ),
                          ),
                        ),
                        if (block.badge != null) ...<Widget>[
                          const SizedBox(width: AppSpace.sm),
                          AppTag(
                            block.badge!,
                            color: fg,
                            background: bg,
                            dense: true,
                            emphasis: true,
                          ),
                        ],
                      ],
                    ),
                    if (block.subtitle != null) ...<Widget>[
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        block.subtitle!,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: block.tone == ExtNativeTone.danger
                              ? p.danger
                              : p.textSecondary,
                          height: AppType.lineNormal,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (block.primaryAction != null) ...<Widget>[
                const SizedBox(width: AppSpace.md),
                buildExtNativeActionButton(
                  context,
                  block.primaryAction!,
                  onAction,
                  compact: true,
                ),
              ] else if (block.cardActionId != null) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: p.iconMuted,
                ),
              ],
            ],
          ),
          if (block.highlight != null)
            _StatusCardHighlight(highlight: block.highlight!),
          if (block.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            _buildTags(block.tags),
          ],
          if (block.metrics.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            const AppInsetDivider(indent: 0),
            const SizedBox(height: AppSpace.md),
            Row(
              children: <Widget>[
                for (final metric in block.metrics)
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: <Widget>[
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            metric.value,
                            maxLines: 1,
                            style: TextStyle(
                              fontSize: AppType.callout,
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
                            fontSize: AppType.caption2,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );

    final inner = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (block.cardActionId != null)
          AppPressable(
            borderRadius: BorderRadius.circular(
              inPanel ? AppRadius.md : AppRadius.card,
            ),
            onTap: () =>
                onAction(block.cardActionId!, payload: block.cardActionPayload),
            child: upperBody,
          )
        else
          upperBody,
        if (block.actions.isNotEmpty)
          _StatusCardActionsRow(actions: block.actions, onAction: onAction),
      ],
    );
    if (inPanel) return inner;

    return AppCard(
      bordered: inSheet,
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: inner,
    );
  }
}

class _PanelWidget extends StatelessWidget {
  const _PanelWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
    this.pluginId,
    this.textFieldControllerFor,
    this.textFieldFocusNodeFor,
    this.onTextFieldChanged,
  });

  final ExtNativePanelBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;
  final String? pluginId;
  final TextEditingController Function(ExtNativeTextFieldBlock block)?
  textFieldControllerFor;
  final FocusNode Function(ExtNativeTextFieldBlock block)?
  textFieldFocusNodeFor;
  final ExtNativeTextFieldChangedCallback? onTextFieldChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg, _) = extNativeToneColors(p, block.tone);
    final hasHeader =
        block.title != null ||
        block.subtitle != null ||
        block.icon != null ||
        block.badge != null ||
        block.headerAction != null;
    final hasTopContent = hasHeader || block.highlight != null;
    final headerAction = block.headerAction;
    return AppCard(
      bordered: inSheet,
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(AppSpace.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (hasHeader)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      if (block.icon != null) ...<Widget>[
                        AppIconBadge(
                          icon: extNativeIcon(block.icon),
                          tone: _iconToneOf(block.tone),
                          size: 36,
                        ),
                        const SizedBox(width: AppSpace.md),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            if (block.title != null || block.badge != null)
                              Row(
                                children: <Widget>[
                                  if (block.title != null)
                                    Flexible(
                                      child: Text(
                                        block.title!,
                                        style: TextStyle(
                                          fontSize: AppType.callout,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                          height: AppType.lineSnug,
                                        ),
                                      ),
                                    ),
                                  if (block.badge != null) ...<Widget>[
                                    if (block.title != null)
                                      const SizedBox(width: AppSpace.sm),
                                    AppTag(
                                      block.badge!,
                                      color: fg,
                                      background: bg,
                                      dense: true,
                                      emphasis: true,
                                    ),
                                  ],
                                ],
                              ),
                            if (block.subtitle != null) ...<Widget>[
                              const SizedBox(height: AppSpace.xxs),
                              Text(
                                block.subtitle!,
                                style: TextStyle(
                                  fontSize: AppType.footnote,
                                  color: p.textSecondary,
                                  height: AppType.lineNormal,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (headerAction != null) ...<Widget>[
                        const SizedBox(width: AppSpace.sm),
                        if (headerAction.label.isNotEmpty)
                          buildExtNativeActionButton(
                            context,
                            headerAction,
                            onAction,
                            compact: true,
                          )
                        else
                          AppPressable(
                            highlight: false,
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            tooltip: headerAction.tooltip ?? '打开详情',
                            tooltipTriggerMode: TooltipTriggerMode.manual,
                            onTap: _actionOnTap(headerAction, onAction),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Icon(
                                  headerAction.icon == null
                                      ? PhosphorIconsRegular.caretRight
                                      : extNativeIcon(headerAction.icon),
                                  size: 20,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ],
                  ),
                if (block.highlight != null)
                  _StatusCardHighlight(highlight: block.highlight!),
                if (block.children.isNotEmpty) ...<Widget>[
                  if (hasTopContent) ...<Widget>[
                    const SizedBox(height: AppSpace.md),
                    const AppInsetDivider(indent: 0),
                  ],
                  for (var i = 0; i < block.children.length; i++) ...<Widget>[
                    if (i > 0) const AppInsetDivider(indent: 0),
                    ExtNativeBlockWidget(
                      block: block.children[i],
                      pluginId: pluginId,
                      onAction: onAction,
                      inSheet: inSheet,
                      inPanel: true,
                      textFieldControllerFor: textFieldControllerFor,
                      textFieldFocusNodeFor: textFieldFocusNodeFor,
                      onTextFieldChanged: onTextFieldChanged,
                    ),
                  ],
                ],
              ],
            ),
          ),
          if (block.actions.isNotEmpty)
            _StatusCardActionsRow(actions: block.actions, onAction: onAction),
        ],
      ),
    );
  }
}

class _StatusCardHighlight extends StatelessWidget {
  const _StatusCardHighlight({required this.highlight});

  final ExtNativeCardHighlight highlight;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (highlight.centered &&
        highlight.badge == null &&
        highlight.subtitle == null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Center(
          child: Text(
            highlight.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.headline,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
              height: AppType.lineSnug,
            ),
          ),
        ),
      );
    }

    final (hlFg, hlBg, _) = extNativeToneColors(p, highlight.badgeTone);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.md),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          if (highlight.badge != null) ...<Widget>[
            AppTag(
              highlight.badge!,
              color: hlFg,
              background: hlBg,
              dense: true,
              emphasis: true,
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  highlight.title,
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    fontFeatures: AppType.numeric,
                    height: AppType.lineSnug,
                  ),
                ),
                if (highlight.subtitle != null) ...<Widget>[
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    highlight.subtitle!,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                      fontFeatures: AppType.numeric,
                      height: AppType.lineNormal,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusCardActionsRow extends StatelessWidget {
  const _StatusCardActionsRow({required this.actions, required this.onAction});

  final List<ExtNativeAction> actions;
  final ExtNativeActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Divider(height: 1, thickness: 0.5, color: p.divider),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (var i = 0; i < actions.length; i++) ...<Widget>[
                if (i > 0)
                  VerticalDivider(width: 1, thickness: 0.5, color: p.divider),
                Expanded(child: _buildActionCell(p, actions[i])),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildActionCell(AppPalette p, ExtNativeAction action) {
    final disabled = action.disabled || action.loading;
    final fg = switch (action.tone) {
      ExtNativeTone.danger => p.danger,
      ExtNativeTone.accent => p.usstRedText,
      _ => p.textPrimary,
    };
    final effectiveFg = disabled ? fg.withValues(alpha: 0.45) : fg;
    final label = action.label.isEmpty ? action.id : action.label;
    return AppPressable(
      onTap: _actionOnTap(action, onAction),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.sm,
            vertical: AppSpace.sm,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (action.loading) ...<Widget>[
                const AppSpinner.inline(),
                const SizedBox(width: AppSpace.xs),
              ] else if (action.icon != null) ...<Widget>[
                Icon(extNativeIcon(action.icon), size: 16, color: effectiveFg),
                const SizedBox(width: AppSpace.xs),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                    color: effectiveFg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
