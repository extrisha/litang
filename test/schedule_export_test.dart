import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/calendar/academic_calendar.dart';
import 'package:project_usst/data/calendar/schedule_export.dart';
import 'package:project_usst/data/chaoxing/chaoxing_client.dart';
import 'package:project_usst/data/lms/todo_api.dart';
import 'package:project_usst/data/models.dart';

void main() {
  final term = AcademicTerm(
    id: '2026-2027-1',
    label: '2026-2027 第1学期',
    week1Monday: DateTime(2026, 9, 7),
    totalWeeks: 18,
    weekTypes: const <CalendarWeekType>[],
  );

  test('buildScheduleExportBundle 精确展开课程、考试与未完成作业 DDL', () {
    final now = DateTime(2026, 10, 10, 10, 0);
    final courses = <Course>[
      const Course(
        name: '高等数学',
        day: 0, // 周一
        start: 0, // 第1节 08:00
        span: 2, // 第1-2节 08:00-09:25
        room: '一教201',
        teacher: '张老师',
        weeks: <int>[1, 3],
        weeksText: '1,3周',
      ),
    ];
    final exams = <LmsExam>[
      const LmsExam(
        courseName: '高等数学',
        examName: '期末考试',
        termLabel: '2026-2027 第1学期',
        timeText: '2027-01-12(08:30-10:30)',
        location: '一教105',
        teacher: '张老师',
        seatNumber: '12',
      ),
      const LmsExam(
        courseName: '体育',
        examName: '考查',
        termLabel: '2026-2027 第1学期',
        timeText: '未放开不可查',
        location: '',
        teacher: '',
      ),
      const LmsExam(
        courseName: '大学英语',
        examName: '口试',
        termLabel: '2026-2027 第1学期',
        timeText: '2027-01-15',
        location: '外语楼301',
        teacher: '李老师',
      ),
    ];
    final tronTodos = <LmsTodo>[
      LmsTodo(
        id: 101,
        courseId: 1,
        title: '第五章习题',
        courseName: '高等数学',
        type: 'homework',
        deadline: DateTime(2026, 10, 15, 23, 59),
      ),
      // 已提交应被过滤
      LmsTodo(
        id: 102,
        courseId: 1,
        title: '第四章习题',
        courseName: '高等数学',
        type: 'homework',
        deadline: DateTime(2026, 10, 16, 23, 59),
      ),
      // 已过期应被过滤
      LmsTodo(
        id: 103,
        courseId: 1,
        title: '第三章习题',
        courseName: '高等数学',
        type: 'homework',
        deadline: DateTime(2026, 10, 1, 23, 59),
      ),
    ];
    final cxWorks = <ChaoxingWork>[
      ChaoxingWork(
        workId: 'w_201',
        title: '实验报告一',
        courseName: '大学物理',
        statusText: '未交',
        deadline: '',
        expired: false,
        taskUrl: 'https://mooc1.chaoxing.com/secret?enc=abc',
        deadlineAt: DateTime(2026, 10, 18, 22, 0),
      ),
      ChaoxingWork(
        workId: 'w_202',
        title: '已提交报告',
        courseName: '大学物理',
        statusText: '已交',
        deadline: '',
        expired: false,
        taskUrl: 'https://mooc1.chaoxing.com/secret?enc=def',
        deadlineAt: DateTime(2026, 10, 19, 22, 0),
      ),
    ];

    final bundle = buildScheduleExportBundle(
      termId: term.id,
      termLabel: term.label,
      term: term,
      courses: courses,
      exams: exams,
      tronTodos: tronTodos,
      submittedTronTodoIds: const <int>{102},
      chaoxingWorks: cxWorks,
      now: now,
    );

    expect(bundle.courseCount, 1);
    expect(bundle.examCount, 2);
    expect(bundle.deadlineCount, 2);
    // 1 条隔周重复课（1,3周 -> INTERVAL=2;COUNT=2）+ 2 考试 + 2 未完成待办 = 5 条
    expect(bundle.events.length, 5);

    final courseEvents = bundle.events
        .where((e) => e.kind == ExportEventKind.course)
        .toList();
    expect(courseEvents.length, 1);
    expect(courseEvents[0].start, DateTime(2026, 9, 7, 8, 0));
    expect(courseEvents[0].end, DateTime(2026, 9, 7, 9, 25));
    expect(courseEvents[0].rrule, 'FREQ=WEEKLY;INTERVAL=2;COUNT=2');
    expect(courseEvents[0].location, '一教201');
    expect(courseEvents[0].reminderMinutes, const <int>[15]);

    final examEvents = bundle.events
        .where((e) => e.kind == ExportEventKind.exam)
        .toList();
    expect(examEvents[0].title, '[考试] 高等数学');
    expect(examEvents[0].start, DateTime(2027, 1, 12, 8, 30));
    expect(examEvents[0].end, DateTime(2027, 1, 12, 10, 30));
    expect(examEvents[0].location, '一教105 · 12号座');
    expect(examEvents[0].allDay, isFalse);
    expect(examEvents[1].title, '[考试] 大学英语');
    expect(examEvents[1].allDay, isTrue);

    final ddlEvents = bundle.events
        .where((e) => e.kind == ExportEventKind.deadline)
        .toList();
    expect(ddlEvents.length, 2);
    expect(ddlEvents[0].title, '[DDL] 高等数学 · 第五章习题');
    expect(ddlEvents[0].start, DateTime(2026, 10, 15, 23, 29));
    expect(ddlEvents[0].end, DateTime(2026, 10, 15, 23, 59));
    expect(ddlEvents[1].title, '[DDL] 大学物理 · 实验报告一');
    // 学习通 taskUrl 含敏感 enc 参数，绝不能泄漏到日程描述或插件 JSON
    expect(ddlEvents[1].description, isNot(contains('enc=')));
    expect(ddlEvents[1].toPluginJson().toString(), isNot(contains('enc=')));

    // 同一输入两次构建 contentHash 与 UID 严格确定
    final bundle2 = buildScheduleExportBundle(
      termId: term.id,
      termLabel: term.label,
      term: term,
      courses: courses,
      exams: exams,
      tronTodos: tronTodos,
      submittedTronTodoIds: const <int>{102},
      chaoxingWorks: cxWorks,
      now: now,
    );
    expect(bundle2.contentHash, bundle.contentHash);
    expect(
      bundle2.events.map((e) => e.uid).toList(),
      bundle.events.map((e) => e.uid).toList(),
    );
  });

  test('IcsGenerator 输出合规 RFC 5545（CRLF、转义、VTIMEZONE、75 字节 UTF-8 折行）', () {
    final longTitle =
        '超长中文课程名称测试，含逗号,分号;反斜杠\\与多字节汉字用于验证RFC5545按75字节安全折行不会劈裂UTF8字符';
    final bundle = ScheduleExportBundle(
      termId: '2026-2027-1',
      termLabel: '2026-2027 第1学期',
      generatedAt: DateTime.utc(2026, 10, 10, 2, 0, 0),
      courseCount: 1,
      examCount: 1,
      deadlineCount: 0,
      events: <ScheduleExportEvent>[
        ScheduleExportEvent(
          uid: 'litang-test-1@litang.local',
          kind: ExportEventKind.course,
          title: longTitle,
          start: DateTime(2026, 9, 7, 8, 0),
          end: DateTime(2026, 9, 7, 9, 25),
          location: '一教,201;北楼',
          description: '第一行\n第二行\\说明',
          reminderMinutes: const <int>[15, 1440],
          rrule: 'FREQ=WEEKLY;COUNT=16',
        ),
        ScheduleExportEvent(
          uid: 'litang-test-2@litang.local',
          kind: ExportEventKind.exam,
          title: '[考试] 英语口试',
          start: DateTime(2027, 1, 15),
          end: DateTime(2027, 1, 16),
          allDay: true,
          reminderMinutes: const <int>[1440],
        ),
      ],
    );

    final ics = IcsGenerator.generate(bundle);
    expect(ics.endsWith('\r\n'), isTrue);
    expect(ics, contains('BEGIN:VCALENDAR\r\n'));
    expect(ics, contains('BEGIN:VTIMEZONE\r\nTZID:Asia/Shanghai\r\n'));
    expect(ics, contains('DTSTART;TZID=Asia/Shanghai:20260907T080000\r\n'));
    expect(ics, contains('RRULE:FREQ=WEEKLY;COUNT=16\r\n'));
    expect(ics, contains('DTSTART;VALUE=DATE:20270115\r\n'));
    expect(ics, contains('DTEND;VALUE=DATE:20270116\r\n'));
    expect(ics, contains('TRIGGER:-PT15M\r\n'));
    expect(ics, contains('TRIGGER:-P1D\r\n'));
    expect(ics, contains(r'LOCATION:一教\,201\;北楼'));
    expect(ics, contains(r'DESCRIPTION:第一行\n第二行\\说明'));

    // 验证每一行字节数 <= 75 且全部能无损 UTF-8 解码
    final rawLines = ics.split('\r\n');
    for (final line in rawLines) {
      final bytes = utf8.encode(line);
      expect(
        bytes.length,
        lessThanOrEqualTo(75),
        reason: 'ICS 行超出 75 字节: $line',
      );
      expect(utf8.decode(bytes), line);
    }

    // 展开折行后应完整还原转义后的标题
    final unfolded = ics.replaceAll('\r\n ', '');
    expect(unfolded, contains('SUMMARY:${IcsGenerator.escapeText(longTitle)}'));
  });

  test('compressCourseWeeks 正确合并连续周、隔周与分段跳跃周', () {
    final continuous = compressCourseWeeks(<int>[1, 2, 3, 4, 5, 6, 7, 8]);
    expect(continuous.length, 1);
    expect(continuous.first.rrule, 'FREQ=WEEKLY;COUNT=8');

    final oddWeeks = compressCourseWeeks(<int>[1, 3, 5, 7, 9]);
    expect(oddWeeks.length, 1);
    expect(oddWeeks.first.rrule, 'FREQ=WEEKLY;INTERVAL=2;COUNT=5');

    final split = compressCourseWeeks(<int>[1, 2, 3, 6, 7, 8, 12]);
    expect(split.length, 3);
    expect(split[0].startWeek, 1);
    expect(split[0].rrule, 'FREQ=WEEKLY;COUNT=3');
    expect(split[1].startWeek, 6);
    expect(split[1].rrule, 'FREQ=WEEKLY;COUNT=3');
    expect(split[2].startWeek, 12);
    expect(split[2].rrule, isNull);
  });

  test('按大类切分子包、自定义提醒与跟随日历默认均正确生效，且提醒变更不影响源内容哈希', () {
    final now = DateTime(2026, 10, 10, 10, 0);
    final courses = <Course>[
      const Course(
        name: '高等数学',
        day: 0,
        start: 0,
        span: 2,
        room: '一教201',
        teacher: '张老师',
        weeks: <int>[1, 2],
        weeksText: '1-2周',
      ),
    ];
    final tronTodos = <LmsTodo>[
      LmsTodo(
        id: 501,
        courseId: 1,
        title: '课后作业',
        courseName: '高等数学',
        type: 'homework',
        deadline: DateTime(2026, 10, 15, 23, 59),
      ),
    ];

    final defaultBundle = buildScheduleExportBundle(
      termId: term.id,
      termLabel: term.label,
      term: term,
      courses: courses,
      tronTodos: tronTodos,
      now: now,
    );

    final customReminders = ScheduleReminderPrefs(
      course: const EventReminderConfig(minutes: <int>[30]),
      exam: const EventReminderConfig(useCalendarDefault: true),
      deadline: const EventReminderConfig(useCalendarDefault: true),
    );
    final customBundle = buildScheduleExportBundle(
      termId: term.id,
      termLabel: term.label,
      term: term,
      courses: courses,
      tronTodos: tronTodos,
      reminders: customReminders,
      now: now,
    );

    // 提醒配置变更不改变源内容哈希，避免触发静默重同步
    expect(customBundle.contentHash, defaultBundle.contentHash);

    final academic = customBundle.forGroup(ScheduleExportGroup.academic);
    final deadline = customBundle.forGroup(ScheduleExportGroup.deadline);
    expect(academic.courseCount, 1);
    expect(academic.deadlineCount, 0);
    expect(academic.events.length, 1);
    expect(academic.events.first.effectiveReminderMinutes, const <int>[30]);
    expect(
      academic.events.first.syncMarker,
      startsWith('[理堂同步·课表 #'),
    );

    expect(deadline.courseCount, 0);
    expect(deadline.deadlineCount, 1);
    expect(deadline.events.length, 1);
    expect(deadline.events.first.useCalendarDefaultReminder, isTrue);
    expect(deadline.events.first.effectiveReminderMinutes, isEmpty);
    expect(
      deadline.events.first.syncMarker,
      startsWith('[理堂同步·DDL #'),
    );

    // 跟随日历默认时 .ics 不写入 VALARM
    final deadlineIcs = IcsGenerator.generate(
      deadline,
      calendarName: '理堂作业 DDL · ${term.label}',
    );
    expect(deadlineIcs, isNot(contains('BEGIN:VALARM')));
    expect(deadlineIcs, contains('X-WR-CALNAME:理堂作业 DDL'));

    final academicIcs = IcsGenerator.generate(academic);
    expect(academicIcs, contains('TRIGGER:-PT30M\r\n'));
  });
}
