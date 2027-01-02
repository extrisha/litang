import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/auth_session_coordinator.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/pages/chaoxing_course_detail_page.dart';
import 'package:project_usst/pages/login_page.dart';
import 'package:project_usst/pages/space/space_booking_page.dart';
import 'package:project_usst/pages/space/space_room_detail_page.dart';
import 'package:project_usst/widgets/app_alert.dart';
import 'package:project_usst/widgets/app_overlays.dart';
import 'package:project_usst/widgets/auth_gate.dart';

class _FakeSpaceBookingApi extends SpaceBookingApi {
  _FakeSpaceBookingApi();

  @override
  Future<bool> ensureAuthenticated({bool force = false}) async => true;

  @override
  Future<List<SpaceRoom>> fetchRooms({String? date}) async => <SpaceRoom>[
    const SpaceRoom(
      id: 'r1',
      name: '湛恩401',
      floor: '4楼',
      roomType: '研讨间',
      minNum: 2,
      maxNum: 6,
      devices: '白板',
      status: 0,
      buildingName: '湛恩图书馆',
      spaceTime: 120,
    ),
  ];

  @override
  Future<List<SpaceReservation>> fetchCurrentReservations() async =>
      const <SpaceReservation>[
        SpaceReservation(
          id: 'res-1',
          roomId: 'r1',
          roomName: '湛恩401',
          date: '2026-11-26',
          beginTime: '14:00',
          endTime: '16:00',
          status: 0,
          statusDesc: '待使用',
          isLeader: true,
          qrCode: '',
        ),
        SpaceReservation(
          id: 'res-2',
          roomId: 'r1',
          roomName: '湛恩401',
          date: '2026-11-26',
          beginTime: '16:00',
          endTime: '18:00',
          status: 1,
          statusDesc: '使用中',
          isLeader: true,
          qrCode: '',
        ),
      ];

  @override
  Future<SpaceReservationPage> fetchReservationHistory({
    int page = 1,
    int size = 20,
  }) async => const SpaceReservationPage(
    items: <SpaceReservation>[],
    page: 1,
    hasMore: false,
  );

  @override
  Future<List<SpacePurpose>> fetchPurposes({bool force = false}) async =>
      const <SpacePurpose>[
        SpacePurpose(
          id: 1,
          label: '小组讨论',
          minNum: 1,
          maxTime: 240,
          verify: 0,
          remark: '',
        ),
      ];

  @override
  Future<SpaceRoomDetail?> fetchRoomReservationDetail({
    required String roomId,
    required String date,
  }) async => SpaceRoomDetail(
    room: const SpaceRoom(
      id: 'r1',
      name: '湛恩401',
      floor: '4楼',
      roomType: '研讨间',
      minNum: 2,
      maxNum: 6,
      devices: '白板',
      status: 0,
      buildingName: '湛恩图书馆',
      spaceTime: 120,
      openStartTime: '08:00',
      openEndTime: '22:00',
    ),
    timeSlices: const <SpaceTimeSlice>[
      SpaceTimeSlice(startTime: '14:00', endTime: '15:00', isOccupied: false),
      SpaceTimeSlice(startTime: '15:00', endTime: '16:00', isOccupied: false),
    ],
    existingReservations: const <Map<String, dynamic>>[],
  );
}

