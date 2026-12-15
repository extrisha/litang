import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'ext_models.dart';

/// 单次原生 UI 载荷序列化字节上限（512 KB）。
const int kExtNativeMaxPayloadBytes = 512 * 1024;

/// 单页最大积木数量。
const int kExtNativeMaxBlocks = 200;

/// 单张卡片最大标签数量。
const int kExtNativeMaxTags = 12;

/// 单组控件最大选项数量。
const int kExtNativeMaxOptions = 200;

/// 日志积木最大行数。
const int kExtNativeMaxLogLines = 200;

/// 二维网格图积木最大格点数。
const int kExtNativeMaxGridCells = 2500;

/// 默认主视图槽位名称。
const String kExtNativeMainSlot = 'main';

/// 当 `ui.*` 载荷超出安全体积上限时抛出。
class ExtNativePayloadTooLargeException implements Exception {
  const ExtNativePayloadTooLargeException(this.bytes);

  final int bytes;

  @override
  String toString() => '原生界面载荷超出上限（$bytes / $kExtNativeMaxPayloadBytes 字节）';
}

/// 校验 `ui.*` 调用参数的 JSON 序列化大小是否不超过 [kExtNativeMaxPayloadBytes]。
void validateExtNativePayloadSize(Object? raw) {
  final encoded = utf8.encode(jsonEncode(raw));
  if (encoded.length > kExtNativeMaxPayloadBytes) {
    throw ExtNativePayloadTooLargeException(encoded.length);
  }
}

/// 语义色调（仅映射至宿主 `AppPalette`，禁止传递裸色值）。
enum ExtNativeTone {
  neutral,
  accent,
  success,
  warning,
  danger,
  info;

  static ExtNativeTone parse(Object? raw, {ExtNativeTone fallback = neutral}) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    for (final tone in values) {
      if (tone.name == value) return tone;
    }
    return fallback;
  }
}

Map<String, dynamic> _asStringMap(Object? raw) {
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  return const <String, dynamic>{};
}

String _str(Object? raw) => (raw ?? '').toString().trim();

String? _optStr(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

/// 动作按钮描述。
@immutable
class ExtNativeAction {
  const ExtNativeAction({
    required this.id,
    this.label = '',
    this.icon,
    this.tooltip,
    this.tone = ExtNativeTone.neutral,
    this.loading = false,
    this.disabled = false,
    this.payload,
  });

  final String id;
  final String label;
  final String? icon;
  final String? tooltip;
  final ExtNativeTone tone;
  final bool loading;
  final bool disabled;
  final Object? payload;

  static ExtNativeAction? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    if (id.isEmpty) return null;
    return ExtNativeAction(
      id: id,
      label: _str(m['label']),
      icon: _optStr(m['icon']),
      tooltip: _optStr(m['tooltip']),
      tone: ExtNativeTone.parse(m['tone']),
      loading: m['loading'] == true,
      disabled: m['disabled'] == true,
      payload: m['payload'],
    );
  }

  static List<ExtNativeAction> parseList(Object? raw, {int max = 12}) {
    if (raw is! List) return const <ExtNativeAction>[];
    final out = <ExtNativeAction>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= max) break;
      }
    }
    return List<ExtNativeAction>.unmodifiable(out);
  }
}

/// 选项模型（供分段控件、筛选下拉、Chips 卡片与列表项共用）。
@immutable
class ExtNativeOption {
  const ExtNativeOption({
    required this.value,
    required this.label,
    this.secondary,
  });

  final String value;
  final String label;
  final String? secondary;

  static ExtNativeOption? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final value = (m['value'] ?? '').toString();
    final label = _str(m['label']);
    if (label.isEmpty) return null;
    return ExtNativeOption(
      value: value,
      label: label,
      secondary: _optStr(m['secondary']),
    );
  }

  static List<ExtNativeOption> parseList(Object? raw) {
    if (raw is! List) return const <ExtNativeOption>[];
    final out = <ExtNativeOption>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= kExtNativeMaxOptions) break;
      }
    }
    return List<ExtNativeOption>.unmodifiable(out);
  }
}

/// 顶部分段切换控件配置。
@immutable
class ExtNativeSegmented {
  const ExtNativeSegmented({
    required this.id,
    required this.selected,
    required this.options,
    this.expanded = false,
  });

  final String id;
  final String selected;
  final List<ExtNativeOption> options;
  final bool expanded;

