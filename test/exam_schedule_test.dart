import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/auth/jwgl_auth.dart';
import 'package:project_usst/data/auth/session_store.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/jwc/exam_repository.dart';
import 'package:project_usst/data/jwc/exam_schedule.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/services/reminder_service.dart';

class _ReauthClient extends CasClient {
  _ReauthClient({required this.failWithAuth});

  final bool failWithAuth;
  int calls = 0;

  @override
  String? get studentId => '2500010001';

  @override
  Future<Response<String>> getJson(Uri uri, {Map<String, String>? data}) async {
    calls++;
    if (failWithAuth) {
      return Response<String>(
        requestOptions: RequestOptions(path: uri.toString()),
        statusCode: 200,
        data: '<html>login</html>',
      );
    }
    return Response<String>(
      requestOptions: RequestOptions(path: uri.toString()),
      statusCode: 200,
      data: '{"items":[{"kcmc":"编译原理","kssj":"2027-01-12(08:30-10:30)","cdmc":"一教101"}]}',
    );
  }
}

class _FakeAuth extends JwglAuth {
  _FakeAuth(this._initialClient) : super.forTesting(SessionStore());

  CasClient? _initialClient;
  int reauthCalls = 0;
  final _ReauthClient renewedClient = _ReauthClient(failWithAuth: false);

  @override
  CasClient? get client => _initialClient;

  @override
  String get savedUsername => '2500010001';

