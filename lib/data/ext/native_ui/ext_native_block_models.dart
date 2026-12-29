part of '../ext_native_ui_models.dart';

/// 原生语义积木基类；未知 `type` 在解析阶段被安全跳过。
@immutable
sealed class ExtNativeBlock {
  const ExtNativeBlock();

  static ExtNativeBlock? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final type = _str(m['type']).toLowerCase();
    switch (type) {
      case 'status_card':
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        return ExtNativeStatusCardBlock(
          title: title,
          subtitle: _optStr(m['subtitle']),
          tone: ExtNativeTone.parse(m['tone']),
          icon: _optStr(m['icon']),
          badge: _optStr(m['badge']),
          tags: _parseTags(m['tags']),
          metrics: ExtNativeMetric.parseList(m['metrics']),
          primaryAction: ExtNativeAction.tryFromJson(m['primaryAction']),
          cardActionId: _optStr(m['cardActionId']),
          cardActionPayload: m['cardActionPayload'],
          highlight: ExtNativeCardHighlight.tryFromJson(m['highlight']),
          actions: ExtNativeAction.parseList(m['actions'], max: 4),
        );

      case 'panel':
        final rawChildren = m['children'];
        final children = <ExtNativeBlock>[];
        if (rawChildren is List) {
          for (final item in rawChildren) {
            if (item is Map && _str(item['type']).toLowerCase() == 'panel') {
              continue;
            }
            final parsed = tryFromJson(item);
            if (parsed != null && parsed is! ExtNativePanelBlock) {
              children.add(parsed);
              if (children.length >= kExtNativeMaxPanelChildren) break;
            }
          }
        }
        final highlight = ExtNativeCardHighlight.tryFromJson(m['highlight']);
        final actions = ExtNativeAction.parseList(m['actions'], max: 4);
        if (children.isEmpty && highlight == null && actions.isEmpty) {
          return null;
        }
        return ExtNativePanelBlock(
          title: _optStr(m['title']),
          subtitle: _optStr(m['subtitle']),
          icon: _optStr(m['icon']),
          tone: ExtNativeTone.parse(m['tone']),
          badge: _optStr(m['badge']),
          headerAction: ExtNativeAction.tryFromJson(m['headerAction']),
          highlight: highlight,
          actions: actions,
          children: List<ExtNativeBlock>.unmodifiable(children),
        );

      case 'section_header':
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        return ExtNativeSectionHeaderBlock(
          title: title,
          trailingText: _optStr(m['trailingText']),
          prominent:
              m['prominent'] == true ||
              _str(m['style']).toLowerCase() == 'section',
        );

      case 'section_group':
        final rawItems = m['items'];
        final items = <ExtNativeGroupItem>[];
        if (rawItems is List) {
          for (final item in rawItems) {
            final parsed = ExtNativeGroupItem.tryFromJson(item);
            if (parsed != null) items.add(parsed);
          }
        }
        if (items.isEmpty) return null;
        return ExtNativeSectionGroupBlock(
          items: List<ExtNativeGroupItem>.unmodifiable(items),
        );

      case 'chips_card':
        final actionId = _str(m['actionId']);
        final options = ExtNativeOption.parseList(m['options']);
        if (actionId.isEmpty || options.isEmpty) return null;
        return ExtNativeChipsCardBlock(
          title: _optStr(m['title']),
          actionId: actionId,
          selected: (m['selected'] ?? '').toString(),
          options: options,
          note: _optStr(m['note']),
          disabled: m['disabled'] == true,
        );

      case 'item_card':
        final id = _str(m['id']);
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        return ExtNativeItemCardBlock(
          id: id.isEmpty ? title : id,
          title: title,
          subtitle: _optStr(m['subtitle']),
          badge: _optStr(m['badge']),
          badgeTone: ExtNativeTone.parse(
            m['badgeTone'],
            fallback: ExtNativeTone.accent,
          ),
          tags: _parseTags(m['tags']),
          meta: _optStr(m['meta']),
          footnote: _optStr(m['footnote']),
          trailingIcon: _optStr(m['trailingIcon']),
          trailingTone: ExtNativeTone.parse(m['trailingTone']),
          highlighted: m['highlighted'] == true,
          actionId: _optStr(m['actionId']),
          payload: m['payload'],
        );

      case 'article_card':
        final body = (m['body'] ?? '').toString();
        return ExtNativeArticleCardBlock(
          title: _optStr(m['title']),
          badge: _optStr(m['badge']),
          badgeTone: ExtNativeTone.parse(
            m['badgeTone'],
            fallback: ExtNativeTone.accent,
          ),
          meta: _optStr(m['meta']),
          tags: _parseTags(m['tags']),
          body: body,
        );

      case 'banner':
        final message = _str(m['message']);
        if (message.isEmpty) return null;
        return ExtNativeBannerBlock(
          title: _optStr(m['title']),
          message: message,
          tone: ExtNativeTone.parse(m['tone'], fallback: ExtNativeTone.info),
          action: ExtNativeAction.tryFromJson(m['action']),
        );

      case 'mono_box':
        final rawLines = m['lines'];
        final lines = <String>[];
        if (rawLines is List) {
          for (final item in rawLines) {
            lines.add(item.toString());
            if (lines.length >= kExtNativeMaxMonoLines) break;
          }
        }
        return ExtNativeMonoBoxBlock(
          title: _optStr(m['title']),
          subtitle: _optStr(m['subtitle']),
          lines: List<String>.unmodifiable(lines),
          emptyText: _optStr(m['emptyText']) ?? '暂无内容',
          actions: ExtNativeAction.parseList(m['actions'], max: 4),
        );

      case 'metric_grid':
        final items = ExtNativeMetric.parseList(m['items'], max: 12);
        if (items.isEmpty) return null;
        final rawCols = (m['columns'] as num?)?.toInt() ?? 2;
        return ExtNativeMetricGridBlock(
          title: _optStr(m['title']),
          columns: rawCols.clamp(2, 4),
          items: items,
        );

      case 'progress_card':
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        final rawVal = (m['value'] as num?)?.toDouble() ?? 0.0;
        final safeVal = rawVal.isFinite ? rawVal.clamp(0.0, 1.0) : 0.0;
        return ExtNativeProgressCardBlock(
          title: title,
          subtitle: _optStr(m['subtitle']),
          value: safeVal,
          valueLabel: _optStr(m['valueLabel']),
          tone: ExtNativeTone.parse(m['tone'], fallback: ExtNativeTone.accent),
          footnote: _optStr(m['footnote']),
        );

      case 'button_row':
        final buttons = ExtNativeAction.parseList(m['buttons'], max: 6);
        if (buttons.isEmpty) return null;
        return ExtNativeButtonRowBlock(buttons: buttons);

      case 'empty_state':
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        return ExtNativeEmptyStateBlock(
          title: title,
          subtitle: _optStr(m['subtitle']),
          icon: _optStr(m['icon']),
          action: ExtNativeAction.tryFromJson(m['action']),
        );

      case 'text_field':
        final id = _str(m['id']);
        if (id.isEmpty) return null;
        final rawLines = (m['maxLines'] as num?)?.toInt() ?? 1;
        final searchStyle = _str(m['style']).toLowerCase() == 'search';
        return ExtNativeTextFieldBlock(
          id: id,
          label: _optStr(m['label']),
          placeholder: _optStr(m['placeholder']) ?? '',
          value: (m['value'] ?? '').toString(),
          maxLines: searchStyle ? 1 : rawLines.clamp(1, 6),
          autofocus: m['autofocus'] == true,
          searchStyle: searchStyle,
          trailingAction: ExtNativeAction.tryFromJson(m['trailingAction']),
          trailingActive: m['trailingActive'] == true,
        );

      case 'image':
        final rawDataUri = _str(m['dataUri']);
        final hasDataUri =
            rawDataUri.startsWith('data:image/') &&
            rawDataUri.contains(';base64,');
        final rawAsset = _str(m['asset']);
        final normalizedAsset = rawAsset.isEmpty
            ? null
            : tryNormalizeExtAssetPath(rawAsset);
        final hasAsset =
            normalizedAsset != null &&
            ExtAssetResolver.isAllowedNativeImagePath(normalizedAsset);
        if (!hasDataUri && !hasAsset) {
          return null;
        }
        final rawSize = (m['size'] as num?)?.toDouble() ?? 220.0;
        final rawAspect = (m['aspectRatio'] as num?)?.toDouble();
        final aspectRatio =
            rawAspect != null && rawAspect.isFinite && rawAspect > 0
            ? rawAspect.clamp(0.25, 4.0).toDouble()
            : null;
        return ExtNativeImageBlock(
          dataUri: hasDataUri ? rawDataUri : null,
          asset: hasAsset ? normalizedAsset : null,
          caption: _optStr(m['caption']),
          size: rawSize.clamp(64.0, 320.0),
          fullWidth: m['fullWidth'] == true,
          aspectRatio: aspectRatio,
          fit: ExtNativeImageFit.parse(m['fit']),
          background: ExtNativeImageBackground.parse(m['background']),
          actionId: _optStr(m['actionId']),
          tooltip: _optStr(m['tooltip']),
          payload: m['payload'],
        );

      default:
        return null;
    }
  }

  static List<String> _parseTags(Object? raw) {
    if (raw is! List) return const <String>[];
    final out = <String>[];
    for (final item in raw) {
      final tag = _str(item);
      if (tag.isNotEmpty) {
        out.add(tag);
        if (out.length >= kExtNativeMaxTags) break;
      }
    }
    return List<String>.unmodifiable(out);
  }

  static List<ExtNativeBlock> parseList(Object? raw) {
    if (raw is! List) return const <ExtNativeBlock>[];
    final out = <ExtNativeBlock>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= kExtNativeMaxBlocks) break;
      }
    }
    return List<ExtNativeBlock>.unmodifiable(out);
  }
}