  static ExtNativeSegmented? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    final options = ExtNativeOption.parseList(m['options']);
    if (id.isEmpty || options.length < 2) return null;
    final selected = (m['selected'] ?? options.first.value).toString();
    return ExtNativeSegmented(
      id: id,
      selected: selected,
      options: options,
      expanded: m['expanded'] == true,
    );
  }
}

/// 搜索栏配置。
@immutable
class ExtNativeSearchBar {
  const ExtNativeSearchBar({
    required this.id,
    this.placeholder = '搜索',
    this.value = '',
    this.trailingAction,
  });

  final String id;
  final String placeholder;
  final String value;
  final ExtNativeAction? trailingAction;

  static ExtNativeSearchBar? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    if (id.isEmpty) return null;
    return ExtNativeSearchBar(
      id: id,
      placeholder: _optStr(m['placeholder']) ?? '搜索',
      value: (m['value'] ?? '').toString(),
      trailingAction: ExtNativeAction.tryFromJson(m['trailingAction']),
    );
  }
}

/// 筛选条控件类型。
enum ExtNativeFilterControlType { select, chip }

/// 筛选条中的单个控件。
@immutable
class ExtNativeFilterControl {
  const ExtNativeFilterControl({
    required this.type,
    required this.id,
    required this.label,
    this.icon,
    this.value = '',
    this.options = const <ExtNativeOption>[],
    this.selected = false,
    this.searchable = false,
    this.fullWidth = false,
  });

  final ExtNativeFilterControlType type;
  final String id;
  final String label;
  final String? icon;
  final String value;
  final List<ExtNativeOption> options;
  final bool selected;
  final bool searchable;
  final bool fullWidth;

  static ExtNativeFilterControl? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    final label = _str(m['label']);
    if (id.isEmpty) return null;
    final rawType = _str(m['type']).toLowerCase();
    final type = rawType == 'select'
        ? ExtNativeFilterControlType.select
        : ExtNativeFilterControlType.chip;
    final value = (m['value'] ?? '').toString();
    final selected = type == ExtNativeFilterControlType.select
        ? (m.containsKey('selected') ? m['selected'] == true : value.isNotEmpty)
        : m['selected'] == true;
    return ExtNativeFilterControl(
      type: type,
      id: id,
      label: label.isEmpty ? id : label,
      icon: _optStr(m['icon']),
      value: value,
      options: ExtNativeOption.parseList(m['options']),
      selected: selected,
      searchable: m['searchable'] == true,
      fullWidth: m['fullWidth'] == true,
    );
  }
}

/// 顶栏筛选条配置。
@immutable
class ExtNativeFilterBar {
  const ExtNativeFilterBar({
    required this.controls,
    this.equalWidth = false,
    this.resetActionId,
    this.resetLabel = '重置',
  });

  final List<ExtNativeFilterControl> controls;
  final bool equalWidth;
  final String? resetActionId;
  final String resetLabel;

  static ExtNativeFilterBar? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final rawControls = m['controls'];
    final controls = <ExtNativeFilterControl>[];
    if (rawControls is List) {
      for (final item in rawControls) {
        final parsed = ExtNativeFilterControl.tryFromJson(item);
        if (parsed != null) {
          controls.add(parsed);
          if (controls.length >= 16) break;
        }
      }
    }
    final resetActionId = _optStr(m['resetActionId']);
    if (controls.isEmpty && resetActionId == null) return null;
    return ExtNativeFilterBar(
      controls: List<ExtNativeFilterControl>.unmodifiable(controls),
      equalWidth: m['equalWidth'] == true,
      resetActionId: resetActionId,
      resetLabel: _optStr(m['resetLabel']) ?? '重置',
    );
  }
}

/// 列表底部加载更多配置。
@immutable
class ExtNativeFooter {
  const ExtNativeFooter({
    required this.label,
    required this.actionId,
    this.loading = false,
    this.disabled = false,
  });

  final String label;
  final String actionId;
  final bool loading;
  final bool disabled;

  static ExtNativeFooter? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final actionId = _str(m['actionId']);
    final label = _str(m['label']);
    if (actionId.isEmpty || label.isEmpty) return null;
    return ExtNativeFooter(
      label: label,
      actionId: actionId,
      loading: m['loading'] == true,
      disabled: m['disabled'] == true,
    );
  }
}

