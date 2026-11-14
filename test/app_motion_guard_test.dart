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
Duration _animatedDuration(WidgetTester tester, Finder scope) {
  final finder = find.descendant(
    of: scope,
    matching: find.byType(AnimatedContainer),
  );
  return tester.widget<AnimatedContainer>(finder.first).duration;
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
        final text = file.readAsStringSync();
        for (final m in RegExp(
          r'(?<![A-Za-z])duration:\s*([^,\n]+)',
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
        final text = file.readAsStringSync();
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
        final text = file.readAsStringSync();
        for (final m in RegExp(
          r'transitionDuration:\s*([^,\n]+)',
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
  });

  // -------------------------------------------------------------------------
  // reduce-motion 门控
  // -------------------------------------------------------------------------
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
    testWidgets('AppPressable 平时用 press 档，移除动画时归零', (tester) async {
      await tester.pumpWidget(
        _host(
          AppPressable(
            onTap: () {},
            child: const SizedBox(width: 100, height: 40),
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
            child: const SizedBox(width: 100, height: 40),
          ),
          reduceMotion: true,
        ),
      );
      expect(
        _animatedDuration(tester, find.byType(AppPressable)),
        Duration.zero,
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
