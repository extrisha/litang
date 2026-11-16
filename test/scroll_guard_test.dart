import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 守门：页面里的**纵向滚动视图**一律走 `AppScrollList`（列表）或
/// `AppScrollView`（sliver）。
///
/// 起因：滑条在全站不统一——章节面板和待办卡调好了，其它页面还是裸 `ListView`
/// （手机端根本没滑条，桌面端是框架默认的 6px 灰条）；`CustomScrollView` 的四个
/// 页面更晚才收进来。迁移完之后用这条棘轮拦住"新代码又写一个裸的"。
///
/// 判定的三件事：
///   * 只看**构造参数块内部**（配对括号里），不看后 8 行——否则相邻的一个横向
///     列表会把上面那个纵向列表一起"豁免"掉（曾经就是这种假阴性）；
///   * `scrollDirection: Axis.horizontal`——横向列表不该有纵向滑条；
///   * `shrinkWrap: true`——嵌在弹层/卡片里的自适应列表，不占整屏。
///
/// 行注释里的同名文本按注释跳过（`// 原来是 ListView.builder` 不该算一处）。
const Map<String, String> _allowed = <String, String>{
  'app_scroll_list.dart': '组件实现处（列表壳 + sliver 壳）',
};

/// 要拦的构造：`ListView` 三种 + `CustomScrollView`。
///
/// 为什么没有 `SingleChildScrollView`：它剩下 8 处都是"临时面"（文档查看器、
/// 更新说明、调试浮层、表单弹层、课表网格、空态撑高），逐处加白名单的维护
/// 成本比收益高——真需要统一时再单开一轮。
const List<String> _ctorPatterns = <String>[
  'ListView(',
  'ListView.builder(',
  'ListView.separated(',
  'CustomScrollView(',
];

void main() {
  test('页面级纵向滚动用 AppScrollList / AppScrollView，不要裸滚动视图', () {
    final offenders = _scan('lib');
    expect(
      offenders,
      isEmpty,
      reason:
          '纵向滚动请用 AppScrollList（lib/widgets/app_scroll_list.dart，列表）或\n'
          'AppScrollView（同一个文件，CustomScrollView + SliverList 的页面）：\n'
          '它们挂的是全站那根细滑条，手机端才有滑条。\n'
          '确实不是页面级滚动（弹层内嵌、面板自绘）的，加到 _allowed 并写明原因：\n'
          '${offenders.join('\n')}',
    );
  });

  test('守门本身会红：裸的纵向滚动被抓到，横向 / shrinkWrap / 注释 / 相邻横向不误伤', () {
    final dir = Directory.systemTemp.createTempSync('scroll_guard_');
    addTearDown(() => dir.deleteSync(recursive: true));

    void put(String name, String body) =>
        File('${dir.path}${Platform.pathSeparator}$name')
            .writeAsStringSync(body);

    put(
      'bad_list.dart',
      'Widget a() => ListView(children: const <Widget>[]);\n',
    );
    put(
      'bad_sliver.dart',
      'Widget b() => CustomScrollView(slivers: const <Widget>[]);\n',
    );
    put(
      'bad_followed_by_horizontal.dart',
      'Widget c() => ListView(children: const <Widget>[]);\n'
          'Widget d() => ListView(scrollDirection: Axis.horizontal, children: const <Widget>[]);\n',
    );
    put(
      'ok_horizontal.dart',
      'Widget e() => ListView(scrollDirection: Axis.horizontal, children: const <Widget>[]);\n',
    );
    put(
      'ok_shrinkwrap.dart',
      'Widget f() => ListView.builder(shrinkWrap: true, itemCount: 1);\n',
    );
    put(
      'ok_comment.dart',
      '// 原来是 ListView.builder(padding: ...)，现在走 AppScrollList\n'
          'Widget g() => const SizedBox();\n',
    );

    final offenders = _scan(
      dir.path,
    ).map((line) => line.split('/').last).toList()..sort();
    expect(offenders, <String>[
      // 第三个文件里两处：第一处的参数块里没有水平方向，第二处才是横向
      'bad_followed_by_horizontal.dart:1',
      'bad_list.dart:1',
      'bad_sliver.dart:1',
    ], reason: '横向（第二行那个）不该被拦；第一行那个必须被拦');
  });
}

/// 扫一个目录下的 `.dart`，返回违规的 `路径:行号`。
List<String> _scan(String root) {
  final offenders = <String>[];
  for (final file
      in Directory(root)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))) {
    if (_allowed.containsKey(file.uri.pathSegments.last)) continue;
    final source = file.readAsStringSync();
    for (final pattern in _ctorPatterns) {
      var from = 0;
      while (true) {
        final at = source.indexOf(pattern, from);
        if (at < 0) break;
        from = at + pattern.length;
        // 行注释里的不算
        final lineStart = source.lastIndexOf('\n', at) + 1;
        if (source.substring(lineStart, at).contains('//')) continue;
        final args = _argumentBlock(source, at + pattern.length - 1);
        if (args.contains('Axis.horizontal')) continue;
        if (args.contains('shrinkWrap: true')) continue;
        final line = '\n'.allMatches(source.substring(0, at)).length + 1;
        offenders.add('${file.path.replaceAll(r'\', '/')}:$line');
      }
    }
  }
  return offenders;
}

/// 从 `(` 开始取到配对的 `)`（含括号），跳过字符串字面量里的括号。
String _argumentBlock(String source, int openParen) {
  var depth = 0;
  var quote = '';
  for (var i = openParen; i < source.length; i++) {
    final ch = source[i];
    if (quote.isNotEmpty) {
      if (ch == r'\') {
        i++;
      } else if (ch == quote) {
        quote = '';
      }
      continue;
    }
    if (ch == "'" || ch == '"') {
      quote = ch;
      continue;
    }
    if (ch == '(') {
      depth++;
    } else if (ch == ')') {
      depth--;
      if (depth == 0) return source.substring(openParen, i + 1);
    }
  }
  return source.substring(openParen);
}