/// `status_card` 底部的单条核心指标。
@immutable
class ExtNativeMetric {
  const ExtNativeMetric({required this.label, required this.value});

  final String label;
  final String value;

  static ExtNativeMetric? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final label = _str(m['label']);
    final value = _str(m['value']);
    if (label.isEmpty || value.isEmpty) return null;
    return ExtNativeMetric(label: label, value: value);
  }

  static List<ExtNativeMetric> parseList(Object? raw, {int max = 4}) {
    if (raw is! List) return const <ExtNativeMetric>[];
    final out = <ExtNativeMetric>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= max) break;
      }
    }
    return List<ExtNativeMetric>.unmodifiable(out);
  }
}

/// `status_card` 主体高亮信息区。
@immutable
class ExtNativeCardHighlight {
  const ExtNativeCardHighlight({
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeTone = ExtNativeTone.neutral,
    this.centered = false,
  });

  final String title;
  final String? subtitle;
  final String? badge;
  final ExtNativeTone badgeTone;
  final bool centered;

  static ExtNativeCardHighlight? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final title = _str(m['title']);
    if (title.isEmpty) return null;
    return ExtNativeCardHighlight(
      title: title,
      subtitle: _optStr(m['subtitle']),
      badge: _optStr(m['badge']),
      badgeTone: ExtNativeTone.parse(
        m['badgeTone'],
        fallback: ExtNativeTone.neutral,
      ),
      centered: m['centered'] == true,
    );
  }
}

