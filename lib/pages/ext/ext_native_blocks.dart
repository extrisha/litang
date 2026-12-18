import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_data_image.dart';
import '../../widgets/app_motion.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_slider.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/async_state.dart';
import '../../widgets/filter_panel.dart';
import 'ext_native_grid_map.dart';

typedef ExtNativeActionCallback = void Function(
  String actionId, {
  Object? value,
  Object? payload,
});

typedef ExtNativeTextFieldChangedCallback = void Function(
  String fieldId,
  String value,
);

/// 弹出 iOS 观感的居中确认弹窗（对应 `ui.confirm`）。
Future<bool> showExtNativeConfirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  required String confirmLabel,
  required String cancelLabel,
  required ExtNativeTone tone,
}) async {
  final p = context.palette;
  final confirmColor = switch (tone) {
    ExtNativeTone.warning => p.warning,
    ExtNativeTone.accent => p.usstRedText,
    _ => null,
  };
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (_) => AppAlertDialog<bool>(
      title: title,
      message: message,
      actions: <AppAlertAction<bool>>[
        AppAlertAction<bool>(label: cancelLabel, result: false, isCancel: true),
        AppAlertAction<bool>(
          label: confirmLabel,
          result: true,
          destructive: tone == ExtNativeTone.danger,
          color: confirmColor,
        ),
      ],
    ),
  );
  return confirmed == true;
}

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
    case 'qr_code':
      return Icons.qr_code_2_rounded;
    case 'credit_card':
      return Icons.credit_card_outlined;
    case 'local_library':
      return Icons.local_library_outlined;
    case 'event_seat':
      return Icons.event_seat_outlined;
    case 'receipt':
      return Icons.receipt_long_outlined;
    case 'pause':
      return Icons.pause_circle_outline_rounded;
    case 'logout':
      return Icons.logout_rounded;
    case 'close':
      return Icons.close_rounded;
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

const _compactActionPadding = EdgeInsets.symmetric(
  horizontal: AppSpace.md,
  vertical: AppSpace.xs,
);
const _compactActionMinSize = Size(0, 34);
const _compactActionTextStyle = TextStyle(
  fontSize: AppType.footnote,
  fontWeight: FontWeight.w600,
);
const _insetPanelPadding = EdgeInsets.symmetric(
  horizontal: AppSpace.md,
  vertical: AppSpace.snug,
);

BoxDecoration _insetPanelDecoration(AppPalette palette) => BoxDecoration(
  color: palette.surfaceSubtle,
  borderRadius: BorderRadius.circular(AppRadius.md),
);

RoundedRectangleBorder _compactActionShape() =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md));

VoidCallback? _actionOnTap(
  ExtNativeAction action,
  ExtNativeActionCallback onAction,
) => (action.disabled || action.loading)
    ? null
    : () => onAction(action.id, payload: action.payload);

Widget _buildTags(Iterable<String> tags) => Wrap(
  spacing: AppSpace.tight,
  runSpacing: AppSpace.xs,
  children: <Widget>[for (final tag in tags) AppTag(tag, dense: true)],
);

Widget _buildNumericBadge(String label, Color fg, Color bg) =>
    AppTag(label, color: fg, background: bg, emphasis: true, numeric: true);

