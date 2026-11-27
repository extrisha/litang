import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/async_state.dart';
import '../../widgets/filter_panel.dart';

typedef ExtNativeActionCallback = void Function(
  String actionId, {
  Object? value,
  Object? payload,
});

typedef ExtNativeTextFieldChangedCallback = void Function(
  String fieldId,
  String value,
);

/// 白名单图标名称到 Material Icons 的映射；未知图标安全回退为扩展图标。
IconData extNativeIcon(String? name) {
  switch ((name ?? '').trim()) {
    case 'rate_review':
      return Icons.rate_review_outlined;
    case 'forum':
      return Icons.forum_outlined;
    case 'map':
      return Icons.map_outlined;
    case 'refresh':
      return Icons.refresh_rounded;
    case 'add':
      return Icons.add_rounded;
    case 'bookmark':
      return Icons.bookmark_rounded;
    case 'bookmark_outline':
      return Icons.bookmark_border_rounded;
    case 'search':
      return Icons.search_rounded;
    case 'sync':
      return Icons.sync_rounded;
    case 'tune':
      return Icons.tune_rounded;
    case 'check':
      return Icons.check_rounded;
    case 'info':
      return Icons.info_outline;
    case 'warning':
      return Icons.warning_amber_rounded;
    case 'location':
      return Icons.location_on_outlined;
    case 'notifications':
      return Icons.notifications_outlined;
    case 'apps':
      return Icons.apps_outlined;
    case 'explore':
      return Icons.explore_outlined;
    case 'star':
      return Icons.star_rounded;
    case 'star_outline':
      return Icons.star_outline_rounded;
    case 'storefront':
      return Icons.storefront_outlined;
    case 'restart':
      return Icons.restart_alt_rounded;
    case 'copy':
      return Icons.copy_outlined;
    case 'delete':
      return Icons.delete_outline;
    case 'open_in_new':
      return Icons.open_in_new_rounded;
    case 'school':
      return Icons.school_outlined;
    case 'restaurant':
      return Icons.restaurant_outlined;
    case 'play':
      return Icons.play_arrow_rounded;
    case 'shield':
      return Icons.shield_outlined;
    case 'pin':
      return Icons.pin_outlined;
    case 'radar':
      return Icons.radar_rounded;
    case 'schedule':
      return Icons.schedule_outlined;
    case 'sort':
      return Icons.sort_rounded;
    case 'filter':
      return Icons.filter_list_rounded;
    case 'extension':
    default:
      return Icons.extension_outlined;
  }
}

/// 将语义色调映射至宿主 `AppPalette` 的（前景、浅底、描边）三元组。
(Color fg, Color bg, Color border) extNativeToneColors(
  AppPalette p,
  ExtNativeTone tone,
) {
  return switch (tone) {
    ExtNativeTone.accent => (p.usstRedText, p.redTintBg, p.usstRed),
    ExtNativeTone.success => (
      p.successText,
      p.successFaint,
      p.successBorderSoft,
    ),
    ExtNativeTone.warning => (p.warningText, p.warningBg, p.warningBorder),
    ExtNativeTone.danger => (p.danger, p.dangerBg, p.dangerBorder),
    ExtNativeTone.info => (p.info, p.infoBg, p.info.withValues(alpha: 0.28)),
    ExtNativeTone.neutral => (p.textSecondary, p.surfaceMuted, p.border),
  };
}