final class ExtNativeStatusCardBlock extends ExtNativeBlock {
  const ExtNativeStatusCardBlock({
    required this.title,
    this.subtitle,
    this.tone = ExtNativeTone.neutral,
    this.icon,
    this.badge,
    this.tags = const <String>[],
    this.metrics = const <ExtNativeMetric>[],
    this.primaryAction,
    this.cardActionId,
    this.cardActionPayload,
    this.highlight,
    this.actions = const <ExtNativeAction>[],
  });

  final String title;
  final String? subtitle;
  final ExtNativeTone tone;
  final String? icon;
  final String? badge;
  final List<String> tags;
  final List<ExtNativeMetric> metrics;
  final ExtNativeAction? primaryAction;
  final String? cardActionId;
  final Object? cardActionPayload;
  final ExtNativeCardHighlight? highlight;
  final List<ExtNativeAction> actions;
}

final class ExtNativePanelBlock extends ExtNativeBlock {
  const ExtNativePanelBlock({
    this.title,
    this.subtitle,
    this.icon,
    this.tone = ExtNativeTone.neutral,
    this.badge,
    this.headerAction,
    this.highlight,
    this.actions = const <ExtNativeAction>[],
    required this.children,
  });

  final String? title;
  final String? subtitle;
  final String? icon;
  final ExtNativeTone tone;
  final String? badge;
  final ExtNativeAction? headerAction;
  final ExtNativeCardHighlight? highlight;
  final List<ExtNativeAction> actions;
  final List<ExtNativeBlock> children;
}

final class ExtNativeSectionHeaderBlock extends ExtNativeBlock {
  const ExtNativeSectionHeaderBlock({
    required this.title,
    this.trailingText,
    this.prominent = false,
  });

  final String title;
  final String? trailingText;
  final bool prominent;
}

final class ExtNativeSectionGroupBlock extends ExtNativeBlock {
  const ExtNativeSectionGroupBlock({required this.items});

  final List<ExtNativeGroupItem> items;
}

final class ExtNativeChipsCardBlock extends ExtNativeBlock {
  const ExtNativeChipsCardBlock({
    this.title,
    required this.actionId,
    required this.selected,
    required this.options,
    this.note,
    this.disabled = false,
  });

  final String? title;
  final String actionId;
  final String selected;
  final List<ExtNativeOption> options;
  final String? note;
  final bool disabled;
}

