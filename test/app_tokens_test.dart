import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_tokens.dart';

/// token 文件自身当然要写字面量。
bool _isTokenFile(String path) =>
    path.endsWith('app_tokens.dart') ||
    path.endsWith('app_theme.dart') ||
    // 深色/浅色两套色值的定义处
    path.endsWith('app_palette.dart') ||
    // 16 套课程色 + 绩点色是**数据**，不是主题
    path.endsWith('course_theme.dart');

List<File> _libDartFiles() {
  return Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) => !_isTokenFile(f.path))
      .toList();
}

void main() {
  group('字号阶梯', () {
    test('单调递增，没有重复档位', () {
      const sizes = <double>[
        AppType.micro,
        AppType.caption2,
        AppType.caption1,
        AppType.footnote,
        AppType.subhead,
        AppType.body,
        AppType.callout,
        AppType.headline,
        AppType.title3,
        AppType.title2,
        AppType.title1,
        AppType.display,
        AppType.hero,
      ];
      for (var i = 1; i < sizes.length; i++) {
        expect(sizes[i], greaterThan(sizes[i - 1]), reason: '第 $i 档没有更大');
      }
    });

    test('行高按用途分档，正文比标题松', () {
      expect(AppType.lineTight, lessThan(AppType.lineSnug));
      expect(AppType.lineSnug, lessThan(AppType.lineNormal));
      expect(AppType.lineNormal, lessThan(AppType.lineLoose));
    });
  });

  test('圆角阶梯单调递增', () {
    const radii = <double>[
      AppRadius.hairline,
      AppRadius.micro,
      AppRadius.xs,
      AppRadius.sm,
      AppRadius.md,
      AppRadius.lg,
      AppRadius.card,
      AppRadius.xl,
      AppRadius.xxl,
    ];
    for (var i = 1; i < radii.length; i++) {
      expect(radii[i], greaterThan(radii[i - 1]));
    }
  });

  test('间距是 4pt 网格', () {
    const spaces = <double>[
      AppSpace.xs,
      AppSpace.sm,
      AppSpace.md,
      AppSpace.lg,
      AppSpace.xl,
      AppSpace.xxl,
      AppSpace.xxxl,
    ];
    for (final s in spaces) {
      expect(s % 4, 0, reason: '$s 不在 4pt 网格上');
    }
  });

  test('预置文字样式取的是 token，不是各自写死的字面量', () {
    expect(AppText.itemTitle.fontSize, AppType.body);
    expect(AppText.itemTitle.fontWeight, FontWeight.w600);
    expect(AppText.cardTitleStrong.fontSize, AppType.callout);
    expect(AppText.cardTitleStrong.fontWeight, FontWeight.w700);
    expect(AppText.navTitle.fontSize, AppType.title3);
    expect(AppText.body.fontSize, AppType.body);
    expect(AppText.caption.fontSize, AppType.caption1);
    expect(AppText.pageTitle.fontSize, AppType.title2);
    for (final style in <TextStyle>[
      AppText.pageTitle,
      AppText.navTitle,
      AppText.cardTitleStrong,
      AppText.itemTitle,
      AppText.body,
      AppText.caption,
    ]) {
      expect(style.fontSize, isNotNull);
      expect(style.color, isNotNull);
    }
  });

  group('守门：页面里不许再出现裸值', () {
    test('没有裸字号', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        // 不只看纯数字：`fontSize: compact ? 9.5 : 10.5` 这种三元表达式
        // 也是裸值，一样要抓
        for (final m in RegExp(r'fontSize:\s*([^,\n]+)').allMatches(text)) {
          final value = m.group(1)!.trim();
          // 只要引用了阶梯（含三元表达式里引用）就算合规
          if (value.contains('AppType.')) continue;
          if (!RegExp(r'[0-9]').hasMatch(value)) continue;
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '字号请用 AppType.xxx\n${offenders.join('\n')}',
      );
    });

    test('没有裸圆角', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        // 只抓"纯常量"圆角：`circular(3.5 * sx)` 这类矢量图标的计算值
        // 不属于 UI 圆角，别硬套 token
        for (final m in RegExp(
          r'(?:BorderRadius|Radius)\.circular\(\s*[0-9.]+\s*\)',
        ).allMatches(text)) {
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '圆角请用 AppRadius.xxx\n${offenders.join('\n')}',
      );
    });

    test('已 token 化的色值不再以字面量出现', () {
      // 这些都是 AppColors 里已有的值，页面里再写字面量就等于绕过主题
      const banned = <String>[
        '0xFFA31C1C',
        '0xFFF6F6F8',
        '0xFF1A1A1A',
        '0xFF8A8A8E',
        '0xFFE5E7EB',
        '0xFFF3F4F6',
        '0xFFF9FAFB',
        '0xFFFAFAFA',
        '0xFFEDEDED',
        '0xFFD1D5DB',
        '0xFF9CA3AF',
        '0xFF2E8B57',
        '0xFFDC2626',
        '0xFFD97706',
        '0xFF3B5BDB',
        '0xFFFEF2F2',
        '0xFF8E8E93',
        '0xFF767680',
        '0xFF3C3C43',
        '0x33000000',
        '0x14000000',
      ];
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        for (final value in banned) {
          if (text.contains('Color($value)')) {
            offenders.add('${file.path}: $value');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '这些色值已有 token，请用 AppColors.xxx\n${offenders.join('\n')}',
      );
    });
  });

  // -------------------------------------------------------------------------
  // 面与标的守门
  //
  // 迁移前这些私有函数各写了一遍：_card ×5、_tag ×4、_sectionTitle ×4，
  // 于是"同一张卡片"在列表页/详情页/设置页是三种内边距和三种圆角。
  // 现在统一走 lib/widgets/app_surfaces.dart，这里拦住它们复活。
  // -------------------------------------------------------------------------
  group('守门：面与标只用 app_surfaces 的组件', () {
    test('没有私有的 _card / _tag / _sectionTitle', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        for (final m in RegExp(
          r'Widget _(card|tag|sectionTitle)\(',
        ).allMatches(text)) {
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '白卡/标签/区块标题请用 AppCard / AppTag / AppSectionTitle / '
            'AppGroupHeader（lib/widgets/app_surfaces.dart）\n'
            '${offenders.join('\n')}',
      );
    });

    test('加载指示器只用 AppSpinner', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        if (text.contains('CircularProgressIndicator(')) {
          offenders.add(file.path);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '加载指示器请用 AppSpinner（iOS 菊花，尺寸/颜色统一）\n'
            '${offenders.join('\n')}',
      );
    });

    test('列表页留白用 AppSpace.listInsets', () {
      // 迁移前 7 处各写一遍这个四元组。特例（带顶部标题栏、Tab 页）可以显式
      // 写自己的 padding，但这一个值反复出现就说明有人又在抄。
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        if (text.contains('EdgeInsets.fromLTRB(16, 12, 16, 24)')) {
          offenders.add(file.path);
        }
      }
      expect(
        offenders,
        isEmpty,
        reason: '列表页留白请用 AppSpace.listInsets\n${offenders.join('\n')}',
      );
    });
  });
}
