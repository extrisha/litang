import 'package:flutter/foundation.dart';

import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_palette.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_segmented_control.dart';

void main() {
  Widget host(
    Widget child, {
    ThemeData? theme,
    double textScale = 1,
    double? maxWidth,
  }) {
    return MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Center(
            child: maxWidth == null
                ? Padding(padding: const EdgeInsets.all(16), child: child)
                : SizedBox(width: maxWidth, child: child),
          ),
        ),
      ),
    );
  }

  testWidgets('选中滑块按索引平滑对齐，未选回调触发、已选不重复触发', (tester) async {
    final tapped = <String>[];
    var selected = 'b';

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => host(
          AppSegmentedControl<String>(
            segments: const <({String value, String label})>[
              (value: 'a', label: '课表'),
              (value: 'b', label: '待办'),
              (value: 'c', label: '日程'),
            ],
            selected: selected,
            onChanged: (value) {
              tapped.add(value);
              setState(() => selected = value);
            },
          ),
        ),
      ),
    );

    AnimatedAlign thumb() =>
        tester.widget<AnimatedAlign>(find.byType(AnimatedAlign));

    expect(thumb().alignment, const Alignment(0, 0));

    // 点击已选中项不触发 onChanged
    await tester.tap(find.text('待办'));
    await tester.pumpAndSettle();
    expect(tapped, isEmpty);

    // 切到第一项
    await tester.tap(find.text('课表'));
    await tester.pumpAndSettle();
    expect(tapped, <String>['a']);
    expect(thumb().alignment, const Alignment(-1, 0));

    // 切到最后一项
    await tester.tap(find.text('日程'));
    await tester.pumpAndSettle();
    expect(tapped, <String>['a', 'c']);
    expect(thumb().alignment, const Alignment(1, 0));
  });

  testWidgets('Semantics 标记当前选中态，深色主题使用 segmentSelected', (tester) async {
    await tester.pumpWidget(
      host(
        AppSegmentedControl<int>(
          segments: const <({int value, String label})>[
            (value: 0, label: '课程点评'),
            (value: 1, label: '找搭子'),
          ],
          selected: 1,
          onChanged: (_) {},
        ),
        theme: AppTheme.dark(),
      ),
    );

    final thumbBox = tester.widget<DecoratedBox>(
      find.descendant(
        of: find.byType(AnimatedAlign),
        matching: find.byType(DecoratedBox),
      ),
    );
    final deco = thumbBox.decoration as BoxDecoration;
    expect(deco.color, AppPalette.dark.segmentSelected);

    final reviewNode = tester.getSemantics(find.text('课程点评'));
    final partnerNode = tester.getSemantics(find.text('找搭子'));
    expect(reviewNode.flagsCollection.isSelected, Tristate.isFalse);
    expect(partnerNode.flagsCollection.isSelected, Tristate.isTrue);
  });

  testWidgets('窄宽度 + 2x 字号下不溢出且正常截断', (tester) async {
    await tester.pumpWidget(
      host(
        AppSegmentedControl<int>(
          segments: const <({int value, String label})>[
            (value: 0, label: '很长的课程点评标签'),
            (value: 1, label: '很长的找搭子标签'),
          ],
          selected: 0,
          onChanged: (_) {},
        ),
        textScale: 2,
        maxWidth: 160,
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final texts = tester.widgetList<Text>(find.byType(Text));
    for (final text in texts) {
      expect(text.overflow, TextOverflow.ellipsis);
    }
  });

  testWidgets('桌面端 Tab 聚焦分段项时仍绘制焦点边框', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await tester.pumpWidget(
        host(
          AppSegmentedControl<int>(
            segments: const <({int value, String label})>[
              (value: 0, label: '课程'),
              (value: 1, label: '食堂'),
            ],
            selected: 0,
            onChanged: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();

      final focusDecorated = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .where(
            (box) =>
                box.position == DecorationPosition.foreground &&
                box.decoration is BoxDecoration &&
                (box.decoration as BoxDecoration).border != null,
          );
      expect(focusDecorated, isNotEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('expanded: true 撑满父级宽度并等分各分段', (tester) async {
    await tester.pumpWidget(
      host(
        AppSegmentedControl<int>(
          segments: const <({int value, String label})>[
            (value: 0, label: '课程点评'),
            (value: 1, label: '食堂窗口'),
          ],
          selected: 0,
          expanded: true,
          onChanged: (_) {},
        ),
        maxWidth: 320,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getSize(find.byType(AppSegmentedControl<int>)).width,
      closeTo(320, 0.5),
    );
  });
}