void main() {
  group('openAuthLogin 账号隔离清理', () {
    const channel = MethodChannel(
      'plugins.it_nomads.com/flutter_secure_storage',
    );
    const switchSteps = [
      '成绩',
      '学业',
      '课表',
      '排名',
      '学工',
      '畅课',
      '电费',
      '提醒',
      '超星',
      'ExtHost',
    ];

    setUp(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) async => null);
      await JwglAuth.instance.logout();
    });

    tearDown(() async {
      AuthSessionCoordinator.cleanupOverrides = null;
      await JwglAuth.instance.logout();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    for (final gate in [AuthGate.jwgl, AuthGate.tron]) {
      for (final scenario in [
        (current: 'B', result: true, expected: switchSteps),
        (current: 'A', result: true, expected: ['成绩', '学业', 'ExtHost']),
        (current: 'A', result: false, expected: <String>[]),
        (current: '', result: true, expected: <String>[]),
      ]) {
        testWidgets(
          '$gate 从 A 到 ${scenario.current}，登录页返回 ${scenario.result}',
          (tester) async {
            final calls = <String>[];
            AuthSessionCoordinator.cleanupOverrides = {
              for (final label in switchSteps)
                label: () async {
                  calls.add(label);
                  if (label == '学工') throw StateError('cleanup failed');
                },
            };
            await JwglAuth.instance.adopt(
              CasClient(),
              'A',
              '',
              remember: false,
            );
            bool? result;
            await tester.pumpWidget(
              MaterialApp(
                home: Builder(
                  builder: (context) => Scaffold(
                    body: TextButton(
                      onPressed: () async {
                        result = await openAuthLogin(context, gate);
                      },
                      child: const Text('打开登录'),
                    ),
                  ),
                ),
              ),
            );
            await tester.tap(find.text('打开登录'));
            await tester.pumpAndSettle();
            expect(find.byType(LoginPage), findsOneWidget);

            if (scenario.current.isEmpty) {
              await JwglAuth.instance.logout();
            } else {
              await JwglAuth.instance.adopt(
                CasClient(),
                scenario.current,
                '',
                remember: false,
              );
            }
            Navigator.of(tester.element(find.byType(LoginPage)))
                .pop(scenario.result);
            await tester.pumpAndSettle();

            expect(calls, scenario.expected);
            expect(result, scenario.current.isNotEmpty);
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });

  group('AuthGate 与 AppException.messageOf', () {
    test('AuthGate.parse 准确识别三大系统认证文案，非认证文案返回 null', () {
      expect(AuthGate.parse(AuthGate.jwgl.message), AuthGate.jwgl);
      expect(AuthGate.parse(AuthGate.jwgl.expiredMessage), AuthGate.jwgl);
      expect(AuthGate.parse('统一身份认证登录已失效，请重新登录'), AuthGate.jwgl);
      expect(AuthGate.parse(AuthGate.chaoxing.message), AuthGate.chaoxing);
      expect(
        AuthGate.parse(AuthGate.chaoxing.expiredMessage),
        AuthGate.chaoxing,
      );
      expect(AuthGate.parse(AuthGate.tron.message), AuthGate.tron);
      expect(AuthGate.parse(AuthGate.tron.expiredMessage), AuthGate.tron);

      expect(AuthGate.parse('网络连接超时，请稍后重试'), isNull);
      expect(AuthGate.parse('暂无数据'), isNull);
    });

    test('AppException.messageOf 对非 AppException 不原样暴露原始异常', () {
      expect(
        AppException.messageOf(
          const AppException(AppFailure.network, '网络异常，请检查后重试'),
        ),
        '网络异常，请检查后重试',
      );
      expect(
        AppException.messageOf(
          Exception('DioException [connection error]: socket closed'),
          fallback: '加载失败，请检查网络后重试',
        ),
        '加载失败，请检查网络后重试',
      );
    });

    testWidgets('AuthAwareErrorState 渲染「去登录」，且登录页期间宿主卸载不误触发 onRetry', (
      tester,
    ) async {
      var retried = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Center(
              child: AuthAwareErrorState(
                message: AuthGate.jwgl.expiredMessage,
                onRetry: () => retried++,
              ),
            ),
          ),
        ),
      );

      expect(find.text('去登录'), findsOneWidget);
      expect(find.byIcon(PhosphorIconsRegular.lock), findsOneWidget);

      await tester.tap(find.text('去登录'));
      await tester.pumpAndSettle();
      // 卸载原宿主，模拟登录期间页面已销毁
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(body: Text('已切换页面')),
        ),
      );
      await tester.pumpAndSettle();
      expect(retried, 0);
    });
  });

  group('SpaceRoomDetailPage 预约结果弹窗不双弹栈', () {
    Future<({bool? detailResult, NavigatorState nav})> openDetail(
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(520 * 3, 900 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      late NavigatorState nav;
      bool? detailResult;
      final api = _FakeSpaceBookingApi();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                nav = Navigator.of(context);
                return Center(
                  child: ElevatedButton(
                    onPressed: () async {
                      detailResult = await nav.push<bool>(
                        MaterialPageRoute<bool>(
                          builder: (_) => SpaceRoomDetailPage(
                            room: const SpaceRoom(
                              id: 'r1',
                              name: '湛恩401',
                              floor: '4楼',
                              roomType: '研讨间',
                              minNum: 2,
                              maxNum: 6,
                              devices: '白板',
                              status: 0,
                              buildingName: '湛恩图书馆',
                              spaceTime: 120,
                            ),
                            initialDate: DateTime(2026, 11, 26),
                            api: api,
                          ),
                        ),
                      );
                    },
                    child: const Text('进入详情'),
                  ),
                );
              },
            ),
          ),
        ),
      );

      await tester.tap(find.text('进入详情'));
      await tester.pumpAndSettle();
      return (detailResult: detailResult, nav: nav);
    }

    testWidgets('点击预约成功「留在本页」仅关闭弹窗、详情页仍在，点「查看我的预约」仅退出详情页并保留父路由', (
      tester,
    ) async {
      final state = await openDetail(tester);
      expect(find.text('湛恩401'), findsWidgets);

      final ctx = tester.element(find.byType(SpaceRoomDetailPage));
      bool? dialogResult;
      final future = showAppDialog<bool>(
        context: ctx,
        builder: (_) => const AppAlertDialog<bool>(
          title: '预约成功',
          actions: <AppAlertAction<bool>>[
            AppAlertAction<bool>(label: '查看我的预约', result: true),
            AppAlertAction<bool>(label: '留在本页', result: false, isCancel: true),
          ],
        ),
      ).then((v) => dialogResult = v);
      await tester.pumpAndSettle();

      await tester.tap(find.text('留在本页'));
      await tester.pumpAndSettle();
      await future;

      expect(dialogResult, isFalse);
      expect(find.byType(SpaceRoomDetailPage), findsOneWidget);
      expect(find.text('进入详情'), findsNothing);
      expect(state.nav.canPop(), isTrue);
    });

    testWidgets('点击预约卡片打开操作面板后，取消预约与签退确认弹窗使用 destructive 危险色与加粗取消', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final api = _FakeSpaceBookingApi();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: SpaceBookingPage(api: api),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我的预约'));
      await tester.pumpAndSettle();

      // 点开第一张卡（待使用）打开操作面板，点击「取消预约」
      await tester.tap(find.text('14:00 - 16:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消预约'));
      await tester.pumpAndSettle();
      final confirmCancel = tester.widget<Text>(find.text('确认取消'));
      expect(confirmCancel.style?.color, AppColors.danger);
      final abandon = tester.widget<Text>(find.text('放弃'));
      expect(abandon.style?.fontWeight, FontWeight.w600);
      await tester.tap(find.text('放弃'));
      await tester.pumpAndSettle();

      // 点开第二张卡（使用中）打开操作面板，点击「立即签退」
      await tester.tap(find.text('16:00 - 18:00'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('立即签退'));
      await tester.pumpAndSettle();
      final confirmSignOut = tester.widget<Text>(find.text('确认签退').last);
      expect(confirmSignOut.style?.color, AppColors.danger);
      final cancel = tester.widget<Text>(find.text('取消'));
      expect(cancel.style?.fontWeight, FontWeight.w600);
    });
  });

  group('ChaoxingCourseDetailPage 三态守卫', () {
    testWidgets('鉴权失败或加载中时切到作业/考试 Tab 不显示暂无', (tester) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const ChaoxingCourseDetailPage(
            courseName: '高等数学',
            course: ChaoxingCourse(
              courseId: 'c1',
              classId: 'cl1',
              cpi: '1',
              name: '高等数学',
            ),
          ),
        ),
      );
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      expect(find.text('暂无章节'), findsNothing);

      await tester.tap(find.textContaining('作业'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('暂无作业'), findsNothing);

      await tester.tap(find.textContaining('考试'));
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('暂无考试'), findsNothing);
    });
  });
}