/// `section_group` 内单行的交互类型。
enum ExtNativeGroupItemKind { switchItem, select, action, kv, slider }

/// `section_group` 内的单个列表项。
@immutable
class ExtNativeGroupItem {
  const ExtNativeGroupItem({
    required this.kind,
    required this.id,
    required this.title,
    this.subtitle,
    this.icon,
    this.value,
    this.valueText,
    this.min,
    this.max,
    this.step,
    this.minLabel,
    this.maxLabel,
    this.unit,
    this.options = const <ExtNativeOption>[],
    this.disabled = false,
    this.destructive = false,
    this.busy = false,
    this.searchable = false,
    this.payload,
  });

  final ExtNativeGroupItemKind kind;
  final String id;
  final String title;
  final String? subtitle;
  final String? icon;
  final Object? value;
  final String? valueText;
  final double? min;
  final double? max;
  final double? step;
  final String? minLabel;
  final String? maxLabel;
  final String? unit;
  final List<ExtNativeOption> options;
  final bool disabled;
  final bool destructive;
  final bool busy;
  final bool searchable;
  final Object? payload;

  static ExtNativeGroupItem? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    final title = _str(m['title']);
    if (title.isEmpty) return null;
    final rawKind = _str(m['kind']).toLowerCase();
    double? finiteDouble(Object? raw) {
      final value = raw is num ? raw.toDouble() : null;
      return value != null && value.isFinite ? value : null;
    }