final class ExtNativeItemCardBlock extends ExtNativeBlock {
  const ExtNativeItemCardBlock({
    required this.id,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeTone = ExtNativeTone.accent,
    this.tags = const <String>[],
    this.meta,
    this.footnote,
    this.trailingIcon,
    this.trailingTone = ExtNativeTone.neutral,
    this.highlighted = false,
    this.actionId,
    this.payload,
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? badge;
  final ExtNativeTone badgeTone;
  final List<String> tags;
  final String? meta;
  final String? footnote;
  final String? trailingIcon;
  final ExtNativeTone trailingTone;
  final bool highlighted;
  final String? actionId;
  final Object? payload;
}

final class ExtNativeArticleCardBlock extends ExtNativeBlock {
  const ExtNativeArticleCardBlock({
    this.title,
    this.badge,
    this.badgeTone = ExtNativeTone.accent,
    this.meta,
    this.tags = const <String>[],
    required this.body,
  });

  final String? title;
  final String? badge;
  final ExtNativeTone badgeTone;
  final String? meta;
  final List<String> tags;
  final String body;
}

final class ExtNativeBannerBlock extends ExtNativeBlock {
  const ExtNativeBannerBlock({
    this.title,
    required this.message,
    this.tone = ExtNativeTone.info,
    this.action,
  });

  final String? title;
  final String message;
  final ExtNativeTone tone;
  final ExtNativeAction? action;
}

final class ExtNativeMonoBoxBlock extends ExtNativeBlock {
  const ExtNativeMonoBoxBlock({
    this.title,
    this.subtitle,
    this.lines = const <String>[],
    this.emptyText = '暂无内容',
    this.actions = const <ExtNativeAction>[],
  });

  final String? title;
  final String? subtitle;
  final List<String> lines;
  final String emptyText;
  final List<ExtNativeAction> actions;
}

final class ExtNativeMetricGridBlock extends ExtNativeBlock {
  const ExtNativeMetricGridBlock({
    this.title,
    this.columns = 2,
    required this.items,
  });

  final String? title;
  final int columns;
  final List<ExtNativeMetric> items;
}

final class ExtNativeProgressCardBlock extends ExtNativeBlock {
  const ExtNativeProgressCardBlock({
    required this.title,
    this.subtitle,
    required this.value,
    this.valueLabel,
    this.tone = ExtNativeTone.accent,
    this.footnote,
  });

  final String title;
  final String? subtitle;
  final double value;
  final String? valueLabel;
  final ExtNativeTone tone;
  final String? footnote;
}

final class ExtNativeButtonRowBlock extends ExtNativeBlock {
  const ExtNativeButtonRowBlock({required this.buttons});

  final List<ExtNativeAction> buttons;
}

final class ExtNativeEmptyStateBlock extends ExtNativeBlock {
  const ExtNativeEmptyStateBlock({
    required this.title,
    this.subtitle,
    this.icon,
    this.action,
  });

  final String title;
  final String? subtitle;
  final String? icon;
  final ExtNativeAction? action;
}

final class ExtNativeTextFieldBlock extends ExtNativeBlock {
  const ExtNativeTextFieldBlock({
    required this.id,
    this.label,
    this.placeholder = '',
    this.value = '',
    this.maxLines = 1,
    this.autofocus = false,
    this.searchStyle = false,
    this.trailingAction,
    this.trailingActive = false,
  });

  final String id;
  final String? label;
  final String placeholder;
  final String value;
  final int maxLines;
  final bool autofocus;
  final bool searchStyle;
  final ExtNativeAction? trailingAction;
  final bool trailingActive;
}

/// 原生图片积木填充模式。
enum ExtNativeImageFit {
  contain,
  cover;

  static ExtNativeImageFit parse(Object? raw) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    return value == 'cover'
        ? ExtNativeImageFit.cover
        : ExtNativeImageFit.contain;
  }
}

final class ExtNativeImageBlock extends ExtNativeBlock {
  const ExtNativeImageBlock({
    this.dataUri,
    this.asset,
    this.caption,
    this.size = 220.0,
    this.fullWidth = false,
    this.aspectRatio,
    this.fit = ExtNativeImageFit.contain,
    this.background = ExtNativeImageBackground.auto,
    this.actionId,
    this.tooltip,
    this.payload,
  }) : assert(dataUri != null || asset != null);

  final String? dataUri;
  final String? asset;
  final String? caption;
  final double size;
  final bool fullWidth;
  final double? aspectRatio;
  final ExtNativeImageFit fit;
  final ExtNativeImageBackground background;
  final String? actionId;
  final String? tooltip;
  final Object? payload;
}
