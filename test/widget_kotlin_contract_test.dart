import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 小组件「Dart ↔ Kotlin 数据契约」的守门。
///
/// 这里只盯住踩过一次坑的那条：`weather_synced_at` 由 Flutter 侧写成 `int`
/// （home_widget 底层 `putInt`），Kotlin 侧原来用 `prefs.getLong(...)` 读，
/// 直接 `ClassCastException`——4×1 的 `onUpdate` 没有 try，整个进程崩掉。
///
/// 现在 Kotlin 统一走 `WeatherFetcher.readTimestamp(prefs, key)`。这条测试就是
/// 防止谁"顺手"再写回 `getLong("weather_synced_at")`。
void main() {
  final kotlinRoot = Directory('android/app/src/main/kotlin');

  List<File> kotlinFiles() {
    if (!kotlinRoot.existsSync()) return <File>[];
    return kotlinRoot
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.kt'))
        .toList();
  }

  test('Kotlin 读 weather_synced_at 必须走 readTimestamp（Int/Long 都吃）', () {
    final offenders = <String>[];
    final typedRead = RegExp(
      r'(getLong|getInt|getString|getFloat)\(\s*"weather_synced_at"',
    );
    for (final file in kotlinFiles()) {
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (line.trimLeft().startsWith('//')) continue;
        if (typedRead.hasMatch(line)) {
          offenders.add('${file.path.replaceAll(r'\', '/')}:${i + 1}  $line');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          '这个 key 一边是 Int（Flutter 写）、一边是 Long（原生写），'
          '直接 getLong/getInt 会 ClassCastException。请用 '
          'WeatherFetcher.readTimestamp(prefs, "weather_synced_at")：\n'
          '${offenders.join('\n')}',
    );
  });

  test('readTimestamp 依然存在（别在重构里被删掉）', () {
    final sources = kotlinFiles().map((f) => f.readAsStringSync()).join('\n');
    expect(
      sources.contains('fun readTimestamp('),
      isTrue,
      reason: 'WeatherFetcher.readTimestamp 是 Int/Long 兼容的唯一入口',
    );
  });

  test('两个 provider 的 onUpdate 都包了 try（异常不能崩广播接收者）', () {
    final offenders = <String>[];
    for (final name in <String>[
      'TodayScheduleWidgetProvider.kt',
      'TodayCompactWidgetProvider.kt',
    ]) {
      final file = kotlinFiles().where((f) => f.path.endsWith(name));
      if (file.isEmpty) continue;
      final text = file.first.readAsStringSync();
      final onUpdate = RegExp(r'override fun onUpdate\([\s\S]*?\n    \}')
          .firstMatch(text)
          ?.group(0);
      if (onUpdate == null || !onUpdate.contains('try {')) {
        offenders.add(name);
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'onUpdate 里抛异常 = 广播接收者未捕获异常（4×1 那次就是整个进程崩）。'
          '请把跨天推演与天气刷新各自放进 try：\n${offenders.join('\n')}',
    );
  });

  test('WidgetScheduleAlarms 走纯本地 ACTION_SCHEDULE_TICK 并包含提前量边界', () {
    final alarmsFile = kotlinFiles().firstWhere(
      (f) => f.path.endsWith('WidgetScheduleAlarms.kt'),
    );
    final text = alarmsFile.readAsStringSync();
    expect(text, contains('ACTION_SCHEDULE_TICK'));
    expect(text, isNot(contains('ACTION_REFRESH_SCHEDULE')));
    expect(text, contains('widget_upcoming_minutes'));
  });

  test('TodayScheduleWidgetProvider 到点闹钟分支不走限频也不抓天气，且不重复刷 4×1', () {
    final providerFile = kotlinFiles().firstWhere(
      (f) => f.path.endsWith('TodayScheduleWidgetProvider.kt'),
    );
    final text = providerFile.readAsStringSync();
    final tickBranch = RegExp(
      r'if \(intent\.action == ACTION_SCHEDULE_TICK\)[\s\S]*?\n            \}',
    ).firstMatch(text)?.group(0);
    expect(tickBranch, isNotNull);
    expect(tickBranch, isNot(contains('WidgetRefreshGate')));
    expect(tickBranch, isNot(contains('WeatherFetcher')));

    final updateAppWidgetBody = RegExp(
      r'fun updateAppWidget\([\s\S]*?\n        \}',
    ).firstMatch(text)?.group(0);
    expect(updateAppWidgetBody, isNotNull);
    expect(
      updateAppWidgetBody,
      isNot(contains('TodayCompactWidgetProvider.updateAll')),
    );
    expect(text, contains('widget_upcoming_minutes'));

    final toggleBranch = RegExp(
      r'if \(intent\.action == ACTION_TOGGLE_VIEW_MODE\)[\s\S]*?\n            \}',
    ).firstMatch(text)?.group(0);
    expect(toggleBranch, isNotNull);
    expect(toggleBranch, contains('.commit()'));
    expect(toggleBranch, contains('partiallyUpdateAppWidget'));

    final bgText = kotlinFiles()
        .firstWhere((f) => f.path.endsWith('WidgetBackground.kt'))
        .readAsStringSync();
    expect(bgText, contains('MAX_BITMAP_PIXELS'));
  });

  test('4×2 小组件左上角包含消费码按钮并绑定 litang://ecard（独立 requestCode）', () {
    final xml = File(
      'android/app/src/main/res/layout/widget_today_schedule.xml',
    ).readAsStringSync();
    expect(xml, contains('widget_left_panel'));
    expect(xml, contains('widget_ecard_btn'));

    final providerText = kotlinFiles()
        .firstWhere((f) => f.path.endsWith('TodayScheduleWidgetProvider.kt'))
        .readAsStringSync();
    expect(providerText, contains('R.id.widget_ecard_btn'));
    expect(providerText, contains('litang://ecard'));
    expect(
      RegExp(r'PendingIntent\.getActivity\(\s*context,\s*4,\s*ecardIntent')
          .hasMatch(providerText),
      isTrue,
    );
  });

  test(
    'Android 端不再保留自研 ScreenControlHandler，且 MainActivity 清理历史小组件 Intent',
    () {
      expect(
        kotlinFiles().any((f) => f.path.endsWith('ScreenControlHandler.kt')),
        isFalse,
      );
      final mainActivityText = kotlinFiles()
          .firstWhere((f) => f.path.endsWith('MainActivity.kt'))
          .readAsStringSync();
      expect(mainActivityText, contains('FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY'));
      expect(mainActivityText, contains('override fun onNewIntent('));
      expect(mainActivityText, contains('setIntent(intent)'));
    },
  );

  group('小组件字号与封顶缩放契约', () {
    test('原生 XML 不再使用 9sp，且 4×2 日期行防换行截断', () {
      for (final path in <String>[
        'android/app/src/main/res/layout/widget_today_schedule.xml',
        'android/app/src/main/res/layout/widget_course_item.xml',
        'android/app/src/main/res/layout/widget_today_schedule_compact.xml',
      ]) {
        final xml = File(path).readAsStringSync();
        expect(xml, isNot(contains('"9sp"')), reason: '$path 仍包含 9sp');
      }
      final mainXml = File(
        'android/app/src/main/res/layout/widget_today_schedule.xml',
      ).readAsStringSync();
      final dateBlock = RegExp(r'android:id="@\+id/widget_date_text"[\s\S]*?/>')
          .firstMatch(mainXml)
          ?.group(0);
      expect(dateBlock, isNotNull);
      expect(dateBlock, contains('android:maxLines="1"'));
      expect(dateBlock, contains('android:ellipsize="end"'));

      final weekdayBlock = RegExp(
        r'android:id="@\+id/widget_weekday_text"[\s\S]*?/>',
      ).firstMatch(mainXml)?.group(0);
      expect(weekdayBlock, isNotNull);
      expect(weekdayBlock, contains('android:maxLines="1"'));
      expect(weekdayBlock, contains('android:ellipsize="end"'));
    });

    test('WidgetTypography 定义 0.95f..1.15f 封顶缩放并在三处渲染入口接入', () {
      final typoFile = kotlinFiles().firstWhere(
        (f) => f.path.endsWith('WidgetTypography.kt'),
      );
      final typoText = typoFile.readAsStringSync();
      expect(typoText, contains('MIN_FONT_SCALE = 0.95f'));
      expect(typoText, contains('MAX_FONT_SCALE = 1.15f'));
      expect(typoText, contains('TypedValue.COMPLEX_UNIT_DIP'));

      for (final (name, method) in <(String, String)>[
        (
          'TodayScheduleWidgetProvider.kt',
          'WidgetTypography.applyMainWidgetSizes',
        ),
        (
          'TodayScheduleWidgetProvider.kt',
          'WidgetTypography.applyModeViewSizes',
        ),
        (
          'TodayScheduleWidgetService.kt',
          'WidgetTypography.applyCourseItemSizes',
        ),
        (
          'TodayCompactWidgetProvider.kt',
          'WidgetTypography.applyCompactWidgetSizes',
        ),
      ]) {
        final text = kotlinFiles()
            .firstWhere((f) => f.path.endsWith(name))
            .readAsStringSync();
        expect(text, contains(method), reason: '$name 缺少 $method');
      }
    });
  });
}
