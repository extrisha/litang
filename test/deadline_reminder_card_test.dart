import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/widgets/deadline_reminder_card.dart';

void main() {
  testWidgets('加载中时开关默认关闭且不可点击，加载后可切换与回滚', (tester) async {
    final loadCompleter = Completer<bool>();
    var saved = <String, bool>{};
    var scheduled = 0;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DeadlineReminderCard(
            reminderKey: 'tron:1',
            subtitle: '截止前 1 天和 2 小时各提醒一次',
            loadEnabled: (_) => loadCompleter.future,
            saveEnabled: (key, value) async {
              saved[key] = value;
            },
            onSchedule: () async {
              scheduled++;
            },
          ),
        ),
      ),
    );

    final loadingTile = tester.widget<SwitchListTile>(
      find.byType(SwitchListTile),
    );
    expect(loadingTile.value, isFalse);
    expect(loadingTile.onChanged, isNull);

    loadCompleter.complete(false);
    await tester.pumpAndSettle();

    var loadedTile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(loadedTile.value, isFalse);
    expect(loadedTile.onChanged, isNotNull);

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    loadedTile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(loadedTile.value, isTrue);
    expect(saved['tron:1'], isTrue);
    expect(scheduled, 1);
  });

  testWidgets('调度失败时自动回滚开关状态', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DeadlineReminderCard(
            reminderKey: 'cx:2',
            subtitle: '提醒说明',
            loadEnabled: (_) async => false,
            saveEnabled: (_, _) async {},
            onSchedule: () async => throw StateError('permission denied'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byType(SwitchListTile));
    await tester.pumpAndSettle();

    final tile = tester.widget<SwitchListTile>(find.byType(SwitchListTile));
    expect(tile.value, isFalse);
    expect(find.text('提醒设置失败，请检查通知权限后重试'), findsOneWidget);
  });
}
