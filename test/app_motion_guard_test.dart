import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/app_motion.dart';
import 'package:project_usst/widgets/app_pressable.dart';
import 'package:project_usst/widgets/app_tile.dart';

/// 动效参数的唯一真值处，当然要写字面量。
bool _isMotionTokenFile(String path) =>
    path.endsWith('app_motion.dart') ||
    path.endsWith('app_tokens.dart') ||
    path.endsWith('app_theme.dart') ||
    // 16 套课程色是**数据**，不是主题
    path.endsWith('course_theme.dart');

List<File> _libDartFiles() {
  return Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !_isMotionTokenFile(f.path))
      .toList();
}

Widget _host(Widget child, {bool reduceMotion = false}) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

/// 取组件内部那层隐式动画的时长。
///
/// 按压反馈现在是「缩内容（AnimatedScale，110ms）+ 柔光（AnimationController，
/// 淡入 180ms）」两段，这里取缩放那层——它必须跟着 `AppMotion.press` 走，
/// 不能自己写时长。
Duration _animatedDuration(WidgetTester tester, Finder scope) {
  final finder = find.descendant(
    of: scope,
    matching: find.byType(AnimatedScale),
  );
  return tester.widget<AnimatedScale>(finder.first).duration;
}

/// 只读一次 `AppMotion.reduce` 的探针（const：同一实例，泵第二次不会因为
/// widget 换了而重建）。
int _reduceProbeBuilds = 0;

class _ReduceProbe extends StatelessWidget {
  const _ReduceProbe();

  @override
  Widget build(BuildContext context) {
    _reduceProbeBuilds++;
    AppMotion.reduce(context);
    return const SizedBox.shrink();
  }
}