  @override
  Future<bool> reauthenticate({bool forcePassword = false}) async {
    reauthCalls++;
    _initialClient = renewedClient;
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mapExamsToSchedule', () {
    // 2026-2027-1 第 1 周周一为 2026-09-07
    final week1Monday = DateTime(2026, 9, 7);

    test('正确映射周次、星期与 13 节作息区间', () {
      // 第 19 周周一 = 2026-09-07 + 18*7 = 2027-01-11
      // 第 19 周周二 = 2027-01-12
      // 第 19 周周六 = 2027-01-16
      final exams = <LmsExam>[
        const LmsExam(
          courseName: '高等数学',
          examName: '期末考试',
          termLabel: '2026-2027 第1学期',
          timeText: '2027-01-11(08:30-10:30)',
          location: '一教101',
          teacher: '张老师',
        ),
        const LmsExam(
          courseName: '大学物理',
          examName: '期末考试',
          termLabel: '2026-2027 第1学期',
          timeText: '2027-01-12 13:30~15:30',
          location: '二教202',
          teacher: '李老师',
        ),
        const LmsExam(
          courseName: '工程制图',
          examName: '期末考试',
          termLabel: '2026-2027 第1学期',
          timeText: '2027-01-16(18:30-20:30)',
          location: '三教303',
          teacher: '王老师',
        ),
        const LmsExam(
          courseName: '无时刻考试',
          examName: '期末考试',
          termLabel: '2026-2027 第1学期',
          timeText: '2027-01-15',
          location: '四教404',
          teacher: '赵老师',
        ),
      ];

      final mapped = mapExamsToSchedule(exams, week1Monday: week1Monday);
      expect(mapped.length, 3);

      // 08:30-10:30 -> 第 1~3 节（0-based start=0, span=3）
      expect(mapped[0].exam.courseName, '高等数学');
      expect(mapped[0].week, 19);
      expect(mapped[0].day, 0);
      expect(mapped[0].start, 0);
      expect(mapped[0].span, 3);
      expect(mapped[0].startMinute, 8 * 60 + 30);
      expect(mapped[0].endMinute, 10 * 60 + 30);
      expect(mapped[0].durationMinutes, 120);
      expect(mapped[0].clockRange, '08:30-10:30');

      // 13:30-15:30 -> 第 6~9 节（13:00-13:40 .. 15:30-16:10 边界 endMin==pStart 不重叠，所以 6~8 节：start=5, span=3）
      expect(mapped[1].exam.courseName, '大学物理');
      expect(mapped[1].week, 19);
      expect(mapped[1].day, 1);
      expect(mapped[1].start, 5);
      expect(mapped[1].span, 3);
      expect(mapped[1].startMinute, 13 * 60 + 30);
      expect(mapped[1].endMinute, 15 * 60 + 30);

      // 周六 18:30-20:30 -> 第 11~13 节（start=10, span=3）
      expect(mapped[2].exam.courseName, '工程制图');
      expect(mapped[2].week, 19);
      expect(mapped[2].day, 5);
      expect(mapped[2].start, 10);
      expect(mapped[2].span, 3);
      expect(mapped[2].startMinute, 18 * 60 + 30);
      expect(mapped[2].endMinute, 20 * 60 + 30);
    });

    test('支持整点/半点/非2小时及仅单时刻默认2小时', () {
      final exams = <LmsExam>[
        const LmsExam(
          courseName: '离散数学',
          examName: '期末',
          termLabel: '',
          timeText: '2027-01-11(09:00-10:30)',
          location: '一教101',
          teacher: '',
        ),
        const LmsExam(
          courseName: '信号与系统',
          examName: '期末',
          termLabel: '',
          timeText: '2027-01-11(15:30-18:00)',
          location: '二教202',
          teacher: '',
        ),
        const LmsExam(
          courseName: '数据库',
          examName: '期末',
          termLabel: '',
          timeText: '2027-01-12 09:00',
          location: '三教303',
          teacher: '',
        ),
      ];
      final mapped = mapExamsToSchedule(exams, week1Monday: week1Monday);
      expect(mapped.length, 3);
      expect(mapped[0].durationMinutes, 90);
      expect(mapped[1].durationMinutes, 150);
      expect(mapped[2].startMinute, 9 * 60);
      expect(mapped[2].endMinute, 11 * 60);
      expect(mapped[2].durationMinutes, 120);
    });

    test('ExamTimeAxis 自适应范围、半点刻度与午晚分隔线', () {
      ScheduledExam makeExam(
        int sh,
        int sm,
        int eh,
        int em, {
        int day = 0,
      }) => ScheduledExam(
        exam: LmsExam(
          courseName: '考试$sh:$sm',
          examName: '期末',
          termLabel: '',
          timeText: '',
          location: '一教101',
          teacher: '',
        ),
        week: 19,
        day: day,
        start: 0,
        span: 2,
        clockRange:
            '${ExamTimeAxis.formatMinute(sh * 60 + sm)}-${ExamTimeAxis.formatMinute(eh * 60 + em)}',
        exactDate: DateTime(2027, 1, 11),
        startMinute: sh * 60 + sm,
        endMinute: eh * 60 + em,
      );

      // 典型全天：09:00-11:00 + 15:30-17:30 -> 08:00~18:00
      final fullDay = ExamTimeAxis.fromExams(<ScheduledExam>[
        makeExam(9, 0, 11, 0),
        makeExam(15, 30, 17, 30, day: 1),
      ]);
      expect(fullDay.startMinute, 8 * 60);
      expect(fullDay.endMinute, 18 * 60);
      expect(fullDay.hourCount, 10);
      expect(fullDay.accentHalfHourTicks, <int>[15 * 60 + 30, 17 * 60 + 30]);
      expect(fullDay.sessionDividers, <int>[12 * 60]);

      // 早考+晚考：08:30-10:30 + 18:30-20:30 -> 08:00~21:00
      final earlyLate = ExamTimeAxis.fromExams(<ScheduledExam>[
        makeExam(8, 30, 10, 30),
        makeExam(18, 30, 20, 30, day: 5),
      ]);
      expect(earlyLate.startMinute, 8 * 60);
      expect(earlyLate.endMinute, 21 * 60);
      expect(earlyLate.sessionDividers, <int>[12 * 60, 18 * 60]);

      // 仅下午+晚上：15:30-17:30 + 18:30-20:30 -> 裁剪上午空白，跨度 >= 8h
      final pmOnly = ExamTimeAxis.fromExams(<ScheduledExam>[
        makeExam(15, 30, 17, 30),
        makeExam(18, 30, 20, 30, day: 1),
      ]);
      expect(pmOnly.startMinute, 14 * 60);
      expect(pmOnly.endMinute, 22 * 60);
      expect(
        pmOnly.endMinute - pmOnly.startMinute,
        greaterThanOrEqualTo(8 * 60),
      );

      // 仅上午单场：09:00-11:00 -> 最小跨度补齐 08:00~16:00
      final amOnly = ExamTimeAxis.fromExams(<ScheduledExam>[
        makeExam(9, 0, 11, 0),
      ]);
      expect(amOnly.startMinute, 8 * 60);
      expect(amOnly.endMinute, 16 * 60);

      // 极早与极晚不裁切
      final extreme = ExamTimeAxis.fromExams(<ScheduledExam>[
        makeExam(7, 30, 9, 30),
        makeExam(19, 0, 21, 30, day: 1),
      ]);
      expect(extreme.startMinute, 7 * 60);
      expect(extreme.endMinute, 22 * 60);
    });

    test('periodOffsetForMinute 与 examPeriodSpan 精确插值及保底', () {
      expect(periodOffsetForMinute(8 * 60), 0.0);
      expect(periodOffsetForMinute(8 * 60 + 20), closeTo(0.5, 1e-6));
      // 大课间 09:25~09:45 对齐到第 3 节起始（offset=2.0）
      expect(periodOffsetForMinute(9 * 60 + 35), 2.0);
      // 午休 11:55~13:00 对齐到第 6 节起始（offset=5.0）
      expect(periodOffsetForMinute(12 * 60 + 30), 5.0);
      expect(periodOffsetForMinute(20 * 60 + 10), 13.0);

      // 全落午休：span 保底 1.0
      final lunch = examPeriodSpan(12 * 60 + 5, 12 * 60 + 50);
      expect(lunch.span, 1.0);
      expect(lunch.startOffset, 5.0);

      // 09:00-11:00 跨第 2 节中后段到第 4 节中后段
      final morning = examPeriodSpan(9 * 60, 11 * 60);
      expect(morning.startOffset, greaterThan(1.0));
      expect(morning.startOffset, lessThan(2.0));
      expect(morning.span, greaterThan(2.0));
      expect(morning.span, lessThan(3.0));
    });

    test('layoutExamLanes 正确处理无重叠、两场重叠与三场链式重叠', () {
      ScheduledExam makeExam(String name, int sh, int sm, int eh, int em) =>
          ScheduledExam(
            exam: LmsExam(
              courseName: name,
              examName: '期末',
              termLabel: '',
              timeText: '',
              location: '',
              teacher: '',
            ),
            week: 19,
            day: 0,
            start: 0,
            span: 2,
            clockRange: '',
            exactDate: DateTime(2027, 1, 11),
            startMinute: sh * 60 + sm,
            endMinute: eh * 60 + em,
          );

      // 无重叠：各自占满整列
      final nonOverlap = layoutExamLanes(<ScheduledExam>[
        makeExam('A', 9, 0, 11, 0),
        makeExam('B', 11, 0, 13, 0),
      ]);
      expect(nonOverlap.every((p) => p.laneCount == 1 && p.lane == 0), isTrue);

      // 三场：A(9-11), B(10-12), C(11-13) -> 可复用 2 列
      final chain = layoutExamLanes(<ScheduledExam>[
        makeExam('A', 9, 0, 11, 0),
        makeExam('B', 10, 0, 12, 0),
        makeExam('C', 11, 0, 13, 0),
      ]);
      final byName = {for (final p in chain) p.exam.exam.courseName: p};
      expect(byName['A']!.laneCount, 2);
      expect(byName['B']!.laneCount, 2);
      expect(byName['C']!.laneCount, 2);
      expect(byName['A']!.lane, 0);
      expect(byName['B']!.lane, 1);
      expect(byName['C']!.lane, 0);

      // 三场同时重叠：3 列
      final triple = layoutExamLanes(<ScheduledExam>[
        makeExam('A', 9, 0, 11, 0),
        makeExam('B', 9, 30, 11, 30),
        makeExam('C', 10, 0, 12, 0),
      ]);
      expect(triple.every((p) => p.laneCount == 3), isTrue);
      expect(triple.map((p) => p.lane).toSet(), <int>{0, 1, 2});
    });

    test('超出 maxWeek 或早于 week1Monday 的考试会被跳过', () {
      final exams = <LmsExam>[
        const LmsExam(
          courseName: '上学期考试',
          examName: '期末',
          termLabel: '',
          timeText: '2026-06-20(08:30-10:30)',
          location: '一教101',
          teacher: '',
        ),
        const LmsExam(
          courseName: '超周考试',
          examName: '期末',
          termLabel: '',
          timeText: '2027-06-20(08:30-10:30)',
          location: '一教101',
          teacher: '',
        ),
      ];
      expect(mapExamsToSchedule(exams, week1Monday: week1Monday), isEmpty);
    });
  });

  group('examCountdownOf', () {
    const sample = LmsExam(
      courseName: '数据结构',
      examName: '期末考试',
      termLabel: '',
      timeText: '2027-01-12(09:00-11:00)',
      location: '一教101',
      teacher: '',
    );

    test('进行中 / 今天 / 明天 / 几天后 / 已结束 / 待公布状态准确', () {
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 12, 9, 30)).urgency,
        ExamUrgency.ongoing,
      );
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 12, 8, 20)).label,
        '40分钟后',
      );
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 12, 6, 0)).label,
        '今天 · 3小时后',
      );
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 11, 20, 0)).urgency,
        ExamUrgency.tomorrow,
      );
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 9, 9, 0)).label,
        '3 天后',
      );
      expect(
        examCountdownOf(sample, now: DateTime(2027, 1, 12, 11, 1)).urgency,
        ExamUrgency.finished,
      );
      expect(
        examCountdownOf(
          const LmsExam(
            courseName: '英语',
            examName: '期末',
            termLabel: '',
            timeText: '未放开不可查',
            location: '',
            teacher: '',
          ),
        ).urgency,
        ExamUrgency.pending,
      );
    });
  });

  group('ExamRepository & ReminderService', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('exam_repo_test_');
      CacheStore.directoryOverride = () async => temp;
      ReminderService.directoryOverride = () async => temp;
      ReminderService.instance.resetForTesting();
      ReminderService.directoryOverride = () async => temp;
    });

    tearDown(() async {
      CacheStore.directoryOverride = null;
      ReminderService.instance.resetForTesting();
      if (await temp.exists()) {
        await temp.delete(recursive: true);
      }
    });

    test('ExamRepository 并发去重并在会话失效时自动续期重试', () async {
      final expiredClient = _ReauthClient(failWithAuth: true);
      final auth = _FakeAuth(expiredClient);
      var changeEvents = 0;
      void listener() => changeEvents++;
      ExamRepository.changes.addListener(listener);
      addTearDown(() => ExamRepository.changes.removeListener(listener));

      final results = await Future.wait<List<LmsExam>>(<Future<List<LmsExam>>>[
        ExamRepository.refresh(
          expiredClient,
          termId: '2026-2027-1',
          auth: auth,
          syncReminders: false,
        ),
        ExamRepository.refresh(
          expiredClient,
          termId: '2026-2027-1',
          auth: auth,
          syncReminders: false,
        ),
      ]);

      expect(expiredClient.calls, 1);
      expect(auth.reauthCalls, 1);
      expect(auth.renewedClient.calls, 1);
      expect(results[0].single.courseName, '编译原理');
      expect(results[1].single.courseName, '编译原理');
      expect(changeEvents, 1);
    });

    test('ReminderService.examKey 稳定且开关状态可保存并随 clearAll 清除', () async {
      const exam = LmsExam(
        courseName: '计算机网络',
        examName: '期末考试',
        termLabel: '2026-2027 第1学期',
        timeText: '2027-01-14(08:30-10:30)',
        location: '一教202',
        teacher: '陈老师',
      );
      final key = ReminderService.examKey(exam);
      expect(key.startsWith('exam:'), isTrue);
      expect(ReminderService.examKey(exam), key);

      expect(await ReminderService.instance.isReminderEnabled(key), isTrue);
      await ReminderService.instance.setReminderEnabled(key, false);
      expect(await ReminderService.instance.isReminderEnabled(key), isFalse);

      await ReminderService.instance.clearAll();
      expect(await ReminderService.instance.isReminderEnabled(key), isTrue);
    });
  });
}