    final kind = switch (rawKind) {
      'switch' => ExtNativeGroupItemKind.switchItem,
      'select' => ExtNativeGroupItemKind.select,
      'kv' => ExtNativeGroupItemKind.kv,
      'slider' => ExtNativeGroupItemKind.slider,
      _ => ExtNativeGroupItemKind.action,
    };
    return ExtNativeGroupItem(
      kind: kind,
      id: id.isEmpty ? title : id,
      title: title,
      subtitle: _optStr(m['subtitle']),
      icon: _optStr(m['icon']),
      value: m['value'],
      valueText: _optStr(m['valueText']),
      min: finiteDouble(m['min']),
      max: finiteDouble(m['max']),
      step: finiteDouble(m['step']),
      minLabel: _optStr(m['minLabel']),
      maxLabel: _optStr(m['maxLabel']),
      unit: _optStr(m['unit']),
      options: ExtNativeOption.parseList(m['options']),
      disabled: m['disabled'] == true,
      destructive: m['destructive'] == true,
      busy: m['busy'] == true,
      searchable: m['searchable'] == true,
      payload: m['payload'],
    );
  }
}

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
          cardActionMode: _str(m['cardActionMode']).toLowerCase() == 'chevron'
              ? 'chevron'
              : 'card',
          cardActionTooltip: _optStr(m['cardActionTooltip']),
          highlight: ExtNativeCardHighlight.tryFromJson(m['highlight']),
          media: _parseStatusMedia(m['media']),
          actions: ExtNativeAction.parseList(m['actions'], max: 4),
          footerSearch: ExtNativeCardSearchBar.tryFromJson(m['footerSearch']),
          footerItems: ExtNativeCardListItem.parseList(
            m['footerItems'],
            max: 10,
          ),
          footerEmptyText: _optStr(m['footerEmptyText']),
          footerNote: _optStr(m['footerNote']),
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

      case 'feed_card':
        final id = _str(m['id']);
        final title = _str(m['title']);
        if (title.isEmpty) return null;
        return ExtNativeFeedCardBlock(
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
          favorited: m['favorited'] == true,
          actionId: _optStr(m['actionId']),
          payload: m['payload'],
        );

      case 'review_card':
        final body = (m['body'] ?? '').toString();
        return ExtNativeReviewCardBlock(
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

      case 'log_box':
        final title = _optStr(m['title']) ?? '运行日志';
        final rawLines = m['lines'];
        final lines = <String>[];
        if (rawLines is List) {
          for (final item in rawLines) {
            lines.add(item.toString());
            if (lines.length >= kExtNativeMaxLogLines) break;
          }
        }
        return ExtNativeLogBoxBlock(
          title: title,
          subtitle: _optStr(m['subtitle']),
          lines: List<String>.unmodifiable(lines),
          emptyText: _optStr(m['emptyText']) ?? '暂无日志',
          actions: ExtNativeAction.parseList(m['actions'], max: 4),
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
        return ExtNativeTextFieldBlock(
          id: id,
          label: _optStr(m['label']),
          placeholder: _optStr(m['placeholder']) ?? '',
          value: (m['value'] ?? '').toString(),
          maxLines: rawLines.clamp(1, 6),
          autofocus: m['autofocus'] == true,
        );

      case 'image':
        final dataUri = _str(m['dataUri']);
        if (!dataUri.startsWith('data:image/') ||
            !dataUri.contains(';base64,')) {
          return null;
        }
        final rawSize = (m['size'] as num?)?.toDouble() ?? 220.0;
        return ExtNativeImageBlock(
          dataUri: dataUri,
          caption: _optStr(m['caption']),
          size: rawSize.clamp(64.0, 320.0),
          lightCanvas: m['lightCanvas'] == true,
          actionId: _optStr(m['actionId']),
          tooltip: _optStr(m['tooltip']),
          payload: m['payload'],
        );

      case 'grid_map':
        return ExtNativeGridMapBlock(
          cells: ExtNativeGridMapCell.parseList(m['cells']),
          selectedKey: _optStr(m['selectedKey']),
          focusKey: _optStr(m['focusKey']),
          onlyAvailable: m['onlyAvailable'] == true,
          statsText: _optStr(m['statsText']),
          selectActionId: _optStr(m['selectActionId']),
          emptyText: _optStr(m['emptyText']),
          loading: m['loading'] == true,
        );

      default:
        return null;
    }
  }

  static ExtNativeImageBlock? _parseStatusMedia(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final dataUri = _str(m['dataUri']);
    if (!dataUri.startsWith('data:image/') || !dataUri.contains(';base64,')) {
      return null;
    }
    final rawSize = (m['size'] as num?)?.toDouble() ?? 164.0;
    return ExtNativeImageBlock(
      dataUri: dataUri,
      caption: _optStr(m['caption']),
      size: rawSize.clamp(64.0, 260.0),
      lightCanvas: m['lightCanvas'] == true,
      actionId: _optStr(m['actionId']),
      tooltip: _optStr(m['tooltip']),
      payload: m['payload'],
    );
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

/// `status_card` 底部的搜索入口栏与右侧快捷图标动作。
@immutable
class ExtNativeCardSearchBar {
  const ExtNativeCardSearchBar({
    this.actionId,
    this.fieldId,
    this.value = '',
    this.placeholder = '搜索',
    this.trailingAction,
    this.trailingActive = false,
  }) : assert(actionId != null || fieldId != null);

  final String? actionId;
  final String? fieldId;
  final String value;
  final String placeholder;
  final ExtNativeAction? trailingAction;
  final bool trailingActive;

  static ExtNativeCardSearchBar? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final actionId = _optStr(m['actionId']);
    final fieldId = _optStr(m['fieldId']);
    if (actionId == null && fieldId == null) return null;
    return ExtNativeCardSearchBar(
      actionId: actionId,
      fieldId: fieldId,
      value: (m['value'] ?? '').toString(),
      placeholder: _optStr(m['placeholder']) ?? '搜索',
      trailingAction: ExtNativeAction.tryFromJson(m['trailingAction']),
      trailingActive: m['trailingActive'] == true,
    );
  }
}

/// `status_card` 底部内联列表项。
@immutable
class ExtNativeCardListItem {
  const ExtNativeCardListItem({
    required this.id,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeTone = ExtNativeTone.neutral,
    this.actionId,
    this.payload,
  });

  final String id;
  final String title;
  final String? subtitle;
  final String? badge;
  final ExtNativeTone badgeTone;
  final String? actionId;
  final Object? payload;

  static ExtNativeCardListItem? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final m = _asStringMap(raw);
    final id = _str(m['id']);
    final title = _str(m['title']);
    if (id.isEmpty || title.isEmpty) return null;
    return ExtNativeCardListItem(
      id: id,
      title: title,
      subtitle: _optStr(m['subtitle']),
      badge: _optStr(m['badge']),
      badgeTone: ExtNativeTone.parse(m['badgeTone']),
      actionId: _optStr(m['actionId']),
      payload: m['payload'],
    );
  }

  static List<ExtNativeCardListItem> parseList(Object? raw, {int max = 10}) {
    if (raw is! List) return const <ExtNativeCardListItem>[];
    final out = <ExtNativeCardListItem>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= max) break;
      }
    }
    return List<ExtNativeCardListItem>.unmodifiable(out);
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
    this.cardActionMode = 'card',
    this.cardActionTooltip,
    this.highlight,
    this.media,
    this.actions = const <ExtNativeAction>[],
    this.footerSearch,
    this.footerItems = const <ExtNativeCardListItem>[],
    this.footerEmptyText,
    this.footerNote,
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
  final String cardActionMode;
  final String? cardActionTooltip;
  final ExtNativeCardHighlight? highlight;
  final ExtNativeImageBlock? media;
  final List<ExtNativeAction> actions;
  final ExtNativeCardSearchBar? footerSearch;
  final List<ExtNativeCardListItem> footerItems;
  final String? footerEmptyText;
  final String? footerNote;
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