/// 构建顶栏动作按钮（图标按钮或紧凑文本按钮）。
Widget buildExtNativeHeaderAction(
  BuildContext context,
  ExtNativeAction action,
  ExtNativeActionCallback onAction,
) {
  final p = context.palette;
  final onTap = (action.disabled || action.loading)
      ? null
      : () => onAction(action.id, payload: action.payload);

  if (action.label.isNotEmpty) {
    final isAccent = action.tone == ExtNativeTone.accent;
    final labelWidget = Text(
      action.label,
      style: const TextStyle(
        fontSize: AppType.footnote,
        fontWeight: FontWeight.w600,
      ),
    );
    final compactShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppRadius.md),
    );
    return Padding(
      padding: const EdgeInsets.only(right: AppSpace.xs),
      child: isAccent
          ? FilledButton.icon(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: p.usstRed,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: AppSpace.xs,
                ),
                minimumSize: const Size(0, 34),
                shape: compactShape,
              ),
              icon: action.loading
                  ? const AppSpinner.onBrand()
                  : Icon(extNativeIcon(action.icon), size: 16),
              label: labelWidget,
            )
          : OutlinedButton.icon(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.md,
                  vertical: AppSpace.xs,
                ),
                minimumSize: const Size(0, 34),
                shape: compactShape,
              ),
              icon: action.loading
                  ? const AppSpinner.inline()
                  : Icon(extNativeIcon(action.icon), size: 16),
              label: labelWidget,
            ),
    );
  }

  return IconButton(
    tooltip: action.tooltip ?? action.id,
    onPressed: onTap,
    iconSize: 20,
    icon: action.loading
        ? const AppSpinner.inline()
        : Icon(
            extNativeIcon(action.icon),
            color: action.tone == ExtNativeTone.accent ? p.usstRedText : null,
          ),
  );
}

/// 构建正文/底栏动作按钮。
Widget buildExtNativeActionButton(
  BuildContext context,
  ExtNativeAction action,
  ExtNativeActionCallback onAction, {
  bool compact = false,
}) {
  final p = context.palette;
  final onTap = (action.disabled || action.loading)
      ? null
      : () => onAction(action.id, payload: action.payload);
  final label = action.label.isEmpty ? action.id : action.label;
  final hasIcon = action.icon != null;
  final isAccent = action.tone == ExtNativeTone.accent;
  final iconWidget = action.loading
      ? (isAccent ? const AppSpinner.onBrand() : const AppSpinner.inline())
      : (hasIcon ? Icon(extNativeIcon(action.icon), size: 16) : null);
  final labelWidget = Text(
    label,
    style: compact
        ? const TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
          )
        : null,
  );
  final compactShape = compact
      ? RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.md),
        )
      : null;

  if (isAccent) {
    final style = FilledButton.styleFrom(
      backgroundColor: p.usstRed,
      minimumSize: compact ? const Size(0, 34) : null,
      padding: compact
          ? const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.xs,
            )
          : null,
      shape: compactShape,
    );
    return iconWidget != null
        ? FilledButton.icon(
            onPressed: onTap,
            style: style,
            icon: iconWidget,
            label: labelWidget,
          )
        : FilledButton(onPressed: onTap, style: style, child: labelWidget);
  }

  final fg = action.tone == ExtNativeTone.danger ? p.danger : null;
  final style = OutlinedButton.styleFrom(
    foregroundColor: fg,
    side: action.tone == ExtNativeTone.danger
        ? BorderSide(color: p.dangerBorder)
        : null,
    minimumSize: compact ? const Size(0, 34) : null,
    padding: compact
        ? const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.xs,
          )
        : null,
    shape: compactShape,
  );
  return iconWidget != null
      ? OutlinedButton.icon(
          onPressed: onTap,
          style: style,
          icon: iconWidget,
          label: labelWidget,
        )
      : OutlinedButton(onPressed: onTap, style: style, child: labelWidget);
}

/// 渲染单个 [ExtNativeBlock] 语义积木。
class ExtNativeBlockWidget extends StatelessWidget {
  const ExtNativeBlockWidget({
    super.key,
    required this.block,
    required this.onAction,
    this.inSheet = false,
    this.textFieldControllerFor,
    this.onTextFieldChanged,
  });

  final ExtNativeBlock block;
  final ExtNativeActionCallback onAction;

  /// 是否渲染在白底 Sheet 内；为 true 时卡片/分组自动加 1px 描边以区分层次
  final bool inSheet;
  final TextEditingController Function(ExtNativeTextFieldBlock field)?
  textFieldControllerFor;
  final ExtNativeTextFieldChangedCallback? onTextFieldChanged;

