import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/app_tokens.dart';
import 'package:project_usst/widgets/app_detail_header.dart';
import 'package:project_usst/widgets/app_surfaces.dart';

Widget _host(
  Widget child, {
  double textScale = 1,
  ThemeData? theme,
  Size size = const Size(390, 844),
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('标题、副标题、补充段落、标签都在，且顺序是 标题 → 副标题 → 补充 → 标签', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppCard(
          child: AppDetailHeader(
            title: '第三次作业',
            subtitle: '高等数学 (下)',
            extra: '请在周五前提交 PDF',
            tags: <Widget>[AppTag('未提交')],
          ),
        ),
      ),
    );

    final title = tester.getTopLeft(find.text('第三次作业')).dy;
    final subtitle = tester.getTopLeft(find.text('高等数学 (下)')).dy;
    final extra = tester.getTopLeft(find.text('请在周五前提交 PDF')).dy;
    final tag = tester.getTopLeft(find.text('未提交')).dy;

    expect(title, lessThan(subtitle));
    expect(subtitle, lessThan(extra));
    expect(extra, lessThan(tag));
  });

  testWidgets('间距取 token：标题→副标题 tight，副标题→标签 snug', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppDetailHeader(
          title: '标题',
          subtitle: '副标题',
          tags: <Widget>[AppTag('标签')],
        ),
      ),
    );

    // 五处页面原来各写 4 / 6 / 8 / 10 / 12，这里钉住只剩两档
    final tight = find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == AppSpace.tight,
    );
    final snug = find.byWidgetPredicate(
      (w) => w is SizedBox && w.height == AppSpace.snug,
    );
    expect(tight, findsOneWidget);
    expect(snug, findsOneWidget);
  });

  testWidgets('没有副标题/标签时不画多余的间距与 Wrap', (tester) async {
    await tester.pumpWidget(_host(const AppDetailHeader(title: '只有标题')));

    expect(find.text('只有标题'), findsOneWidget);
    expect(find.byType(Wrap), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is SizedBox &&
            (w.height == AppSpace.tight || w.height == AppSpace.snug),
      ),
      findsNothing,
    );
  });

  testWidgets('trailing 与标题同一行、顶对齐，标题占剩余宽度', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppDetailHeader(
          title: '一门名字相当长的课程名称用来验证换行',
          subtitle: '张老师',
          trailing: AppTag('4.8'),
        ),
      ),
    );

    final titleRect = tester.getRect(find.text('一门名字相当长的课程名称用来验证换行'));
    final trailingRect = tester.getRect(find.text('4.8'));
    // 同一行：纵向有重叠
    expect(trailingRect.top, lessThan(titleRect.bottom));
    // 顶对齐而不是居中
    expect((trailingRect.top - titleRect.top).abs(), lessThan(4));
    // 标题拿走了剩余宽度，右侧没有被 trailing 顶出去
    expect(titleRect.right, lessThanOrEqualTo(trailingRect.left));
  });

  testWidgets('2x 字号 + 320 宽不溢出', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppCard(
          child: AppDetailHeader(
            title: '第三次作业（含附加题）',
            subtitle: '高等数学 (下) · 张老师',
            extra: '请在周五前把 PDF 交到学习通，逾期不再受理。',
            tags: <Widget>[AppTag('未提交'), AppTag('已截止'), AppTag('作业')],
          ),
        ),
        textScale: 2,
        size: const Size(320, 640),
      ),
    );

    expect(tester.takeException(), isNull);
  });

  testWidgets('深色主题下文字取深色 palette', (tester) async {
    await tester.pumpWidget(
      _host(
        const AppDetailHeader(title: '标题', subtitle: '副标题'),
        theme: AppTheme.dark(),
      ),
    );

    final title = tester.widget<Text>(find.text('标题'));
    final subtitle = tester.widget<Text>(find.text('副标题'));
    expect(title.style?.color, AppPalette.dark.textPrimary);
    expect(subtitle.style?.color, AppPalette.dark.textSecondary);
  });
}