final class ExtNativeFeedCardBlock extends ExtNativeBlock {
  const ExtNativeFeedCardBlock({
    required this.id,
    required this.title,
    this.subtitle,
    this.badge,
    this.badgeTone = ExtNativeTone.accent,
    this.tags = const <String>[],
    this.meta,
    this.footnote,
    this.favorited = false,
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
  final bool favorited;
  final String? actionId;
  final Object? payload;
}

final class ExtNativeReviewCardBlock extends ExtNativeBlock {
  const ExtNativeReviewCardBlock({
    this.badge,
    this.badgeTone = ExtNativeTone.accent,
    this.meta,
    this.tags = const <String>[],
    required this.body,
  });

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

final class ExtNativeLogBoxBlock extends ExtNativeBlock {
  const ExtNativeLogBoxBlock({
    required this.title,
    this.subtitle,
    this.lines = const <String>[],
    this.emptyText = '暂无日志',
    this.actions = const <ExtNativeAction>[],
  });

  final String title;
  final String? subtitle;
  final List<String> lines;
  final String emptyText;
  final List<ExtNativeAction> actions;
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
  });

  final String id;
  final String? label;
  final String placeholder;
  final String value;
  final int maxLines;
  final bool autofocus;
}

final class ExtNativeImageBlock extends ExtNativeBlock {
  const ExtNativeImageBlock({
    required this.dataUri,
    this.caption,
    this.size = 220.0,
    this.lightCanvas = false,
    this.actionId,
    this.tooltip,
    this.payload,
  });

  final String dataUri;
  final String? caption;
  final double size;
  final bool lightCanvas;
  final String? actionId;
  final String? tooltip;
  final Object? payload;
}

/// 二维网格图中的单个格点。
@immutable
class ExtNativeGridMapCell {
  const ExtNativeGridMapCell({
    required this.x,
    required this.y,
    required this.kind,
    this.status = 'available',
    this.key = '',
    this.label = '',
  });

  final int x;
  final int y;

  /// `1` 为可点选格位，`2` 为桌面/区域底块。
  final int kind;

  /// `'available'` | `'occupied'` | `'mine'` | `'disabled'`
  final String status;
  final String key;
  final String label;

  static String _statusFromCode(int code) {
    return switch (code) {
      0 => 'available',
      2 => 'mine',
      3 => 'disabled',
      _ => 'occupied',
    };
  }

  static ExtNativeGridMapCell? tryFromJson(Object? raw) {
    if (raw is List && raw.length >= 3) {
      final x = (raw[0] as num?)?.toInt();
      final y = (raw[1] as num?)?.toInt();
      final kind = (raw[2] as num?)?.toInt();
      if (x == null || y == null || kind == null) return null;
      final statusRaw = raw.length > 3 ? raw[3] : 0;
      final status = statusRaw is num
          ? _statusFromCode(statusRaw.toInt())
          : _str(statusRaw).toLowerCase();
      final key = raw.length > 4 ? _str(raw[4]) : '';
      final label = raw.length > 5 ? _str(raw[5]) : '';
      return ExtNativeGridMapCell(
        x: x,
        y: y,
        kind: kind,
        status: status.isEmpty ? 'available' : status,
        key: key,
        label: label,
      );
    }
    if (raw is Map) {
      final m = _asStringMap(raw);
      final x = (m['x'] as num?)?.toInt();
      final y = (m['y'] as num?)?.toInt();
      final kind = (m['kind'] as num?)?.toInt();
      if (x == null || y == null || kind == null) return null;
      final statusRaw = m['status'];
      final status = statusRaw is num
          ? _statusFromCode(statusRaw.toInt())
          : _str(statusRaw).toLowerCase();
      return ExtNativeGridMapCell(
        x: x,
        y: y,
        kind: kind,
        status: status.isEmpty ? 'available' : status,
        key: _str(m['key']),
        label: _str(m['label']),
      );
    }
    return null;
  }

