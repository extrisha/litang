import 'dart:io';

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
      expect(AppType.lineSingle, lessThan(AppType.lineTight));
      expect(AppType.lineTight, lessThan(AppType.lineSnug));
      expect(AppType.lineSnug, lessThan(AppType.lineNormal));
      expect(AppType.lineNormal, lessThan(AppType.lineLoose));
      expect(AppType.lineLoose, lessThan(AppType.lineReading));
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

  test('网格外只有 tight(6) / snug(10) 两个登记过的例外', () {
    // 这两档是实测出来的（28 / 36 处），留在网格外但必须显式登记，
    // 免得下一个人以为"既然有 6 和 10，那 14、18 也能加一个"。
    expect(AppSpace.tight % 4, isNot(0));
    expect(AppSpace.tight, greaterThan(AppSpace.xs));
    expect(AppSpace.tight, lessThan(AppSpace.sm));
    expect(AppSpace.snug % 4, isNot(0));
    expect(AppSpace.snug, greaterThan(AppSpace.sm));
    expect(AppSpace.snug, lessThan(AppSpace.md));
  });

  test('文字样式不再集中成 const 表（颜色必须来自 palette）', () {
    // AppText 已删除：static const TextStyle 装不了主题色，深色下会把黑字
    // 压在黑底上。字号/字重/行高仍由 AppType 统一，颜色就地取 context.palette。
    expect(AppType.body, 14);
    expect(AppType.lineSnug, lessThan(AppType.lineNormal));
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

    test('没有裸行高', () {
      // 行高是"文字长什么样"的第四个维度（字号/字重/颜色之后），原来没人管：
      // 全库 TextStyle 里出现过 1.1 / 1.3 / 1.4 / 1.5 / 1.6 / 1.65 / 1.7 / 1.8
      // 八个取值，长正文在一屏里能差 30% 的阅读密度。现在只留六档 token。
      //
      // 判定方式：按括号平衡扫描每个 `TextStyle(...)` 块内部的参数，匹配
      // `height: <数字>`（含整数 1 与小数 1.5），避免误伤 `SizedBox(height: ...)`。
      final offenders = <String>[];
      final callRe = RegExp(r'\bTextStyle\(');
      final rawHeightRe = RegExp(r'\bheight:\s*([0-9]+(?:\.[0-9]+)?)\s*[,)]');
      for (final file in _libDartFiles()) {
        // 图标字形指标：1.0 是为了让数字落在字形几何中心，不是排版行高
        if (file.path.endsWith('usst_today_icon.dart')) continue;
        final text = file.readAsStringSync();
        for (final match in callRe.allMatches(text)) {
          var depth = 1;
          var pos = match.end;
          while (pos < text.length && depth > 0) {
            final ch = text.codeUnitAt(pos);
            if (ch == 40) {
              depth++;
            } else if (ch == 41) {
              depth--;
            }
            pos++;
          }
          final block = text.substring(match.start, pos);
          for (final h in rawHeightRe.allMatches(block)) {
            final line = text
                .substring(0, match.start + h.start)
                .split('\n')
                .length;
            offenders.add('${file.path}:$line: ${h.group(0)!.trim()}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '行高请用 AppType.lineSingle / lineTight / lineSnug / lineNormal / '
            'lineLoose / lineReading\n${offenders.join('\n')}',
      );
    });

    test('已 token 化的色值不再以字面量出现', () {
      // 这些都是 AppColors 里已有的值，页面里再写字面量就等于绕过主题
      const banned = <String>[
        '0xFFA31C1C',
        '0xFFF6F6F8',
        '0xFF1A1A1A',
        // textSecondary：3.44:1 的旧值 + 现在达标的 4.5:1 新值，两个都别回写
        '0xFF8A8A8E',
        '0xFF6E6E73',
        '0xFFE5E7EB',
        '0xFFF3F4F6',
        '0xFFF9FAFB',
        '0xFFFAFAFA',
        '0xFFEDEDED',
        '0xFFD1D5DB',
        // textMuted：2.54:1 的旧值 + 现在达标的 4.5:1 新值
        '0xFF9CA3AF',
        '0xFF667085',
        '0xFF2E8B57',
        // danger：3.95:1 的旧值 + 现在达标的 4.5:1 新值
        '0xFFDC2626',
        '0xFFC81E1E',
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
      final patterns = <String, RegExp>{
        for (final value in banned)
          value: RegExp(
            r'\bColor\(\s*' + RegExp.escape(value) + r'\s*\)',
            caseSensitive: false,
          ),
      };
      for (final file in _libDartFiles()) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          for (final entry in patterns.entries) {
            if (entry.value.hasMatch(lines[i])) {
              offenders.add('${file.path}:${i + 1}: ${entry.key}');
            }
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
    test('没有私有的 _card / _tag / _sectionTitle / _group', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final text = file.readAsStringSync();
        for (final m in RegExp(
          r'Widget _(card|tag|sectionTitle|group)\(',
        ).allMatches(text)) {
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '白卡/标签/区块标题/分组请用 AppCard / AppTag / AppSectionTitle / '
            'AppGroupHeader / AppListGroup（lib/widgets/app_surfaces.dart）\n'
            '${offenders.join('\n')}',
      );
    });

    test('环境参数按字段订阅，禁止新增 MediaQuery.of(', () {
      final offenders = <String>[];
      final mediaQueryRe = RegExp(r'MediaQuery\.(of|maybeOf)\(');
      for (final file in _libDartFiles()) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (!mediaQueryRe.hasMatch(lines[i])) continue;
          offenders.add('${file.path}:${i + 1}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '请改用 MediaQuery.sizeOf / viewInsetsOf / paddingOf / '
            'textScalerOf / maybeDisableAnimationsOf\n${offenders.join('\n')}',
      );
    });

    test('加载指示器只用 AppSpinner / AppProgressBar', () {
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        // 这两个组件的实现处当然要直接构造框架控件
        if (file.path.endsWith('app_progress.dart')) continue;
        final text = file.readAsStringSync();
        if (text.contains('CircularProgressIndicator(')) {
          offenders.add('${file.path}: CircularProgressIndicator');
        }
        if (text.contains('LinearProgressIndicator(')) {
          offenders.add('${file.path}: LinearProgressIndicator');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '环形指示器请用 AppSpinner（iOS 菊花），横向进度条请用 AppProgressBar'
            '（高度/圆角/颜色统一）：\n'
            '${offenders.join('\n')}',
      );
    });

    test('菊花尺寸只用四档档位，不再手传 radius', () {
      // 收敛前 33 个调用点散着 5/6/7/8/9 五种半径，白菊花还有 7 和 8 两种。
      // 现在只有 AppSpinner() / .inline() / .tiny() / .hud() / .onBrand()。
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        if (file.path.endsWith('app_spinner.dart')) continue;
        final text = file.readAsStringSync();
        for (final m in RegExp(
          r'AppSpinner(?:\.\w+)?\([^)]*radius:',
        ).allMatches(text)) {
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '菊花尺寸请用 AppSpinner 的档位构造：AppSpinner() / .inline() / '
            '.tiny() / .hud() / .onBrand()\n${offenders.join('\n')}',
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

    test('不从未经 token 的 textTheme 取文字样式', () {
      // `Theme.of(ctx).textTheme.bodySmall` 拿到的是 M3 的 12pt + colorScheme
      // 派生色（紫灰），字号不在 AppType 阶梯上、颜色也不是 context.palette——
      // 等于给"文字长什么样"开了第二个真值。就地写
      // `TextStyle(fontSize: AppType.x, color: p.y)`。
      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          if (!lines[i].contains('textTheme.')) continue;
          offenders.add('${file.path}:${i + 1}');
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '文字样式请就地写 TextStyle(fontSize: AppType.x, color: p.y)\n'
            '${offenders.join('\n')}',
      );
    });

    test('弹窗、底部弹层与轻提示只用 app_overlays / app_toast，不再裸写框架入口', () {
      final offenders = <String>[];
      final banned = RegExp(
        r'\b(showDialog|showModalBottomSheet|showGeneralDialog|SnackBar|AlertDialog)\s*(?:<[^>]+>)?\s*\(',
      );
      for (final file in _libDartFiles()) {
        if (file.path.endsWith('app_overlays.dart') ||
            file.path.endsWith('app_toast.dart')) {
          continue;
        }
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          final m = banned.firstMatch(lines[i]);
          if (m != null) {
            offenders.add('${file.path}:${i + 1}: ${m.group(0)}');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '请使用 showAppDialog / showAppSheet / AppAlertDialog / AppToast.show\n'
            '${offenders.join('\n')}',
      );
    });

    test('形状语言守门：AppRadius.pill / xxl / xl 与 CircleAvatar 仅限白名单', () {
      const pillWhitelist = <String>{
        'app_scroll_to_top.dart',
        'app_refresh.dart',
        'life_course_card.dart',
        'widget_preview_card.dart',
      };
      const xxlWhitelist = <String>{
        'app_overlays.dart',
        'about_page.dart',
        'widget_preview_card.dart',
      };
      const xlWhitelist = <String>{'widget_preview_card.dart'};
      const circleAvatarWhitelist = <String>{'profile_widgets.dart'};

      String basename(String path) => path.split(RegExp(r'[/\\]')).last;

      final offenders = <String>[];
      for (final file in _libDartFiles()) {
        final name = basename(file.path);
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final trimmed = lines[i].trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          final line = lines[i];
          if (line.contains('AppRadius.pill') &&
              !pillWhitelist.contains(name)) {
            offenders.add('${file.path}:${i + 1}: AppRadius.pill');
          }
          if (line.contains('AppRadius.xxl') && !xxlWhitelist.contains(name)) {
            offenders.add('${file.path}:${i + 1}: AppRadius.xxl');
          }
          if (RegExp(r'\bAppRadius\.xl\b').hasMatch(line) &&
              !xlWhitelist.contains(name)) {
            offenders.add('${file.path}:${i + 1}: AppRadius.xl');
          }
          if (line.contains('CircleAvatar(') &&
              !circleAvatarWhitelist.contains(name)) {
            offenders.add('${file.path}:${i + 1}: CircleAvatar');
          }
        }
      }
      expect(
        offenders,
        isEmpty,
        reason:
            '请遵守 §11.1.2 形状语言规范（禁用半圆胶囊，功能图标用 AppIconBadge）：\n'
            '${offenders.join('\n')}',
      );
    });
  });
}
