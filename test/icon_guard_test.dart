import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 图标守门：`lib/` 下统一使用 Phosphor Icons（`PhosphorIconsRegular` / `PhosphorIconsFill`），
/// 禁止回流裸 Material `Icons.*`（见 `DESIGN.md` §8.1）。
void main() {
  final materialIconRef = RegExp(r'\bIcons\.[a-zA-Z0-9_]+\b');

  test('lib/ 不再混用裸 Material Icons.*', () {
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final rel = entity.path.replaceAll(r'\', '/');
      final lines = entity.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (materialIconRef.hasMatch(line)) {
          offenders.add('$rel:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '客户端图标已统一至 Phosphor Icons（PhosphorIconsRegular / PhosphorIconsFill），'
          '请勿在 lib/ 中使用裸 Icons.*：\n${offenders.join('\n')}',
    );
  });
}
