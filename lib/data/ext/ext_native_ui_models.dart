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

/// 等宽文本块最大行数。
const int kExtNativeMaxMonoLines = 200;

/// 复合容器积木最多子积木数量。
const int kExtNativeMaxPanelChildren = 16;

/// 默认主视图槽位名称。
const String kExtNativeMainSlot = 'main';

/// 图片背景模式。
enum ExtNativeImageBackground {
  auto,
  light,
  dark;

  static ExtNativeImageBackground parse(Object? raw) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    return switch (value) {
      'light' => ExtNativeImageBackground.light,
      'dark' => ExtNativeImageBackground.dark,
      _ => ExtNativeImageBackground.auto,
    };
  }
}

/// 界面屏幕亮度策略。
enum ExtNativeBrightness {
  auto,
  high;

  static ExtNativeBrightness parse(Object? raw) {
    final value = (raw ?? '').toString().trim().toLowerCase();
    return value == 'high'
        ? ExtNativeBrightness.high
        : ExtNativeBrightness.auto;
  }
}

/// 页面/详情/浮层的通用显示配置。
@immutable
class ExtNativeDisplaySpec {
  const ExtNativeDisplaySpec({this.brightness = ExtNativeBrightness.auto});

  final ExtNativeBrightness brightness;

  bool get highBrightness => brightness == ExtNativeBrightness.high;

  static ExtNativeDisplaySpec fromJson(Object? raw) {
    if (raw is! Map) return const ExtNativeDisplaySpec();
    final m = _asStringMap(raw);
    return ExtNativeDisplaySpec(
      brightness: ExtNativeBrightness.parse(m['brightness']),
    );
  }
}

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

final class ExtNativeImageBlock extends ExtNativeBlock {
  const ExtNativeImageBlock({
    required this.dataUri,
    this.caption,
    this.size = 220.0,
    this.background = ExtNativeImageBackground.auto,
    this.actionId,
    this.tooltip,
    this.payload,
  });

  final String dataUri;
  final String? caption;
  final double size;
  final ExtNativeImageBackground background;
  final String? actionId;
  final String? tooltip;
  final Object? payload;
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
    this.display = const ExtNativeDisplaySpec(),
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
  final ExtNativeDisplaySpec display;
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
      display: ExtNativeDisplaySpec.fromJson(m['display']),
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
    this.display = const ExtNativeDisplaySpec(),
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
  final ExtNativeDisplaySpec display;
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
      display: ExtNativeDisplaySpec.fromJson(m['display']),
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
    this.display = const ExtNativeDisplaySpec(),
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
  final ExtNativeDisplaySpec display;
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
      display: ExtNativeDisplaySpec.fromJson(m['display']),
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
