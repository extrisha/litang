import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 样式守门：`lib/pages` 下不再新增裸色值与裸留白。
///
/// 全站的颜色真值是 `AppColors` / `context.palette`，字号只有 `AppType` 一档，
/// 圆角只有 `AppRadius` 一档，留白走 `AppSpace`。`app_theme.dart` 那一轮把这些
/// token 建好了，但页面里还散着 `Color(0x…)` 和 `EdgeInsets.fromLTRB(…)`——
/// 这一条守门不逼着一次迁完，只保证**不再增长**：
///
///   * 字号、圆角已经是 0 处，按硬约束钉死；
///   * 色值 / 留白按当前基线做棘轮，迁掉一批就把数字调低。
///
/// 新增样式请改用 token。确实需要特例（图片遮罩的 `Colors.black54` 之类）时，
/// 用 `Colors.` 那类语义色，不要新写 `Color(0x…)` 字面量。
const int _colorBaseline = 86;
const int _insetBaseline = 42;
const int _colorsBaseline = 34;

void main() {
  final counts = _scanPages();

  test('字号 / 圆角不再出现字面量（硬约束）', () {
    expect(
      counts['fontSize'],
      0,
      reason:
          'pages 下不能出现 `TextStyle(fontSize: 12)` 这种字面量：'
          '字号只有 AppType 一档（见 app_tokens.dart）',
    );
    expect(
      counts['radius'],
      0,
      reason:
          'pages 下不能出现 `BorderRadius.circular(13)`：'
          '圆角只有 AppRadius 一档（hairline/sm/md/lg/card/xl/pill）',
    );
  });

  test('裸色值 / 裸留白只许降不许涨', () {
    expect(
      counts['color'],
      lessThanOrEqualTo(_colorBaseline),
      reason:
          '`Color(0x…)` 从 $_colorBaseline 处涨上来了：颜色请走 '
          'AppColors / context.palette；遮罩这类语义色用 Colors.black54 一类。'
          '迁掉一批后把 _colorBaseline 调低。',
    );
    expect(
      counts['inset'],
      lessThanOrEqualTo(_insetBaseline),
      reason:
          '`EdgeInsets.fromLTRB(…)` 从 $_insetBaseline 处涨上来了：'
          '留白请走 AppSpace（xs/sm/md/lg/xl/xxl）或页面级常量。',
    );
    expect(
      counts['colors'],
      lessThanOrEqualTo(_colorsBaseline),
      reason:
          '`Colors.` 从 $_colorsBaseline 处涨上来了：'
          '语义色（成功/警告/危险/主色）走 palette，别用 Material 常量。',
    );
  });

  test('棘轮基线保持收紧：实际值低于基线时请同步调低', () {
    expect(
      counts['color'],
      _colorBaseline,
      reason: 'Color(0x…) 实际为 ${counts['color']}，请把 _colorBaseline 调低',
    );
    expect(
      counts['inset'],
      _insetBaseline,
      reason:
          'EdgeInsets.fromLTRB(…) 实际为 ${counts['inset']}，请把 _insetBaseline 调低',
    );
    expect(
      counts['colors'],
      _colorsBaseline,
      reason: 'Colors. 实际为 ${counts['colors']}，请把 _colorsBaseline 调低',
    );
  });
}

/// 统计 `lib/pages` 下各类字面量出现次数。
Map<String, int> _scanPages() {
  final counts = <String, int>{
    'fontSize': 0,
    'radius': 0,
    'color': 0,
    'inset': 0,
    'colors': 0,
  };
  final files = Directory('lib/pages')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    final source = file.readAsStringSync();
    counts['fontSize'] =
        counts['fontSize']! +
        RegExp(r'TextStyle\(\s*fontSize:\s*[0-9]').allMatches(source).length;
    counts['radius'] =
        counts['radius']! +
        RegExp(r'BorderRadius\.circular\(\s*[0-9]').allMatches(source).length;
    counts['color'] =
        counts['color']! + RegExp(r'Color\(0x').allMatches(source).length;
    counts['inset'] =
        counts['inset']! +
        RegExp(r'EdgeInsets\.fromLTRB\(').allMatches(source).length;
    counts['colors'] =
        counts['colors']! + RegExp(r'Colors\.').allMatches(source).length;
  }
  return counts;
}