  static List<ExtNativeGridMapCell> parseList(Object? raw) {
    if (raw is! List) return const <ExtNativeGridMapCell>[];
    final out = <ExtNativeGridMapCell>[];
    for (final item in raw) {
      final parsed = tryFromJson(item);
      if (parsed != null) {
        out.add(parsed);
        if (out.length >= kExtNativeMaxGridCells) break;
      }
    }
    return List<ExtNativeGridMapCell>.unmodifiable(out);
  }
}

final class ExtNativeGridMapBlock extends ExtNativeBlock {
  const ExtNativeGridMapBlock({
    this.cells = const <ExtNativeGridMapCell>[],
    this.selectedKey,
    this.focusKey,
    this.onlyAvailable = false,
    this.statsText,
    this.selectActionId,
    this.emptyText,
    this.loading = false,
  });

  final List<ExtNativeGridMapCell> cells;
  final String? selectedKey;
  final String? focusKey;
  final bool onlyAvailable;
  final String? statsText;
  final String? selectActionId;
  final String? emptyText;
  final bool loading;
}

/// 顶层原生页面描述。
@immutable
class ExtNativePageSpec {
  const ExtNativePageSpec({
    this.title = '',
    this.headerActions = const <ExtNativeAction>[],
    this.segmented,
    this.searchBar,
    this.filterBar,
    this.refreshable = false,
    this.refreshActionId,
    this.loading = false,
    this.loadingText,
    this.error,
    this.retryActionId,
    this.keepBright = false,
    this.blocks = const <ExtNativeBlock>[],
    this.footer,
  });

  final String title;
  final List<ExtNativeAction> headerActions;
  final ExtNativeSegmented? segmented;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeFilterBar? filterBar;
  final bool refreshable;
  final String? refreshActionId;
  final bool loading;
  final String? loadingText;
  final String? error;
  final String? retryActionId;
  final bool keepBright;
  final List<ExtNativeBlock> blocks;
  final ExtNativeFooter? footer;

  static ExtNativePageSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生页面描述格式错误');
    }
    final m = _asStringMap(raw);
    return ExtNativePageSpec(
      title: _str(m['title']),
      headerActions: ExtNativeAction.parseList(m['headerActions'], max: 4),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      filterBar: ExtNativeFilterBar.tryFromJson(m['filterBar']),
      refreshable: m['refreshable'] == true,
      refreshActionId: _optStr(m['refreshActionId']),
      loading: m['loading'] == true,
      loadingText: _optStr(m['loadingText']),
      error: _optStr(m['error']),
      retryActionId: _optStr(m['retryActionId']),
      keepBright: m['keepBright'] == true,
      blocks: ExtNativeBlock.parseList(m['blocks']),
      footer: ExtNativeFooter.tryFromJson(m['footer']),
    );
  }
}

/// 原生二级详情页描述（`ui.openDetail`）。
@immutable
class ExtNativeDetailSpec {
  const ExtNativeDetailSpec({
    this.id = '',
    required this.title,
    this.headerActions = const <ExtNativeAction>[],
    this.segmented,
    this.searchBar,
    this.filterBar,
    this.loading = false,
    this.error,
    this.retryActionId,
    this.keepBright = false,
    this.blocks = const <ExtNativeBlock>[],
    this.bottomActions = const <ExtNativeAction>[],
  });

  final String id;
  final String title;
  final List<ExtNativeAction> headerActions;
  final ExtNativeSegmented? segmented;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeFilterBar? filterBar;
  final bool loading;
  final String? error;
  final String? retryActionId;
  final bool keepBright;
  final List<ExtNativeBlock> blocks;
  final List<ExtNativeAction> bottomActions;

  static ExtNativeDetailSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生详情页描述格式错误');
    }
    final m = _asStringMap(raw);
    final title = _str(m['title']);
    return ExtNativeDetailSpec(
      id: _str(m['id']),
      title: title.isEmpty ? '详情' : title,
      headerActions: ExtNativeAction.parseList(m['headerActions'], max: 4),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      filterBar: ExtNativeFilterBar.tryFromJson(m['filterBar']),
      loading: m['loading'] == true,
      error: _optStr(m['error']),
      retryActionId: _optStr(m['retryActionId']),
      keepBright: m['keepBright'] == true,
      blocks: ExtNativeBlock.parseList(m['blocks']),
      bottomActions: ExtNativeAction.parseList(m['bottomActions'], max: 4),
    );
  }
}