/// 构建顶栏动作按钮（图标按钮或紧凑文本按钮）。
Widget buildExtNativeHeaderAction(
  BuildContext context,
  ExtNativeAction action,
  ExtNativeActionCallback onAction,
) {
  final p = context.palette;
  final onTap = _actionOnTap(action, onAction);

  if (action.label.isNotEmpty) {
    final isAccent = action.tone == ExtNativeTone.accent;
    final labelWidget = Text(action.label, style: _compactActionTextStyle);
    final compactShape = _compactActionShape();
    final icon = action.loading
        ? (isAccent ? const AppSpinner.onBrand() : const AppSpinner.inline())
        : Icon(extNativeIcon(action.icon), size: 16);
    return Padding(
      padding: const EdgeInsets.only(right: AppSpace.xs),
      child: isAccent
          ? FilledButton.icon(
              onPressed: onTap,
              style: FilledButton.styleFrom(
                backgroundColor: p.usstRed,
                padding: _compactActionPadding,
                minimumSize: _compactActionMinSize,
                shape: compactShape,
              ),
              icon: icon,
              label: labelWidget,
            )
          : OutlinedButton.icon(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                padding: _compactActionPadding,
                minimumSize: _compactActionMinSize,
                shape: compactShape,
              ),
              icon: icon,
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
  final onTap = _actionOnTap(action, onAction);
  final label = action.label.isEmpty ? action.id : action.label;
  final hasIcon = action.icon != null;
  final isAccent = action.tone == ExtNativeTone.accent;
  final iconWidget = action.loading
      ? (isAccent ? const AppSpinner.onBrand() : const AppSpinner.inline())
      : (hasIcon ? Icon(extNativeIcon(action.icon), size: 16) : null);
  final labelWidget = Text(
    label,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: compact ? _compactActionTextStyle : null,
  );
  final compactShape = compact ? _compactActionShape() : null;

  if (isAccent) {
    final style = FilledButton.styleFrom(
      backgroundColor: p.usstRed,
      minimumSize: compact ? _compactActionMinSize : null,
      padding: compact ? _compactActionPadding : null,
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
    minimumSize: compact ? _compactActionMinSize : null,
    padding: compact ? _compactActionPadding : null,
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
          onTextFieldChanged: onTextFieldChanged,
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
        return LayoutBuilder(
          builder: (context, constraints) {
            final useEqualRow =
                b.buttons.length <= 3 &&
                constraints.maxWidth >= b.buttons.length * 92;
            final buttons = <Widget>[
              for (final button in b.buttons)
                buildExtNativeActionButton(context, button, onAction),
            ];
            if (!useEqualRow) {
              return Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: buttons,
              );
            }
            return Row(
              children: <Widget>[
                for (var i = 0; i < buttons.length; i++) ...<Widget>[
                  if (i > 0) const SizedBox(width: AppSpace.sm),
                  Expanded(child: buttons[i]),
                ],
              ],
            );
          },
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
      case ExtNativeImageBlock b:
        return _ImageBlockWidget(
          block: b,
          onAction: onAction,
          inSheet: inSheet,
        );
      case ExtNativeGridMapBlock b:
        return SizedBox(
          height: 360,
          child: ExtNativeGridMapWidget(block: b, onAction: onAction),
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
    this.onTextFieldChanged,
    required this.inSheet,
  });

  final ExtNativeStatusCardBlock block;
  final ExtNativeActionCallback onAction;
  final ExtNativeTextFieldChangedCallback? onTextFieldChanged;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg, _) = extNativeToneColors(p, block.tone);
    final isChevronOnly = block.cardActionMode == 'chevron';
    final upperBody = Padding(
      padding: const EdgeInsets.all(AppSpace.lg),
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
              ] else if (block.cardActionId != null) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                if (isChevronOnly)
                  AppPressable(
                    highlight: false,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    tooltip: block.cardActionTooltip ?? '打开详情',
                    tooltipTriggerMode: TooltipTriggerMode.manual,
                    onTap: () => onAction(
                      block.cardActionId!,
                      payload: block.cardActionPayload,
                    ),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Center(
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  )
                else
                  Icon(
                    Icons.chevron_right_rounded,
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
            Container(
              padding: _insetPanelPadding,
              decoration: _insetPanelDecoration(p),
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
          if (block.media != null) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            Center(
              child: AppDataImage(
                dataUri: block.media!.dataUri,
                size: block.media!.size,
                lightCanvas: block.media!.lightCanvas,
                semanticLabel:
                    block.media!.tooltip ?? block.media!.caption ?? '图片',
                onTap: block.media!.actionId == null
                    ? null
                    : () => onAction(
                        block.media!.actionId!,
                        payload: block.media!.payload,
                      ),
              ),
            ),
            if (block.media!.caption != null) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              Center(
                child: Text(
                  block.media!.caption!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ],
          ],
        ],
      ),
    );

    final hasFooterPanel =
        block.footerItems.isNotEmpty || block.footerEmptyText != null;

    return AppCard(
      bordered: inSheet,
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (block.cardActionId != null && !isChevronOnly)
            AppPressable(
              borderRadius: BorderRadius.circular(AppRadius.card),
              onTap: () => onAction(
                block.cardActionId!,
                payload: block.cardActionPayload,
              ),
              child: upperBody,
            )
          else
            upperBody,
          if (block.footerSearch != null)
            _StatusCardFooterSearch(
              search: block.footerSearch!,
              onAction: onAction,
              onTextFieldChanged: onTextFieldChanged,
            ),
          if (hasFooterPanel)
            _StatusCardFooterPanel(
              items: block.footerItems,
              emptyText: block.footerEmptyText,
              note: block.footerNote,
              onAction: onAction,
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

class _StatusCardFooterSearch extends StatefulWidget {
  const _StatusCardFooterSearch({
    required this.search,
    required this.onAction,
    this.onTextFieldChanged,
  });

  final ExtNativeCardSearchBar search;
  final ExtNativeActionCallback onAction;
  final ExtNativeTextFieldChangedCallback? onTextFieldChanged;

  @override
  State<_StatusCardFooterSearch> createState() =>
      _StatusCardFooterSearchState();
}

class _StatusCardFooterSearchState extends State<_StatusCardFooterSearch> {
  TextEditingController? _controller;

  bool get _isInlineInput => widget.search.fieldId != null;

  @override
  void initState() {
    super.initState();
    if (_isInlineInput) {
      _controller = TextEditingController(text: widget.search.value);
    }
  }

  @override
  void didUpdateWidget(covariant _StatusCardFooterSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_isInlineInput) {
      final ctrl = _controller ??= TextEditingController(
        text: widget.search.value,
      );
      if (widget.search.value != oldWidget.search.value &&
          ctrl.text != widget.search.value) {
        ctrl.value = TextEditingValue(
          text: widget.search.value,
          selection: TextSelection.collapsed(
            offset: widget.search.value.length,
          ),
        );
      }
    } else {
      _controller?.dispose();
      _controller = null;
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _handleChanged(String value) {
    final fieldId = widget.search.fieldId;
    if (fieldId != null) {
      widget.onTextFieldChanged?.call(fieldId, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final search = widget.search;
    final trailing = search.trailingAction;
    final active = search.trailingActive;

    final Widget searchField;
    if (_isInlineInput) {
      searchField = AppSearchField(
        controller: _controller!,
        hintText: search.placeholder,
        onChanged: _handleChanged,
        onClear: () => _handleChanged(''),
      );
    } else {
      searchField = AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () {
          final id = search.actionId;
          if (id != null) widget.onAction(id);
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.snug),
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: BorderRadius.circular(AppRadius.md),
            border: Border.all(color: p.border, width: 0.8),
          ),
          child: Row(
            children: <Widget>[
              Icon(Icons.search, size: 17, color: p.textSecondary),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  search.placeholder,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.lg,
        right: AppSpace.lg,
        bottom: AppSpace.lg,
      ),
      child: Row(
        children: <Widget>[
          Expanded(child: searchField),
          if (trailing != null) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            AppPressable(
              highlight: false,
              tooltip:
                  trailing.tooltip ??
                  (trailing.label.isNotEmpty ? trailing.label : trailing.id),
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: (trailing.disabled || trailing.loading)
                  ? null
                  : () =>
                        widget.onAction(trailing.id, payload: trailing.payload),
              child: SizedBox(
                width: 40,
                height: 40,
                child: Center(
                  child: trailing.loading
                      ? const AppSpinner.inline()
                      : Icon(
                          extNativeIcon(trailing.icon),
                          size: 22,
                          color: active
                              ? p.star
                              : (trailing.tone == ExtNativeTone.accent
                                    ? p.usstRedText
                                    : p.textSecondary),
                        ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusCardFooterPanel extends StatelessWidget {
  const _StatusCardFooterPanel({
    required this.items,
    this.emptyText,
    this.note,
    required this.onAction,
  });

  final List<ExtNativeCardListItem> items;
  final String? emptyText;
  final String? note;
  final ExtNativeActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.only(
        left: AppSpace.lg,
        right: AppSpace.lg,
        bottom: AppSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (items.isNotEmpty)
            for (var i = 0; i < items.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: AppSpace.sm),
              _StatusCardFooterItemRow(item: items[i], onAction: onAction),
            ]
          else if (emptyText != null)
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.md,
              ),
              decoration: _insetPanelDecoration(p),
              child: Text(
                emptyText!,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textSecondary,
                ),
              ),
            ),
          if (note != null) ...<Widget>[
            const SizedBox(height: AppSpace.xs),
            Text(
              note!,
              style: TextStyle(fontSize: AppType.caption2, color: p.textMuted),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusCardFooterItemRow extends StatelessWidget {
  const _StatusCardFooterItemRow({required this.item, required this.onAction});

  final ExtNativeCardListItem item;
  final ExtNativeActionCallback onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, bg, _) = extNativeToneColors(p, item.badgeTone);
    final content = Padding(
      padding: _insetPanelPadding,
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  item.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
                if (item.subtitle != null) ...<Widget>[
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    item.subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (item.badge != null) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            AppTag(item.badge!, color: fg, background: bg, dense: true),
          ],
        ],
      ),
    );

    return Container(
      key: ValueKey<String>('status-footer-item-${item.id}'),
      decoration: _insetPanelDecoration(p),
      child: item.actionId != null
          ? AppPressable(
              borderRadius: BorderRadius.circular(AppRadius.md),
              onTap: () => onAction(item.actionId!, payload: item.payload),
              builder: (context, pressed) =>
                  PressScaleContent(pressed: pressed, child: content),
            )
          : content,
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
              ? Icon(Icons.chevron_right, size: 18, color: p.textMuted)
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
                    Icon(Icons.chevron_right, size: 18, color: p.textMuted),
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
                _buildNumericBadge(block.badge!, badgeFg, badgeBg),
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
            _buildTags(block.tags),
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
                  _buildNumericBadge(block.badge!, badgeFg, badgeBg),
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
    final borderRadius = BorderRadius.circular(AppRadius.md);
    final border = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: p.border),
    );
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
              contentPadding: _insetPanelPadding,
              border: border,
              enabledBorder: border,
              focusedBorder: border.copyWith(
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

class _ImageBlockWidget extends StatelessWidget {
  const _ImageBlockWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
  });

  final ExtNativeImageBlock block;
  final ExtNativeActionCallback onAction;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final img = Center(
      child: AppDataImage(
        dataUri: block.dataUri,
        size: block.size,
        lightCanvas: block.lightCanvas,
        semanticLabel: block.tooltip ?? block.caption ?? '图片',
        onTap: block.actionId == null
            ? null
            : () => onAction(block.actionId!, payload: block.payload),
      ),
    );
    if (block.caption == null) {
      return img;
    }
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          img,
          const SizedBox(height: AppSpace.md),
          Text(
            block.caption!,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
