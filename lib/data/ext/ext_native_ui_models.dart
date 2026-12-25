import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'ext_models.dart';

part 'native_ui/ext_native_block_models.dart';
part 'native_ui/ext_native_page_models.dart';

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
