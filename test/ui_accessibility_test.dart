import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 无障碍守门：图标按钮必须有可读文案。
///
/// 起因：全库 37 个 `IconButton` 里有 12 个没有 `tooltip`（包括学习通视频页的
/// 播放/暂停），读屏只念「按钮」。`tooltip` 是 Flutter 里给图标按钮补语义的
/// 最短路径：既进无障碍树，桌面端还有悬停提示。
///
/// 判定方式：`IconButton(` 之后 12 行内出现 `tooltip:`。这和 Flutter 常见的
/// 排版一致；写成 `icon: ..., tooltip: ...` 也在这个窗口里。
void main() {
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  test('每个 IconButton 都带 tooltip', () {
    final offenders = <String>[];
    for (final file in files) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (!lines[i].contains('IconButton(')) continue;
        final end = i + 13 < lines.length ? i + 13 : lines.length;
        final window = lines.sublist(i, end).join('\n');
        if (!window.contains('tooltip:')) {
          offenders.add('${file.path.replaceAll(r'\', '/')}:${i + 1}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '图标按钮请补 tooltip（读屏文案 + 桌面悬停提示）：\n'
          '${offenders.join('\n')}',
    );
  });

  test('纯图标按钮的热区不低于 44dp', () {
    // 只查最容易写错的一种：为了视觉缩小而显式写 `constraints: BoxConstraints()`。
    final emptyConstraints = RegExp(
      r'constraints:\s*(const\s+)?BoxConstraints\(\s*\)',
    );
    final offenders = <String>[];
    for (final file in files) {
      final text = file.readAsStringSync();
      if (emptyConstraints.hasMatch(text)) {
        offenders.add(file.path.replaceAll(r'\', '/'));
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '空的 BoxConstraints 会把热区压到图标本身（约 18dp）。'
          '要小图标大热区，请写 minWidth/minHeight: 44：\n'
          '${offenders.join('\n')}',
    );
  });

  // -------------------------------------------------------------------------
  // 上面两条只管 `IconButton`。页面里还有大量"纯图标"的可点块是
  // `AppPressable(child: Icon(...))`（搜索框的清除键、筛选标签的删除键、
  // 论坛打分的星星…）——它们同样没有可读文案，读屏只会念"按钮"。
  // 现在 `AppPressable` 有 `tooltip` 参数，这里按同样的口径拦住新增。
  // -------------------------------------------------------------------------
  test('纯图标的 AppPressable 必须带 tooltip', () {
    final offenders = <String>[];
    for (final file in files) {
      final rel = file.path.replaceAll(r'\', '/');
      if (rel.endsWith('app_pressable.dart')) continue; // 组件实现处
      final text = file.readAsStringSync();
      var cursor = 0;
      while (true) {
        final start = text.indexOf('AppPressable(', cursor);
        if (start < 0) break;
        final open = start + 'AppPressable'.length;
        final block = _balancedCall(text, open);
        cursor = open + 1;
        if (block == null) continue;
        final iconOnly =
            RegExp(r'child:\s*(const\s*)?Icon\(').hasMatch(block) &&
            !block.contains('Text(') &&
            !block.contains('Image.');
        if (!iconOnly) continue;
        if (block.contains('tooltip:')) continue;
        final line = '\n'.allMatches(text.substring(0, start)).length + 1;
        offenders.add('$rel:$line');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '纯图标按钮请传 tooltip（AppPressable(tooltip: ...)）：读屏文案 + '
          '桌面悬停提示。图标旁边有文字的不用传。\n'
          '${offenders.join('\n')}',
    );
  });

  test('纯图标 AppPressable 不可裸包 Icon（需补热区内边距或尺寸）', () {
    final offenders = <String>[];
    final bareIconChild = RegExp(r'child:\s*(const\s*)?Icon\(');
    for (final file in files) {
      final rel = file.path.replaceAll(r'\', '/');
      if (rel.endsWith('app_pressable.dart')) continue;
      final text = file.readAsStringSync();
      var cursor = 0;
      while (true) {
        final start = text.indexOf('AppPressable(', cursor);
        if (start < 0) break;
        final open = start + 'AppPressable'.length;
        final block = _balancedCall(text, open);
        cursor = open + 1;
        if (block == null) continue;
        if (!bareIconChild.hasMatch(block) || block.contains('Text(')) continue;
        final hasTargetSizing =
            block.contains('Padding(') ||
            block.contains('SizedBox(') ||
            block.contains('ConstrainedBox(') ||
            block.contains('Container(') ||
            block.contains('Center(');
        if (hasTargetSizing) continue;
        final line = '\n'.allMatches(text.substring(0, start)).length + 1;
        offenders.add('$rel:$line');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '不要把 Icon 直接作为 AppPressable.child（热区只有 12~18dp）；请包裹 Padding / SizedBox / ConstrainedBox：\n'
          '${offenders.join('\n')}',
    );
  });
}

/// 从 `(` 的位置开始，配平括号取出一整个调用表达式。
///
/// 只用来判定"这段里有没有 `child: Icon(`/`tooltip:`"，不解析语法。
String? _balancedCall(String text, int openParen) {
  if (text[openParen] != '(') return null;
  var depth = 0;
  for (var i = openParen; i < text.length; i++) {
    final ch = text[i];
    if (ch == '(') depth++;
    if (ch == ')') {
      depth--;
      if (depth == 0) return text.substring(openParen, i + 1);
    }
  }
  return null;
}