void main() {
  // -------------------------------------------------------------------------
  // 源码守门
  //
  // 之前只有字号/圆角/色值有守门测试（app_tokens_test.dart），时长与曲线
  // 没人管，于是 15 处隐式动画里散着 110/120/150/160/180/220/420 七个值，
  // 同一 App 里「差不多同样快」的动画手感和曲线各不相同。
  // -------------------------------------------------------------------------
  group('守门：动效参数只从 AppMotion 取', () {
    test('没有裸 duration 字面量', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        for (final m in RegExp(
          r'(?:reverseDuration|animationDuration|(?<![A-Za-z])duration)\s*:\s*([^,\)]+)',
        ).allMatches(text)) {
          final value = m.group(1)!.trim();
          // 引用了阶梯就算合规（含 `AppMotion.of(context, AppMotion.press)`）
          if (value.contains('AppMotion.')) continue;
          // 0ms 是「移除动画」的落点，不是档位
          if (value == 'Duration.zero') continue;
          // `duration: _toastDuration` 这类间接引用由它自己的定义处负责；
          // 这里只抓写字面量的
          if (!value.contains('Duration(')) continue;
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '动画时长请用 AppMotion.xxx（并过 AppMotion.of 拿 reduce 门控）\n'
            '${offenders.join('\n')}',
      );
    });

    test('没有裸曲线', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        for (final m in RegExp(
          r'(?:switchInCurve|switchOutCurve|reverseCurve|curve):\s*([^,\n]+)',
        ).allMatches(text)) {
          final value = m.group(1)!.trim();
          if (value.contains('AppMotion.')) continue;
          // 传进来的 Curve 变量（如自定义 builder 的入参）不算硬编码
          if (!value.contains('Curves.')) continue;
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '动画曲线请用 AppMotion.standard / entrance / emphasized / exit\n'
            '${offenders.join('\n')}',
      );
    });

    test('转场时长同样不许裸写', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file
            .readAsLinesSync()
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');
        for (final m in RegExp(
          r'(?:reverseTransitionDuration|transitionDuration)\s*:\s*([^,\)]+)',
        ).allMatches(text)) {
          final value = m.group(1)!.trim();
          if (value.contains('AppMotion.')) continue;
          if (value.contains('Duration.zero')) continue;
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '转场时长请用 AppMotion.page / base\n${offenders.join('\n')}',
      );
    });

    test('禁止在 app_motion.dart 之外手写 AnimatedScale', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (lines[i].contains('AnimatedScale(')) {
            offenders.add('${file.path}:${i + 1}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '按压缩放请统一使用 PressScaleContent / PressableCard（app_motion.dart），'
            '禁止手写 AnimatedScale 整块缩放卡片\n${offenders.join('\n')}',
      );
    });
    test('展开箭头只用 AppChevronFlip', () {
      // 「展开/收起」这颗箭头曾经有三种写法：AnimatedRotation、直接换 icon
      // （没有过渡）、两种速度混用。收成 AppChevronFlip 之后，academic_page
      // 的学分卡片还是自己写了一份 AnimatedRotation（200ms + easeOut），
      // 比别处快一档、曲线也不同。这条守住它不再复活。
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        // 实现处自己要 AnimatedRotation
        if (file.path.endsWith('app_chevron.dart')) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (lines[i].contains('AnimatedRotation(')) {
            offenders.add('${file.path}:${i + 1}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '展开/收起箭头请用 AppChevronFlip（app_chevron.dart）：'
            '时长 arrowFlip、曲线 arrowFlipCurve\n${offenders.join('\n')}',
      );
    });

    test('别用 MediaQuery.of 读单个字段', () {
      // `MediaQuery.of(context)` 把**整份** MediaQueryData 变成依赖：键盘弹出、
      // 旋转、分屏都会重建。Flutter 有按字段的取法（`sizeOf` / `viewInsetsOf` /
      // `paddingOf` / `maybeDisableAnimationsOf`…），依赖范围只到那个字段。
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (RegExp(r'MediaQuery\.(of|maybeOf)\(').hasMatch(lines[i])) {
            offenders.add('${file.path}:${i + 1}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '请改用按字段的取法：MediaQuery.sizeOf / viewInsetsOf / '
            'paddingOf / textScalerOf / maybeDisableAnimationsOf\n'
            '${offenders.join('\n')}',
      );
    });
  });

  // -------------------------------------------------------------------------
  // reduce-motion 门控
  // -------------------------------------------------------------------------
  testWidgets('AppMotion.reduce 只依赖"动画开关"，键盘弹出不重建', (tester) async {
    // 之前是 `MediaQuery.maybeOf(context)?.disableAnimations`：整份
    // MediaQueryData 都成了依赖，键盘弹出（viewInsets 变化）、旋转、分屏都会
    // 把每个读过它的可点块/弹层/列表重建一遍。
    Widget host(MediaQueryData data) => MaterialApp(
      theme: AppTheme.light(),
      home: MediaQuery(data: data, child: const _ReduceProbe()),
    );

    const base = MediaQueryData(size: Size(390, 844));
    await tester.pumpWidget(host(base));
    _reduceProbeBuilds = 0;

    await tester.pumpWidget(
      host(base.copyWith(viewInsets: const EdgeInsets.only(bottom: 300))),
    );
    expect(_reduceProbeBuilds, 0, reason: '键盘弹出不该重建只读动画开关的组件');

    // 反过来：开关本身变了必须重建（否则真机打开"移除动画"不生效）
    await tester.pumpWidget(host(base.copyWith(disableAnimations: true)));
    expect(_reduceProbeBuilds, 1);
  });

  testWidgets('AppMotion.of 在系统移除动画时退化成 0ms', (tester) async {
    late Duration normal;
    late Duration reduced;
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            normal = AppMotion.of(context, AppMotion.base);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) {
            reduced = AppMotion.of(context, AppMotion.base);
            return const SizedBox();
          },
        ),
        reduceMotion: true,
      ),
    );
    expect(normal, AppMotion.base);
    expect(reduced, Duration.zero);
  });

  group('按压反馈组件读 AppMotion，不自己写时长', () {
    testWidgets('AppPressable 的缩放用 press 档，移除动画时归零', (tester) async {
      await tester.pumpWidget(
        _host(
          AppPressable(
            onTap: () {},
            child: PressScaleContent(
              pressed: true,
              child: const SizedBox(width: 100, height: 40),
            ),
          ),
        ),
      );
      expect(
        _animatedDuration(tester, find.byType(AppPressable)),
        AppMotion.press,
      );

      await tester.pumpWidget(
        _host(
          AppPressable(
            onTap: () {},
            child: PressScaleContent(
              pressed: true,
              child: const SizedBox(width: 100, height: 40),
            ),
          ),
          reduceMotion: true,
        ),
      );
      expect(
        _animatedDuration(tester, find.byType(AppPressable)),
        Duration.zero,
      );
    });

    testWidgets('AppPressable 只做高亮，不缩整块（缩放交给 PressScaleContent）', (
      tester,
    ) async {
      // 早先 AppPressable 有一个 `scale:` 参数（整块缩放），会把父级底色从
      // 两侧露出来；`PressableScale` 与那个参数都已删除，这里钉住"不再有
      // AnimatedScale 直接挂在 AppPressable 自己身上"。
      await tester.pumpWidget(
        _host(
          AppPressable(
            onTap: () {},
            child: const SizedBox(width: 100, height: 40),
          ),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AppPressable),
          matching: find.byType(AnimatedScale),
        ),
        findsNothing,
      );
    });

    testWidgets('AppTile 平时用 press 档，移除动画时归零', (tester) async {
      await tester.pumpWidget(
        _host(AppTile(title: '设置项', icon: Icons.settings, onTap: () {})),
      );
      expect(_animatedDuration(tester, find.byType(AppTile)), AppMotion.press);

      await tester.pumpWidget(
        _host(
          AppTile(title: '设置项', icon: Icons.settings, onTap: () {}),
          reduceMotion: true,
        ),
      );
      expect(_animatedDuration(tester, find.byType(AppTile)), Duration.zero);
    });
  });
}
