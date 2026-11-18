import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 间距棘轮：落在 [AppSpace] 档位上的留白必须写 token，不能再写字面量。
///
/// 只拦"能一一对应"的写法（2/4/6/8/10/12/16/20/24/32）：
///   * `SizedBox(height: 8)` / `SizedBox(width: 8)`（只有这一个参数的占位）
///   * `EdgeInsets.all(8)`、`EdgeInsets.symmetric/only(horizontal: 8, …)`
/// 对不上档位的值（5、7、14、18…）和 `fromLTRB` 不拦，等逐个确认后再收。
void main() {
  const tokens = '2|4|6|8|10|12|16|20|24|32';
  final sizedBox = RegExp('SizedBox\\((height|width): ($tokens)\\)');
  final all = RegExp('EdgeInsets\\.all\\(($tokens)\\)');
  final named = RegExp(
    'EdgeInsets\\.(?:symmetric|only)\\([^()]*?'
    '\\b(?:horizontal|vertical|left|right|top|bottom): ($tokens)(?=[,\\s)])',
  );

  test('留白用 AppSpace token，不写数字字面量', () {
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final rel = file.path.replaceAll(r'\', '/');
      if (rel.endsWith('app_tokens.dart') ||
          rel.endsWith('campus_shapes.dart')) {
        continue;
      }
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (sizedBox.hasMatch(line) ||
            all.hasMatch(line) ||
            named.hasMatch(line)) {
          offenders.add('$rel:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason: '请改用 AppSpace.xs/sm/md/lg…：\n${offenders.join('\n')}',
    );
  });
}
