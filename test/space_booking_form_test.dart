import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/app_theme.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/data/jwc/space_booking_rules.dart';
import 'package:project_usst/pages/space/space_booking_form_page.dart';
import 'package:project_usst/widgets/app_routes.dart';

SpaceRoom _room() => const SpaceRoom(
  id: 'room-1',
  name: '军工路 334 号 201',
  floor: '2',
  roomType: '研讨间',
  minNum: 2,
  maxNum: 6,
  devices: '投影',
  status: 0,
  buildingName: '334号',
  openStartTime: '08:00',
  openEndTime: '22:00',
  reservationMinTime: 60,
  reservationMaxTime: 240,
);

SpacePurpose _purpose({int minNum = 2, int maxTime = 120}) => SpacePurpose(
  id: 7,
  label: '小组研讨',
  minNum: minNum,
  maxTime: maxTime,
  verify: 0,
  remark: '',
);

class _FakeApi extends SpaceBookingApi {
  _FakeApi() {
    userId = '2024001';
    realName = '张三';
    userProfile = const SpaceUserProfile(
      userId: '2024001',
      realName: '张三',
      departmentName: '理学院',
      totalScore: 100,
    );
  }

  int submitCalls = 0;
  ReservationResult submitResult = const ReservationResult(
    success: true,
    message: 'ok',
  );
  Map<String, dynamic>? searchResult = <String, dynamic>{'realName': '李四'};

  @override
  Future<Map<String, dynamic>?> searchUser(String studentIdOrName) async =>
      searchResult;

  @override
  Future<ReservationResult> submitReservation({
    required String roomId,
    required String startTime,
    required String endTime,
    required int dictId,
    List<String> memberIds = const <String>[],
    String mobile = '',
    String remark = '',
    String filePath = '',
  }) async {
    submitCalls++;
    return submitResult;
  }
}

void main() {
  final now = DateTime.now();
  final date = DateTime(
    now.year,
    now.month,
    now.day,
  ).add(const Duration(days: 1));
  const selection = SpaceSlotSelection(startHour: 10, endHour: 12);

  Future<_FakeApi> open(
    WidgetTester tester, {
    SpaceBookingDraft? draft,
    List<SpacePurpose>? purposes,
    List<SpaceBookedSegment> bookedSegments = const <SpaceBookedSegment>[],
  }) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final api = _FakeApi();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SpaceBookingFormPage(
          room: _room(),
          date: date,
          selection: selection,
          purposes: purposes ?? <SpacePurpose>[_purpose()],
          draft: draft ?? SpaceBookingDraft(),
          bookedSegments: bookedSegments,
          timeSlices: const <SpaceTimeSlice>[],
          api: api,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return api;
  }

  testWidgets('顶部摘要显示房间 / 时段 / 用途，不出现额外控件', (tester) async {
    final draft = SpaceBookingDraft()..purpose = _purpose();
    await open(tester, draft: draft);

    expect(find.text('军工路 334 号 201'), findsOneWidget);
    expect(find.textContaining('10:00 - 12:00'), findsOneWidget);
    expect(find.textContaining('小组研讨'), findsOneWidget);
    expect(find.text('确认提交预约'), findsOneWidget);
    expect(find.text('修改'), findsNothing);
  });

  testWidgets('人数不够时提交：错误显示在提交按钮上方，且不会发出请求', (tester) async {
    final draft = SpaceBookingDraft()..purpose = _purpose(minNum: 2);
    final api = await open(tester, draft: draft);

    await tester.tap(find.text('确认提交预约'));
    await tester.pumpAndSettle();

    expect(find.textContaining('要求至少 2 人'), findsOneWidget);
    expect(api.submitCalls, 0, reason: '本地校验没过就不该打接口');
  });

  testWidgets('填过的草稿在页面重建后还在（返回改时段不丢输入）', (tester) async {
    final draft = SpaceBookingDraft()..purpose = _purpose(minNum: 2);
    draft.mobileCtrl.text = '13800138000';
    draft.remarkCtrl.text = '自习';
    draft.memberIds.add('2024002');
    draft.memberNames['2024002'] = '李四';

    await open(tester, draft: draft);
    expect(find.text('13800138000'), findsOneWidget);
    expect(find.text('自习'), findsOneWidget);
    expect(find.text('李四 (2024002)'), findsOneWidget);

    // 用同一份草稿重新打开（等价于"返回时段表再进来"）
    await open(tester, draft: draft);
    expect(find.text('13800138000'), findsOneWidget);
    expect(find.text('自习'), findsOneWidget);
    expect(find.text('李四 (2024002)'), findsOneWidget);
  });

  testWidgets('提交成功：返回 SpaceBookingSuccess，带上时段', (tester) async {
    tester.view.physicalSize = const Size(390 * 3, 844 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final draft = SpaceBookingDraft()..purpose = _purpose(minNum: 1);
    final api = _FakeApi();
    SpaceBookingResult? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<SpaceBookingResult>(
                    appRoute<SpaceBookingResult>(
                      (_) => SpaceBookingFormPage(
                        room: _room(),
                        date: date,
                        selection: selection,
                        purposes: <SpacePurpose>[_purpose(minNum: 1)],
                        draft: draft,
                        bookedSegments: const <SpaceBookedSegment>[],
                        timeSlices: const <SpaceTimeSlice>[],
                        api: api,
                      ),
                    ),
                  );
                },
                child: const Text('打开表单'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开表单'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('确认提交预约'));
    await tester.pumpAndSettle();

    expect(api.submitCalls, 1);
    expect(result, isA<SpaceBookingSuccess>());
    final success = result! as SpaceBookingSuccess;
    expect(success.startLabel, '10:00');
    expect(success.endLabel, '12:00');
    expect(success.unconfirmed, isFalse);
  });

  testWidgets('时段被占用时给出冲突提示，且不提交', (tester) async {
    final draft = SpaceBookingDraft()..purpose = _purpose(minNum: 1);
    final api = await open(
      tester,
      draft: draft,
      bookedSegments: const <SpaceBookedSegment>[
        SpaceBookedSegment(
          startTime: '10:30',
          endTime: '11:00',
          statusDesc: '已占用',
        ),
      ],
    );

    expect(find.textContaining('该时段刚刚被占用'), findsOneWidget);
    await tester.tap(find.text('确认提交预约'));
    await tester.pumpAndSettle();
    expect(api.submitCalls, 0);
  });
}
