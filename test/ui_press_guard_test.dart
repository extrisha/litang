import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 按压反馈守门：页面里不该再有裸 `InkWell` / `GestureDetector`。
///
/// 全站的点击反馈只有一套（`docs/project-standards.md` §11.1）：
///   * 有自己底色的卡片/行 → `PressableCard`
///   * 只是变色（chip、标签、tab）→ `AppPressable`
///   * `ListTile` 行 → `AppTile`
///
/// 迁移分批做，所以这里用**棘轮**：每个文件登记一个"还剩几处"的上限，
/// 改完一个文件就把数字调小；谁新增裸构造，数字涨上去就会失败。
/// 清零的文件从表里删掉，全部删完这条守门就变成"零容忍"。
const Map<String, int> _remaining = <String, int>{
  // 结构性豁免：它们不是"按钮"，用 AppPressable 包反而会出错。
  'app_alert.dart': 1, // 弹窗背后的关闭遮罩
  'app_scanner.dart': 2, // 扫码框点击对焦
  'filter_panel.dart': 2, // 面板关闭遮罩（overlay）+ 面板自身
  'app_pressable.dart': 1, // AppPressable 自身实现（Listener + GestureDetector）
  // 地图浮层：拖拽/缩放手势与点击共存。位置随组件拆分挪到了 widgets/，
  // 数量不变（长按定位键进诊断、路线「清除」），文件计数因此按文件算。
  'map_action_buttons.dart': 1, // 长按定位键 → 定位诊断页
  'map_detail_card.dart': 1, // 路线摘要右侧的「清除」
  'schedule_grid.dart': 1, // 课表格子：在 PageView 里，换壳会参与手势竞技场
};
void main() {
  test('页面里不再新增裸 InkWell / GestureDetector', () {
    final offenders = <String>[];
    for (final file
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart'))) {
      final name = file.uri.pathSegments.last;
      final text = file.readAsStringSync();
      final hits =
          RegExp(r'\bInkWell\(').allMatches(text).length +
          RegExp(r'\bGestureDetector\(').allMatches(text).length;
      if (hits == 0) continue;
      final allowed = _remaining[name] ?? 0;
      if (hits > allowed) offenders.add('$name: $hits 处（上限 $allowed）');
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '按压反馈请用 PressableCard / AppPressable / AppTile，'
          '不要自己拼 InkWell / GestureDetector。\n'
          '迁移完一个文件请把 `_remaining` 里的数字调小（只许减不许增）：\n'
          '${offenders.join('\n')}',
    );
  });

  test('棘轮只增不减：登记的数字不能大于实际（改小别忘了）', () {
    final stale = <String>[];
    for (final entry in _remaining.entries) {
      final file = Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.uri.pathSegments.last == entry.key)
          .firstOrNull;
      if (file == null) {
        stale.add('${entry.key}：文件已经不在了');
        continue;
      }
      final text = file.readAsStringSync();
      final hits =
          RegExp(r'\bInkWell\(').allMatches(text).length +
          RegExp(r'\bGestureDetector\(').allMatches(text).length;
      if (hits < entry.value) {
        stale.add('${entry.key}：登记 ${entry.value}，实际 $hits，请调小');
      }
    }
    expect(stale, isEmpty, reason: '棘轮该往后收一格了：\n${stale.join('\n')}');
  });
}