  @override
  Widget build(BuildContext context) {
    switch (block) {
      case ExtNativeStatusCardBlock b:
        return _StatusCardWidget(
          block: b,
          onAction: onAction,
          inSheet: inSheet,
        );
      case ExtNativeSectionHeaderBlock b:
        return _SectionHeaderWidget(block: b);
      case ExtNativeSectionGroupBlock b:
        return _SectionGroupWidget(
          block: b,
          onAction: onAction,
          inSheet: inSheet,
        );
      case ExtNativeChipsCardBlock b:
        return _ChipsCardWidget(block: b, onAction: onAction, inSheet: inSheet);
      case ExtNativeFeedCardBlock b:
        return _FeedCardWidget(block: b, onAction: onAction, inSheet: inSheet);
      case ExtNativeReviewCardBlock b:
        return _ReviewCardWidget(block: b, inSheet: inSheet);
      case ExtNativeBannerBlock b:
        return AppNoticeBlock(
          title: b.title,
          message: b.message,
          tone: _mapNoticeTone(b.tone),
          action: b.action == null
              ? null
              : buildExtNativeActionButton(
                  context,
                  b.action!,
                  onAction,
                  compact: true,
                ),
        );
      case ExtNativeLogBoxBlock b:
        return _LogBoxWidget(block: b, onAction: onAction, inSheet: inSheet);
      case ExtNativeButtonRowBlock b:
        return Wrap(
          spacing: AppSpace.sm,
          runSpacing: AppSpace.sm,
          children: <Widget>[
            for (final btn in b.buttons)
              buildExtNativeActionButton(context, btn, onAction),
          ],
        );
      case ExtNativeEmptyStateBlock b:
        return AsyncStateView(
          emptyText: b.subtitle == null ? b.title : '${b.title}\n${b.subtitle}',
          emptyIcon: extNativeIcon(b.icon),
          secondaryLabel: b.action?.label,
          onSecondary: b.action == null
              ? null
              : () => onAction(b.action!.id, payload: b.action!.payload),
        );
      case ExtNativeTextFieldBlock b:
        return _TextFieldBlockWidget(
          block: b,
          inSheet: inSheet,
          controller: textFieldControllerFor?.call(b),
          onChanged: onTextFieldChanged,
        );
    }
  }

  AppNoticeTone _mapNoticeTone(ExtNativeTone tone) {
    return switch (tone) {
      ExtNativeTone.success => AppNoticeTone.success,
      ExtNativeTone.warning => AppNoticeTone.warning,
      ExtNativeTone.danger => AppNoticeTone.danger,
      ExtNativeTone.neutral => AppNoticeTone.neutral,
      ExtNativeTone.accent || ExtNativeTone.info => AppNoticeTone.info,
    };
  }
}

AppIconTone _iconToneOf(ExtNativeTone tone) {
  return switch (tone) {
    ExtNativeTone.accent => AppIconTone.brand,
    ExtNativeTone.success => AppIconTone.success,
    ExtNativeTone.warning => AppIconTone.warning,
    ExtNativeTone.danger => AppIconTone.danger,
    ExtNativeTone.info => AppIconTone.info,
    ExtNativeTone.neutral => AppIconTone.neutral,
  };
}

class _StatusCardWidget extends StatelessWidget {
  const _StatusCardWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeStatusCardBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg, _) = extNativeToneColors(p, block.tone);
    return AppCard(
      bordered: inSheet,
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
                  size: 40,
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
                            numeric: true,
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
              ],
            ],
          ),
          if (block.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.tight,
              runSpacing: AppSpace.xs,
              children: <Widget>[
                for (final tag in block.tags) AppTag(tag, dense: true),
              ],
            ),
          ],
          if (block.metrics.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.snug,
              ),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Row(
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
            ),
          ],
        ],
      ),
    );
  }
}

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