/// 原生半屏浮层描述（`ui.openSheet`）。
@immutable
class ExtNativeSheetSpec {
  const ExtNativeSheetSpec({
    this.id = '',
    required this.title,
    this.searchBar,
    this.segmented,
    this.notice,
    this.loading = false,
    this.loadingText,
    this.keepBright = false,
    this.blocks = const <ExtNativeBlock>[],
    this.footerActions = const <ExtNativeAction>[],
  });

  final String id;
  final String title;
  final ExtNativeSearchBar? searchBar;
  final ExtNativeSegmented? segmented;
  final ExtNativeBannerBlock? notice;
  final bool loading;
  final String? loadingText;
  final bool keepBright;
  final List<ExtNativeBlock> blocks;
  final List<ExtNativeAction> footerActions;

  static ExtNativeSheetSpec fromJson(Object? raw) {
    if (raw is! Map) {
      throw const ExtException.parse('原生浮层描述格式错误');
    }
    final m = _asStringMap(raw);
    final title = _str(m['title']);
    ExtNativeBannerBlock? notice;
    final rawNotice = m['notice'];
    if (rawNotice is Map) {
      final noticeMap = _asStringMap(rawNotice);
      final msg = _str(noticeMap['message']);
      if (msg.isNotEmpty) {
        notice = ExtNativeBannerBlock(
          title: _optStr(noticeMap['title']),
          message: msg,
          tone: ExtNativeTone.parse(
            noticeMap['tone'],
            fallback: ExtNativeTone.info,
          ),
          action: ExtNativeAction.tryFromJson(noticeMap['action']),
        );
      }
    }
    return ExtNativeSheetSpec(
      id: _str(m['id']),
      title: title.isEmpty ? '操作' : title,
      searchBar: ExtNativeSearchBar.tryFromJson(m['searchBar']),
      segmented: ExtNativeSegmented.tryFromJson(m['segmented']),
      notice: notice,
      loading: m['loading'] == true,
      loadingText: _optStr(m['loadingText']),
      keepBright: m['keepBright'] == true,
      blocks: ExtNativeBlock.parseList(m['blocks']),
      footerActions: ExtNativeAction.parseList(m['footerActions'], max: 4),
    );
  }
}

/// 单个扩展的原生声明式界面运行时状态。
@immutable
class ExtNativeUiState {
  const ExtNativeUiState({
    this.slots = const <String, ExtNativePageSpec>{},
    this.detail,
    this.detailEpoch = 0,
    this.sheet,
    this.sheetEpoch = 0,
    this.openMainEpoch = 0,
    this.webPageTitle,
    this.webPageEpoch = 0,
  });

  final Map<String, ExtNativePageSpec> slots;
  final ExtNativeDetailSpec? detail;
  final int detailEpoch;
  final ExtNativeSheetSpec? sheet;
  final int sheetEpoch;
  final int openMainEpoch;
  final String? webPageTitle;
  final int webPageEpoch;

  ExtNativePageSpec? pageForSlot(String slot) => slots[slot];

  static const Object _sentinel = Object();

  ExtNativeUiState copyWith({
    Map<String, ExtNativePageSpec>? slots,
    Object? detail = _sentinel,
    int? detailEpoch,
    Object? sheet = _sentinel,
    int? sheetEpoch,
    int? openMainEpoch,
    Object? webPageTitle = _sentinel,
    int? webPageEpoch,
  }) {
    return ExtNativeUiState(
      slots: slots ?? this.slots,
      detail: identical(detail, _sentinel)
          ? this.detail
          : detail as ExtNativeDetailSpec?,
      detailEpoch: detailEpoch ?? this.detailEpoch,
      sheet: identical(sheet, _sentinel)
          ? this.sheet
          : sheet as ExtNativeSheetSpec?,
      sheetEpoch: sheetEpoch ?? this.sheetEpoch,
      openMainEpoch: openMainEpoch ?? this.openMainEpoch,
      webPageTitle: identical(webPageTitle, _sentinel)
          ? this.webPageTitle
          : webPageTitle as String?,
      webPageEpoch: webPageEpoch ?? this.webPageEpoch,
    );
  }
}
