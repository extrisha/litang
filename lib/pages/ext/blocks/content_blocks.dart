part of '../ext_native_blocks.dart';

class _ItemCardWidget extends StatelessWidget {
  const _ItemCardWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
    this.inPanel = false,
  });

  final ExtNativeItemCardBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;
  final bool inPanel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (badgeFg, badgeBg, _) = extNativeToneColors(p, block.badgeTone);
    final (trailFg, _, _) = extNativeToneColors(p, block.trailingTone);
    final showTrailingIcon = block.trailingIcon != null || block.highlighted;
    final tap = block.actionId == null
        ? null
        : () => onAction(
            block.actionId!,
            value: block.id,
            payload: block.payload ?? <String, dynamic>{'id': block.id},
          );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
                        height: AppType.lineNormal,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (block.badge != null) ...<Widget>[
              const SizedBox(width: AppSpace.sm),
              _buildBadge(block.badge!, badgeFg, badgeBg),
            ],
            if (block.actionId != null &&
                block.meta == null &&
                block.footnote == null &&
                !showTrailingIcon) ...<Widget>[
              const SizedBox(width: AppSpace.xs),
              Icon(Icons.chevron_right, size: 16, color: p.textMuted),
            ],
          ],
        ),
        if (block.tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.sm),
          _buildTags(block.tags),
        ],
        if (block.meta != null ||
            block.footnote != null ||
            showTrailingIcon) ...<Widget>[
          const SizedBox(height: AppSpace.snug),
          Row(
            children: <Widget>[
              if (block.meta != null)
                Expanded(
                  child: Text(
                    block.meta!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                )
              else
                const Spacer(),
              if (showTrailingIcon) ...<Widget>[
                Icon(
                  extNativeIcon(block.trailingIcon ?? 'bookmark'),
                  size: 14,
                  color: block.trailingIcon != null ? trailFg : p.usstRedText,
                ),
                const SizedBox(width: AppSpace.xs),
              ],
              if (block.footnote != null)
                Text(
                  block.footnote!,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              if (block.actionId != null) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                Icon(Icons.chevron_right, size: 16, color: p.textMuted),
              ],
            ],
          ),
        ],
      ],
    );
    if (inPanel) {
      final flat = Container(
        padding: _insetPanelPadding,
        decoration: _insetPanelDecoration(p),
        child: content,
      );
      if (tap == null) return flat;
      return AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: tap,
        child: flat,
      );
    }
    return AppCard(bordered: inSheet, onTap: tap, child: content);
  }
}

class _ArticleCardWidget extends StatelessWidget {
  const _ArticleCardWidget({required this.block, required this.inSheet});

  final ExtNativeArticleCardBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (badgeFg, badgeBg, _) = extNativeToneColors(p, block.badgeTone);
    final hasTopRow =
        block.title != null || block.badge != null || block.meta != null;
    return AppCard(
      bordered: inSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (hasTopRow)
            Row(
              children: <Widget>[
                if (block.title != null)
                  Expanded(
                    child: Text(
                      block.title!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                        height: AppType.lineSnug,
                      ),
                    ),
                  )
                else if (block.badge != null)
                  _buildBadge(block.badge!, badgeFg, badgeBg),
                if (block.title != null && block.badge != null) ...<Widget>[
                  const SizedBox(width: AppSpace.sm),
                  _buildBadge(block.badge!, badgeFg, badgeBg),
                ],
                if (block.meta != null) ...<Widget>[
                  const SizedBox(width: AppSpace.sm),
                  if (block.title == null)
                    Expanded(
                      child: Text(
                        block.meta!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: Text(
                        block.meta!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        softWrap: false,
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                ],
              ],
            ),
          if (block.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            _buildTags(block.tags),
          ],
          if (block.body.trim().isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Text(
              block.body,
              style: TextStyle(
                fontSize: AppType.body,
                color: p.textPrimary,
                height: AppType.lineLoose,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonoBoxWidget extends StatelessWidget {
  const _MonoBoxWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeMonoBoxBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final hasHeader =
        block.title != null ||
        block.subtitle != null ||
        block.actions.isNotEmpty;
    return AppCard(
      bordered: inSheet,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (hasHeader)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.md,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        if (block.title != null)
                          Text(
                            block.title!,
                            style: TextStyle(
                              fontSize: AppType.subhead,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                        if (block.subtitle != null) ...<Widget>[
                          const SizedBox(height: AppSpace.xxs),
                          Text(
                            block.subtitle!,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (block.actions.isNotEmpty)
                    Wrap(
                      spacing: AppSpace.sm,
                      children: <Widget>[
                        for (final act in block.actions)
                          AppPressable(
                            onTap: act.disabled
                                ? null
                                : () => onAction(act.id, payload: act.payload),
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.sm,
                                vertical: AppSpace.xs,
                              ),
                              child: Text(
                                act.label.isEmpty ? act.id : act.label,
                                style: TextStyle(
                                  fontSize: AppType.footnote,
                                  fontWeight: FontWeight.w600,
                                  color: act.tone == ExtNativeTone.danger
                                      ? p.danger
                                      : p.usstRedText,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          Container(
            margin: EdgeInsets.only(
              left: AppSpace.md,
              right: AppSpace.md,
              top: hasHeader ? 0 : AppSpace.md,
              bottom: AppSpace.md,
            ),
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: _insetPanelDecoration(p),
            child: block.lines.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.xl,
                    ),
                    child: Center(
                      child: Text(
                        block.emptyText,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                  )
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpace.md),
                    child: SelectableText(
                      block.lines.join('\n'),
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                        height: AppType.lineNormal,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
