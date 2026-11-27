import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/pages/life/widgets/life_todo_card.dart';
import 'package:project_usst/pages/profile/profile_edit_dialog.dart';
import 'package:project_usst/pages/space/space_booking_controller.dart';
import 'package:project_usst/widgets/deadline_reminder_card.dart';

class _FakeSpaceBookingApi extends SpaceBookingApi {
  Future<List<SpaceRoom>> Function(String? date)? onFetchRooms;
  Future<List<SpaceReservation>> Function()? onFetchCurrent;
  Future<SpaceReservationPage> Function(int page)? onFetchHistory;

  @override
  Future<bool> ensureAuthenticated({bool force = false}) async => true;

  @override
  Future<List<SpaceRoom>> fetchRooms({String? date}) async {
    if (onFetchRooms != null) return onFetchRooms!(date);
    return const <SpaceRoom>[];
  }

  @override
  Future<List<SpaceReservation>> fetchCurrentReservations() async {
    if (onFetchCurrent != null) return onFetchCurrent!();
    return const <SpaceReservation>[];
  }

  @override
  Future<SpaceReservationPage> fetchReservationHistory({
    int page = 1,
    int size = 20,
  }) async {
    if (onFetchHistory != null) return onFetchHistory!(page);
    return const SpaceReservationPage(
      items: <SpaceReservation>[],
      page: 1,
      hasMore: false,
    );
  }
}

SpaceRoom _room(String id, String name) => SpaceRoom(
  id: id,
  name: name,
  floor: '2F',
  roomType: '研修间',
  minNum: 1,
  maxNum: 4,
  devices: '',
  status: 0,
  buildingName: '图书馆',
);

void main() {
  group('Layer 07: SpaceBookingController 状态保留与复位', () {
    test('historyResetFailed 在后续 loadHistory 或 initAndLoad 成功后复位', () async {
      final api = _FakeSpaceBookingApi();
      api.onFetchRooms = (_) async => <SpaceRoom>[_room('r1', '201')];
      api.onFetchCurrent = () async => const <SpaceReservation>[];
      api.onFetchHistory = (_) async =>
          throw const AppException(AppFailure.network, '历史加载失败');

      final c = SpaceBookingController(initialApi: api);
      addTearDown(c.dispose);

      await c.initAndLoad();
      expect(c.historyResetFailed, isTrue);

      api.onFetchHistory = (_) async => const SpaceReservationPage(
        items: <SpaceReservation>[],
        page: 1,
        hasMore: false,
      );
      await c.loadHistory(reset: true);
      expect(c.historyResetFailed, isFalse);

      api.onFetchHistory = (_) async =>
          throw const AppException(AppFailure.network, '再次失败');
      await c.loadHistory(reset: true);
      expect(c.historyResetFailed, isTrue);

      api.onFetchHistory = (_) async => const SpaceReservationPage(
        items: <SpaceReservation>[],
        page: 1,
        hasMore: false,
      );
      await c.initAndLoad();
      expect(c.historyResetFailed, isFalse);
    });

    test('同日刷新 rooms 失败保留旧列表并 toast；切日期失败清空旧列表', () async {
      final toasts = <String>[];
      var failRooms = false;
      final api = _FakeSpaceBookingApi();
      api.onFetchRooms = (_) async {
        if (failRooms) {
          throw const AppException(AppFailure.network, '网络异常');
        }
        return <SpaceRoom>[_room('r1', '201')];
      };
      api.onFetchCurrent = () async => const <SpaceReservation>[];
      api.onFetchHistory = (_) async => const SpaceReservationPage(
        items: <SpaceReservation>[],
        page: 1,
        hasMore: false,
      );

      final c = SpaceBookingController(initialApi: api, onToast: toasts.add);
      addTearDown(c.dispose);

      await c.initAndLoad();
      expect(c.rooms, hasLength(1));

      // 同日刷新失败：保留已有 rooms，走 toast
      failRooms = true;
      await c.loadRooms(c.selectedDate);
      expect(c.rooms, hasLength(1));
      expect(toasts, isNotEmpty);

      // 切换到新日期且失败：清空旧日期 rooms
      final nextDay = c.selectedDate.add(const Duration(days: 1));
      await c.changeDate(nextDay);
      expect(c.rooms, isEmpty);
    });
  });

  group('Layer 07: DeadlineReminderCard 并发开关护栏', () {
    testWidgets('快速连续切换开关时，旧请求完成后不会回写新状态', (tester) async {
      final firstSave = Completer<void>();
      final secondSave = Completer<void>();
      var saveCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeadlineReminderCard(
              reminderKey: 'hw_1',
              subtitle: '截止提醒',
              loadEnabled: (_) async => false,
              saveEnabled: (_, _) {
                saveCount++;
                return saveCount == 1 ? firstSave.future : secondSave.future;
              },
              onSchedule: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 第一次开启
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);

      // 立即第二次关闭
      await tester.tap(find.byType(Switch));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      // 第一次失败，不应把状态回滚到 false 之外或弹出错误状态
      firstSave.completeError(Exception('stale error'));
      await tester.pump();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);

      secondSave.complete();
      await tester.pumpAndSettle();
      expect(tester.widget<Switch>(find.byType(Switch)).value, isFalse);
    });
  });

  group('Layer 07: showProfileEditDialog 控制器生命周期', () {
    testWidgets('弹窗关闭后安全释放 TextEditingController', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () {
                  showProfileEditDialog(
                    context,
                    initialNickname: '小明',
                    initialAvatar: '🎓',
                    fallbackName: '小明',
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);

      await tester.enterText(find.byType(TextField), '新昵称');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    });
  });

  group('Layer 07: LifeTodoCard 定时器随可见性与前后台启停', () {
    testWidgets('TickerMode 停用与前后台切换后不残留定时器', (tester) async {
      final now = DateTime(2026, 11, 26, 12, 0);
      final todo = LmsTodo(
        id: 1,
        courseId: 10,
        title: '实验报告',
        courseName: '计算机网络',
        type: 'homework',
        deadline: now.add(const Duration(hours: 2)),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TickerMode(
              enabled: true,
              child: LifeTodoCard(
                todos: <LmsTodo>[todo],
                cxWorks: const [],
                onOpenTodo: (_) {},
                onOpenCxWork: (_) {},
                now: () => now,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 切到后台
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();

      // 切回前台
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();

      // 切到非当前 Tab (TickerMode=false)
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TickerMode(
              enabled: false,
              child: LifeTodoCard(
                todos: <LmsTodo>[todo],
                cxWorks: const [],
                onOpenTodo: (_) {},
                onOpenCxWork: (_) {},
                now: () => now,
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      // 卸载干净，无 pending timers
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