class _SectionGroupWidgetState extends State<_SectionGroupWidget> {
  final Map<String, GlobalKey> _selectKeys = <String, GlobalKey>{};
  String? _openSelectId;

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
                trailingIcon: Icons.keyboard_arrow_down_rounded,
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
        return AppTile(
          icon: icon,
          title: item.title,
          subtitle: item.subtitle,
          destructive: item.destructive,
          busy: item.busy,
          trailing: Icon(Icons.chevron_right, size: 18, color: p.textMuted),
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

class _FeedCardWidget extends StatelessWidget {
  const _FeedCardWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeFeedCardBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (badgeFg, badgeBg, _) = extNativeToneColors(p, block.badgeTone);
    return AppCard(
      bordered: inSheet,
      onTap: block.actionId == null
          ? null
          : () => onAction(
              block.actionId!,
              value: block.id,
              payload: block.payload ?? <String, dynamic>{'id': block.id},
            ),
      child: Column(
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
                AppTag(
                  block.badge!,
                  color: badgeFg,
                  background: badgeBg,
                  emphasis: true,
                  numeric: true,
                ),
              ],
              if (block.actionId != null &&
                  block.meta == null &&
                  block.footnote == null &&
                  !block.favorited) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                Icon(Icons.chevron_right, size: 16, color: p.textMuted),
              ],
            ],
          ),
          if (block.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.tight,
              runSpacing: AppSpace.xs,
              children: <Widget>[
                for (final tag in block.tags) AppTag(tag, dense: true),
              ],
            ),
          ],
          if (block.meta != null ||
              block.footnote != null ||
              block.favorited) ...<Widget>[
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
                if (block.favorited) ...<Widget>[
                  Icon(Icons.bookmark_rounded, size: 14, color: p.usstRedText),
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
      ),
    );
  }
}

class _ReviewCardWidget extends StatelessWidget {
  const _ReviewCardWidget({required this.block, required this.inSheet});

  final ExtNativeReviewCardBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (badgeFg, badgeBg, _) = extNativeToneColors(p, block.badgeTone);
    return AppCard(
      bordered: inSheet,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (block.badge != null || block.meta != null)
            Row(
              children: <Widget>[
                if (block.badge != null)
                  AppTag(
                    block.badge!,
                    color: badgeFg,
                    background: badgeBg,
                    emphasis: true,
                    numeric: true,
                  ),
                const Spacer(),
                if (block.meta != null)
                  Text(
                    block.meta!,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
              ],
            ),
          if (block.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.tight,
              runSpacing: AppSpace.xs,
              children: <Widget>[
                for (final tag in block.tags) AppTag(tag, dense: true),
              ],
            ),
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

class _LogBoxWidget extends StatelessWidget {
  const _LogBoxWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeLogBoxBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      bordered: inSheet,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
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
                      Text(
                        block.title,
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
            margin: const EdgeInsets.only(
              left: AppSpace.md,
              right: AppSpace.md,
              bottom: AppSpace.md,
            ),
            constraints: const BoxConstraints(maxHeight: 220),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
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

class _TextFieldBlockWidget extends StatelessWidget {
  const _TextFieldBlockWidget({
    required this.block,
    required this.inSheet,
    this.controller,
    this.onChanged,
  });

  final ExtNativeTextFieldBlock block;
  final bool inSheet;
  final TextEditingController? controller;
  final ExtNativeTextFieldChangedCallback? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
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
          TextField(
            controller: controller,
            autofocus: block.autofocus,
            maxLines: block.maxLines,
            cursorColor: p.usstRedText,
            style: TextStyle(fontSize: AppType.body, color: p.textPrimary),
            decoration: InputDecoration(
              hintText: block.placeholder,
              hintStyle: TextStyle(
                fontSize: AppType.footnote,
                color: p.textMuted,
              ),
              filled: true,
              fillColor: p.surfaceSubtle,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.snug,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: p.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: p.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
                borderSide: BorderSide(color: p.usstRed),
              ),
            ),
            onChanged: (value) => onChanged?.call(block.id, value),
          ),
        ],
      ),
    );
  }
}
