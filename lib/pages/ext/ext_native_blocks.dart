import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_asset_resolver.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_data_image.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_progress.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_slider.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/async_state.dart';
import '../../widgets/filter_panel.dart';
import 'ext_icon_registry.dart';

part 'blocks/status_panel_blocks.dart';
part 'blocks/section_blocks.dart';
part 'blocks/content_blocks.dart';
part 'blocks/data_input_blocks.dart';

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

/// 图标名称到 Material Icons 线框态的映射（复用统一注册表）。
IconData extNativeIcon(String? name) => extIconOutlined(name);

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

Widget _buildBadge(String label, Color fg, Color bg) =>
    AppTag(label, color: fg, background: bg, emphasis: true);

AppDataImageBackground _mapImageBackground(ExtNativeImageBackground bg) {
  return switch (bg) {
    ExtNativeImageBackground.light => AppDataImageBackground.light,
    ExtNativeImageBackground.dark => AppDataImageBackground.dark,
    ExtNativeImageBackground.auto => AppDataImageBackground.auto,
  };
}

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
    this.pluginId,
    this.inSheet = false,
    this.inPanel = false,
    this.textFieldControllerFor,
    this.textFieldFocusNodeFor,
    this.onTextFieldChanged,
  });

  final ExtNativeBlock block;
  final ExtNativeActionCallback onAction;

  /// 当前所属扩展 ID（用于解析包内相对路径静态资源，如 `image.asset`）。
  final String? pluginId;

  /// 是否渲染在白底 Sheet 内；为 true 时卡片/分组自动加 1px 描边以区分层次
  final bool inSheet;

  /// 是否渲染在 `panel` 容器内；为 true 时子积木去外框扁平排布，避免双重套框
  final bool inPanel;
  final TextEditingController Function(ExtNativeTextFieldBlock field)?
  textFieldControllerFor;
  final FocusNode Function(ExtNativeTextFieldBlock field)?
  textFieldFocusNodeFor;
  final ExtNativeTextFieldChangedCallback? onTextFieldChanged;

  @override
  Widget build(BuildContext context) {
    switch (block) {
      case ExtNativeStatusCardBlock b:
        return _StatusCardWidget(
          block: b,
          onAction: onAction,
          inSheet: inSheet,
          inPanel: inPanel,
        );
      case ExtNativePanelBlock b:
        return _PanelWidget(
          block: b,
          onAction: onAction,
          pluginId: pluginId,
          inSheet: inSheet,
          textFieldControllerFor: textFieldControllerFor,
          textFieldFocusNodeFor: textFieldFocusNodeFor,
          onTextFieldChanged: onTextFieldChanged,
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
      case ExtNativeItemCardBlock b:
        return _ItemCardWidget(
          block: b,
          onAction: onAction,
          inSheet: inSheet,
          inPanel: inPanel,
        );
      case ExtNativeArticleCardBlock b:
        return _ArticleCardWidget(block: b, inSheet: inSheet);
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
      case ExtNativeMonoBoxBlock b:
        return _MonoBoxWidget(block: b, onAction: onAction, inSheet: inSheet);
      case ExtNativeMetricGridBlock b:
        return _MetricGridWidget(block: b, inSheet: inSheet);
      case ExtNativeProgressCardBlock b:
        return _ProgressCardWidget(block: b, inSheet: inSheet);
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
          inPanel: inPanel,
          controller: textFieldControllerFor?.call(b),
          focusNode: textFieldFocusNodeFor?.call(b),
          onChanged: onTextFieldChanged,
          onAction: onAction,
        );
      case ExtNativeImageBlock b:
        return _ImageBlockWidget(
          block: b,
          pluginId: pluginId,
          onAction: onAction,
          inSheet: inSheet,
          inPanel: inPanel,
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
