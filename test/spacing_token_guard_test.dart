import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 间距棘轮：落在 [AppSpace] 档位上的留白必须写 token，不能再写字面量。
///
/// 覆盖单行与多行写法（2/4/6/8/10/12/16/20/24/32）：
///   * `SizedBox(height: 8)` / `SizedBox(width: 8)`（只有这一个参数的占位）
///   * `EdgeInsets.all(8)`、`EdgeInsets.symmetric/only/fromLTRB(...)`
/// 对不上档位的值（5、7、14、18、22、40、48、96…）与 `0` 不拦，
/// 但禁止用 `AppSpace.sm + 2` 这类精确等于既有档位的算术表达式绕过。
void main() {
  const tokens = '2|4|6|8|10|12|16|20|24|32';
  final sizedBox = RegExp('SizedBox\\((height|width): ($tokens)\\)');
  final edgeInsetsCall = RegExp(
    r'EdgeInsets\.(all|symmetric|only|fromLTRB)\s*\(',
  );
  final tokenArg = RegExp('(?:^|[:,(?]\\s*)($tokens)(?=\\s*[,):])');
  final arithmeticBypass = RegExp(r'\bAppSpace\.(?:xxs|xs|sm)\s*\+\s*2\b');

  String stripComments(String source) => source
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');

  test('留白用 AppSpace token，不写数字字面量', () {
    final offenders = <String>[];
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      final rel = file.path.replaceAll(r'\', '/');
      if (rel.endsWith('app_tokens.dart') ||
          rel.endsWith('app_theme.dart') ||
          rel.endsWith('campus_shapes.dart')) {
        continue;
      }
      final raw = file.readAsStringSync();
      final lines = raw.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (sizedBox.hasMatch(line) || arithmeticBypass.hasMatch(line)) {
          offenders.add('$rel:${i + 1}: ${line.trim()}');
        }
      }

      // 跨行扫描 EdgeInsets.(all|symmetric|only|fromLTRB)(...) 参数体
      for (final m in edgeInsetsCall.allMatches(raw)) {
        var depth = 1;
        var pos = m.end;
        while (pos < raw.length && depth > 0) {
          final ch = raw.codeUnitAt(pos);
          if (ch == 40) {
            depth++;
          } else if (ch == 41) {
            depth--;
          }
          pos++;
        }
        final args = stripComments(raw.substring(m.end, pos - 1));
        if (tokenArg.hasMatch(args)) {
          final line = raw.substring(0, m.start).split('\n').length;
          final compact = raw
              .substring(m.start, pos)
              .replaceAll(RegExp(r'\s+'), ' ');
          offenders.add('$rel:$line: $compact');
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
