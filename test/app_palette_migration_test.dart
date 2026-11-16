import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 主题化的"棘轮"：页面里再出现 `AppColors.` 就失败。
///
/// 深色模式靠 `context.palette` 生效，而 `AppColors` 是**浅色常量**——在页面里
/// 用它等于把颜色锁死成浅色一个值。迁移完成后这里会归零，只允许登记过的例外。
///
/// 迁移前全库 1066 处 / 68 个文件，现在是下面这 3 个文件里的 6 处，全部有理由。

/// token 文件自己当然用 AppColors（light 就是它）。
bool _isTokenFile(String path) =>
    path.endsWith('app_theme.dart') ||
    path.endsWith('app_palette.dart') ||
    path.endsWith('app_tokens.dart') ||
    path.endsWith('course_theme.dart');

/// 登记过的例外：文件 → 允许出现的那几个槽位。
const Map<String, Set<String>> _sanctioned = <String, Set<String>>{
  'lib/pages/home_page.dart': <String>{'AppColors.noticeKind'},
  // 通知行的类型色（教务处=橙、竞赛=红…）：这是"分类色"，一整套固定在
  // app_theme 里，浅色/深色用同一份——详情见 AppColors.noticeKind 的注释。
  // 通知行从 home_page 拆成独立组件后，这个槽位跟着挪到这里。
  'lib/pages/home/widgets/notice_row.dart': <String>{'AppColors.noticeKind'},
  'lib/pages/search_page.dart': <String>{'AppColors.noticeKind'},
  // 内部模式的二维码诊断页是纯黑底调试界面，不跟 App 主题走。
  'lib/pages/internal/qr_diagnostic_page.dart': <String>{
    'AppColors.successText',
    'AppColors.danger',
  },
};

List<File> _libDartFiles() {
  return Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !_isTokenFile(f.path.replaceAll(r'\', '/')))
      .toList();
}

void main() {
  test('页面里不再直接使用浅色常量 AppColors', () {
    final offenders = <String>[];
    for (final file in _libDartFiles()) {
      final rel = file.path.replaceAll(r'\', '/');
      final allowed = _sanctioned[rel] ?? const <String>{};
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        // 注释里的 `[AppColors.x]` 是文档引用，不算使用
        final trimmed = line.trimLeft();
        if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
        for (final m in RegExp(r'AppColors\.([A-Za-z]+)').allMatches(line)) {
          final symbol = 'AppColors.${m.group(1)}';
          if (allowed.contains(symbol)) continue;
          offenders.add('$rel:${i + 1}  $symbol');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '颜色请用 context.palette（深色模式靠它生效）。'
          '确实不该跟随主题的，登记到本文件的 _sanctioned 里并写清理由。\n'
          '${offenders.join('\n')}',
    );
  });

  test('登记表本身保持最小', () {
    // 迁移收尾后这张表应该只剩个位数：新加条目就是新的一处"不跟主题"。
    // 4 条 = 通知分类色（首页 / 通知行 / 搜索）+ 内部模式二维码诊断页。
    expect(_sanctioned.length, lessThanOrEqualTo(4));
  });
}
