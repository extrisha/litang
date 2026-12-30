import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../chaoxing/chaoxing_client.dart';
import '../jwc/jwgl_schedule.dart';
import '../lms/todo_api.dart';
import '../models.dart';
import 'academic_calendar.dart';

/// 导出日程的类别。
enum ExportEventKind {
  course('课程'),
  exam('考试'),
  deadline('作业DDL');

  const ExportEventKind(this.categoryLabel);

  final String categoryLabel;
}

/// 一条可导出到 `.ics`、系统日历或扩展插件的标准化日程事件。
class ScheduleExportEvent {
  const ScheduleExportEvent({
    required this.uid,
    required this.kind,
    required this.title,
    required this.start,
    required this.end,
    this.location = '',
    this.description = '',
    this.reminderMinutes = const <int>[],
    this.allDay = false,
    this.rrule,
  });

  /// 跨次导出的确定性唯一标识（用于 `.ics` 与系统日历幂等覆盖/更新）。
  final String uid;
  final ExportEventKind kind;
  final String title;
  final DateTime start;
  final DateTime end;
  final String location;
  final String description;

  /// 提前提醒分钟数列表（正整数，如 `15`、`60`、`1440`）。
  final List<int> reminderMinutes;
  final bool allDay;

  /// 可选 RFC 5545 重复规则（不含 `RRULE:` 前缀，如 `FREQ=WEEKLY;COUNT=16`）。
  final String? rrule;

  /// 提供给 Android `litang/calendar` 通道的数据结构。
  Map<String, dynamic> toChannelJson() => <String, dynamic>{
    'uid': uid,
    'kind': kind.name,
    'title': title,
    'startMillis': start.millisecondsSinceEpoch,
    'endMillis': end.millisecondsSinceEpoch,
    'location': location,
    'description': description,
    'reminderMinutes': reminderMinutes,
    'allDay': allDay,
    if (rrule != null && rrule!.isNotEmpty) 'rrule': rrule,
  };

  /// 提供给 `.ltplug` 扩展（Host API v10 `data.schedule`）的脱敏事件结构。
  Map<String, dynamic> toPluginJson() => <String, dynamic>{
    'uid': uid,
    'kind': kind.name,
    'title': title,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'location': location,
    'description': description,
    'reminderMinutes': reminderMinutes,
    'allDay': allDay,
    if (rrule != null && rrule!.isNotEmpty) 'rrule': rrule,
  };
}

/// 当前学期统一日程导出快照。
class ScheduleExportBundle {
  ScheduleExportBundle({
    required this.termId,
    required this.termLabel,
    required this.generatedAt,
    required this.events,
    required this.courseCount,
    required this.examCount,
    required this.deadlineCount,
    this.week1Monday,
    this.totalWeeks = 0,
  }) : contentHash = _computeContentHash(termId, events);

  final String termId;
  final String termLabel;
  final DateTime generatedAt;
  final List<ScheduleExportEvent> events;

  /// 原始课程条数（按课表排课条目计，非展开后的总课时数）。
  final int courseCount;
  final int examCount;
  final int deadlineCount;
  final DateTime? week1Monday;
  final int totalWeeks;

  /// 用于静默同步变更判定的确定性内容哈希。
  final String contentHash;

  bool get isEmpty => events.isEmpty;

  String get summaryLabel {
    final parts = <String>[
      if (courseCount > 0) '$courseCount 门课程',
      if (examCount > 0) '$examCount 场考试',
      if (deadlineCount > 0) '$deadlineCount 项待办',
    ];
    if (parts.isEmpty) return '暂无可导出的日程';
    return '${parts.join(' · ')}（共 ${events.length} 条日程）';
  }

  static String _computeContentHash(
    String termId,
    List<ScheduleExportEvent> events,
  ) {
    final buf = StringBuffer()..writeln(termId);
    for (final e in events) {
      buf
        ..write(e.uid)
        ..write('|')
        ..write(e.kind.name)
        ..write('|')
        ..write(e.title)
        ..write('|')
        ..write(e.start.millisecondsSinceEpoch)
        ..write('|')
        ..write(e.end.millisecondsSinceEpoch)
        ..write('|')
        ..write(e.allDay ? '1' : '0')
        ..write('|')
        ..write(e.location)
        ..write('|')
        ..write(e.description)
        ..write('|')
        ..write(e.rrule ?? '')
        ..write('|')
        ..writeln(e.reminderMinutes.join(','));
    }
    return sha256.convert(utf8.encode(buf.toString())).toString();
  }
}

/// 将当前学期课表、教务考试与未完成作业 DDL 统一汇总为标准导出日程集合。
ScheduleExportBundle buildScheduleExportBundle({
  required String termId,
  required String termLabel,
  AcademicTerm? term,
  List<Course> courses = const <Course>[],
  List<LmsExam> exams = const <LmsExam>[],
  List<LmsTodo> tronTodos = const <LmsTodo>[],
  Set<int> submittedTronTodoIds = const <int>{},
  List<ChaoxingWork> chaoxingWorks = const <ChaoxingWork>[],
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final safeTermId = termId.trim().isEmpty
      ? AcademicCalendar.fallbackTermId(current)
      : termId.trim();
  final safeTermLabel = termLabel.trim().isEmpty
      ? safeTermId
      : termLabel.trim();
  final events = <ScheduleExportEvent>[];
  final usedUids = <String>{};

  String reserveUid(String base) {
    if (usedUids.add(base)) return base;
    for (var i = 2; ; i++) {
      final candidate = base.replaceFirst('@', '-$i@');
      if (usedUids.add(candidate)) return candidate;
    }
  }

  // 1. 当前学期课程表按周展开
  var exportedCourseEntries = 0;
  if (term != null && courses.isNotEmpty) {
    final defaultWeeks = <int>[for (var w = 1; w <= term.totalWeeks; w++) w];
    final maxAllowedWeek = term.totalWeeks > 24 ? term.totalWeeks : 24;
    for (final course in courses) {
      final startMin = JwglSchedule.startMinuteOf(course.start);
      final endMin = JwglSchedule.endMinuteOf(course.start, course.span);
      if (startMin == null ||
          endMin == null ||
          course.day < 0 ||
          course.day > 6) {
        continue;
      }
      final rawWeeks = (course.weeks == null || course.weeks!.isEmpty)
          ? defaultWeeks
          : course.weeks!;
      final validWeeks =
          rawWeeks.where((w) => w >= 1 && w <= maxAllowedWeek).toSet().toList()
            ..sort();
      if (validWeeks.isEmpty) continue;

      exportedCourseEntries++;
      final teacher = (course.teacher ?? '').trim();
      final room = course.room.trim();
      final baseFingerprint = _shortHash(
        '$safeTermId|${course.name}|${course.day}|${course.start}|${course.span}|$room|$teacher',
      );
      final descLines = <String>[
        if (teacher.isNotEmpty) '授课教师：$teacher',
        if (course.weeksText.trim().isNotEmpty) '周次：${course.weeksText.trim()}',
        '节次：第${course.start + 1}-${course.start + course.span}节',
        if (course.courseCode.trim().isNotEmpty)
          '课程代码：${course.courseCode.trim()}',
      ];
      final description = descLines.join('\n');

      for (final seg in compressCourseWeeks(validWeeks)) {
        final date = DateTime(
          term.week1Monday.year,
          term.week1Monday.month,
          term.week1Monday.day + (seg.startWeek - 1) * 7 + course.day,
        );
        final start = DateTime(
          date.year,
          date.month,
          date.day,
          startMin ~/ 60,
          startMin % 60,
        );
        final end = DateTime(
          date.year,
          date.month,
          date.day,
          endMin ~/ 60,
          endMin % 60,
        );
        if (!end.isAfter(start)) continue;
        final rrule = seg.rrule;
        final segTag = seg.count <= 1
            ? 'w${seg.startWeek}'
            : 'r${seg.startWeek}i${seg.interval}c${seg.count}';
        events.add(
          ScheduleExportEvent(
            uid: reserveUid(
              'litang-course-$safeTermId-$baseFingerprint-$segTag@litang.local',
            ),
            kind: ExportEventKind.course,
            title: course.name.trim(),
            start: start,
            end: end,
            location: room,
            description: description,
            reminderMinutes: const <int>[15],
            rrule: rrule,
          ),
        );
      }
    }
  }

  // 2. 教务考试安排
  var exportedExams = 0;
  for (final exam in exams) {
    if (exam.timePending) continue;
    final parsed = LmsExam.parseTimeRange(exam.timeText);
    if (parsed == null) continue;
    exportedExams++;
    final start = parsed.start;
    final allDay = !parsed.hasClockTime;
    final DateTime end;
    if (allDay) {
      end = DateTime(start.year, start.month, start.day + 1);
    } else if (parsed.end != null && parsed.end!.isAfter(start)) {
      end = parsed.end!;
    } else {
      end = start.add(const Duration(hours: 2));
    }

    final place = exam.roomWithSeat;
    final descLines = <String>[
      if (exam.examName.trim().isNotEmpty &&
          exam.examName.trim() != exam.courseName.trim())
        '考试名称：${exam.examName.trim()}',
      if (exam.campus.trim().isNotEmpty) '校区：${exam.campus.trim()}',
      if (place.isNotEmpty) '考场座位：$place',
      if (exam.examMode.trim().isNotEmpty) '考试方式：${exam.examMode.trim()}',
      if (exam.teacher.trim().isNotEmpty) '教师：${exam.teacher.trim()}',
      '时间：${exam.timeText.trim()}',
    ];
    final hash = _shortHash(
      '$safeTermId|${exam.courseName}|${exam.examName}|${exam.timeText}|${exam.room}|${exam.seatNumber}',
    );
    events.add(
      ScheduleExportEvent(
        uid: reserveUid('litang-exam-$safeTermId-$hash@litang.local'),
        kind: ExportEventKind.exam,
        title: '[考试] ${exam.courseName.trim()}',
        start: start,
        end: end,
        location: place,
        description: descLines.join('\n'),
        reminderMinutes: allDay ? const <int>[1440] : const <int>[1440, 60],
        allDay: allDay,
      ),
    );
  }

  // 3. 作业 DDL（一网畅学 + 学习通未完成且未截止项）
  var exportedDeadlines = 0;
  for (final todo in tronTodos) {
    if (submittedTronTodoIds.contains(todo.id)) continue;
    final deadline = todo.deadline;
    if (deadline == null || !deadline.isAfter(current)) continue;
    exportedDeadlines++;
    final start = deadline.subtract(const Duration(minutes: 30));
    final coursePrefix = todo.courseName.trim().isEmpty
        ? ''
        : '${todo.courseName.trim()} · ';
    final title = '[DDL] $coursePrefix${todo.title.trim()}';
    final description = <String>[
      '来源：一网畅学（${todo.typeLabel}）',
      if (todo.courseName.trim().isNotEmpty) '课程：${todo.courseName.trim()}',
      '截止时间：${_formatLocalDateTime(deadline)}',
    ].join('\n');
    final uidKey = todo.id > 0
        ? 'tron-${todo.id}'
        : 'tron-${_shortHash('${todo.courseName}|${todo.title}|${deadline.toIso8601String()}')}';
    events.add(
      ScheduleExportEvent(
        uid: reserveUid('litang-ddl-$uidKey@litang.local'),
        kind: ExportEventKind.deadline,
        title: title,
        start: start,
        end: deadline,
        description: description,
        reminderMinutes: const <int>[1440, 120],
      ),
    );
  }

  for (final work in chaoxingWorks) {
    if (work.finished || work.expired) continue;
    final deadline = work.dueAt;
    if (deadline == null || !deadline.isAfter(current)) continue;
    exportedDeadlines++;
    final start = deadline.subtract(const Duration(minutes: 30));
    final coursePrefix = work.courseName.trim().isEmpty
        ? ''
        : '${work.courseName.trim()} · ';
    final title = '[DDL] $coursePrefix${work.title.trim()}';
    final description = <String>[
      '来源：学习通作业',
      if (work.courseName.trim().isNotEmpty) '课程：${work.courseName.trim()}',
      '截止时间：${_formatLocalDateTime(deadline)}',
      if (work.statusText.trim().isNotEmpty) '状态：${work.statusText.trim()}',
    ].join('\n');
    final uidKey = work.workId.trim().isNotEmpty
        ? 'cx-${_sanitizeUidToken(work.workId)}'
        : 'cx-${_shortHash('${work.courseName}|${work.title}|${deadline.toIso8601String()}')}';
    events.add(
      ScheduleExportEvent(
        uid: reserveUid('litang-ddl-$uidKey@litang.local'),
        kind: ExportEventKind.deadline,
        title: title,
        start: start,
        end: deadline,
        description: description,
        reminderMinutes: const <int>[1440, 120],
      ),
    );
  }

  events.sort((a, b) {
    final s = a.start.compareTo(b.start);
    if (s != 0) return s;
    final e = a.end.compareTo(b.end);
    if (e != 0) return e;
    return a.uid.compareTo(b.uid);
  });

  return ScheduleExportBundle(
    termId: safeTermId,
    termLabel: safeTermLabel,
    generatedAt: current,
    events: List<ScheduleExportEvent>.unmodifiable(events),
    courseCount: exportedCourseEntries,
    examCount: exportedExams,
    deadlineCount: exportedDeadlines,
    week1Monday: term?.week1Monday,
    totalWeeks: term?.totalWeeks ?? 0,
  );
}

/// 标准 RFC 5545 iCalendar (`.ics`) 生成器（纯 Dart，UTF-8 + CRLF + 75 字节折行）。
class IcsGenerator {
  const IcsGenerator._();

  static const String timeZoneId = 'Asia/Shanghai';

  static String generate(ScheduleExportBundle bundle) {
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//LiTang//USST Schedule//ZH',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:${escapeText('理堂日程 · ${bundle.termLabel}')}',
      'X-WR-TIMEZONE:$timeZoneId',
      'BEGIN:VTIMEZONE',
      'TZID:$timeZoneId',
      'X-LIC-LOCATION:$timeZoneId',
      'BEGIN:STANDARD',
      'TZOFFSETFROM:+0800',
      'TZOFFSETTO:+0800',
      'TZNAME:CST',
      'DTSTART:19700101T000000',
      'END:STANDARD',
      'END:VTIMEZONE',
    ];

    final dtStamp = formatUtcStamp(bundle.generatedAt);
    for (final event in bundle.events) {
      lines.add('BEGIN:VEVENT');
      lines.add('UID:${event.uid}');
      lines.add('DTSTAMP:$dtStamp');
      if (event.allDay) {
        lines.add('DTSTART;VALUE=DATE:${formatDateOnly(event.start)}');
        lines.add('DTEND;VALUE=DATE:${formatDateOnly(event.end)}');
      } else {
        lines.add('DTSTART;TZID=$timeZoneId:${formatLocalStamp(event.start)}');
        lines.add('DTEND;TZID=$timeZoneId:${formatLocalStamp(event.end)}');
      }
      if (event.rrule != null && event.rrule!.trim().isNotEmpty) {
        lines.add('RRULE:${event.rrule!.trim()}');
      }
      lines.add('SUMMARY:${escapeText(event.title)}');
      if (event.location.trim().isNotEmpty) {
        lines.add('LOCATION:${escapeText(event.location.trim())}');
      }
      if (event.description.trim().isNotEmpty) {
        lines.add('DESCRIPTION:${escapeText(event.description.trim())}');
      }
      lines.add('CATEGORIES:${escapeText(event.kind.categoryLabel)}');

      final dedupReminders =
          event.reminderMinutes.where((m) => m > 0).toSet().toList()..sort();
      for (final minutes in dedupReminders) {
        lines.add('BEGIN:VALARM');
        lines.add('ACTION:DISPLAY');
        lines.add('TRIGGER:${formatTrigger(minutes)}');
        lines.add('DESCRIPTION:${escapeText(event.title)}');
        lines.add('END:VALARM');
      }
      lines.add('END:VEVENT');
    }

    lines.add('END:VCALENDAR');
    return '${lines.map(foldLine).join('\r\n')}\r\n';
  }

  /// 按 RFC 5545 §3.3.11 转义文本字段中的反斜杠、分号、逗号和换行符。
  static String escapeText(String raw) {
    return raw
        .replaceAll('\\', r'\\')
        .replaceAll('\r\n', r'\n')
        .replaceAll('\r', r'\n')
        .replaceAll('\n', r'\n')
        .replaceAll(';', r'\;')
        .replaceAll(',', r'\,');
  }

  /// 按 RFC 5545 §3.1 将单行按 UTF-8 75 字节折行，且绝不拆分多字节字符。
  static String foldLine(String line) {
    final bytes = utf8.encode(line);
    if (bytes.length <= 75) return line;
    final out = StringBuffer();
    var lineBytes = 0;
    for (final rune in line.runes) {
      final ch = String.fromCharCode(rune);
      final chBytes = utf8.encode(ch).length;
      if (lineBytes + chBytes > 75 && lineBytes > 0) {
        out.write('\r\n ');
        lineBytes = 1;
      }
      out.write(ch);
      lineBytes += chBytes;
    }
    return out.toString();
  }

  static String formatDateOnly(DateTime dt) =>
      '${dt.year.toString().padLeft(4, '0')}'
      '${dt.month.toString().padLeft(2, '0')}'
      '${dt.day.toString().padLeft(2, '0')}';

  static String formatLocalStamp(DateTime dt) =>
      '${formatDateOnly(dt)}T'
      '${dt.hour.toString().padLeft(2, '0')}'
      '${dt.minute.toString().padLeft(2, '0')}'
      '${dt.second.toString().padLeft(2, '0')}';

  static String formatUtcStamp(DateTime dt) {
    final u = dt.toUtc();
    return '${formatLocalStamp(u)}Z';
  }

  static String formatTrigger(int minutes) {
    if (minutes % 1440 == 0) {
      return '-P${minutes ~/ 1440}D';
    }
    if (minutes % 60 == 0) {
      return '-PT${minutes ~/ 60}H';
    }
    return '-PT${minutes}M';
  }
}

String _shortHash(String input) {
  return sha256.convert(utf8.encode(input)).toString().substring(0, 12);
}

/// 将升序教学周列表压缩为等差重复段（支持每周 `interval=1` 与单/双周 `interval=2`），
/// 避免展开成数百条独立日程导致 Google Calendar 等云端同步限流超时。
class CourseWeekSegment {
  const CourseWeekSegment({
    required this.startWeek,
    required this.interval,
    required this.count,
  });

  final int startWeek;
  final int interval;
  final int count;

  /// 单周返回 `null`；多周返回 RFC 5545 `RRULE` 值（不含 `RRULE:` 前缀）。
  String? get rrule {
    if (count <= 1) return null;
    if (interval <= 1) return 'FREQ=WEEKLY;COUNT=$count';
    return 'FREQ=WEEKLY;INTERVAL=$interval;COUNT=$count';
  }
}

List<CourseWeekSegment> compressCourseWeeks(List<int> sortedWeeks) {
  if (sortedWeeks.isEmpty) return const <CourseWeekSegment>[];
  final out = <CourseWeekSegment>[];
  var i = 0;
  while (i < sortedWeeks.length) {
    final start = sortedWeeks[i];
    if (i + 1 >= sortedWeeks.length) {
      out.add(CourseWeekSegment(startWeek: start, interval: 1, count: 1));
      break;
    }
    final step = sortedWeeks[i + 1] - start;
    if (step == 1 || step == 2) {
      var count = 2;
      while (i + count < sortedWeeks.length &&
          sortedWeeks[i + count] == start + count * step) {
        count++;
      }
      out.add(
        CourseWeekSegment(startWeek: start, interval: step, count: count),
      );
      i += count;
    } else {
      out.add(CourseWeekSegment(startWeek: start, interval: 1, count: 1));
      i++;
    }
  }
  return out;
}

String _sanitizeUidToken(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '');
  return cleaned.isEmpty ? _shortHash(raw) : cleaned;
}

String _formatLocalDateTime(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')} '
    '${dt.hour.toString().padLeft(2, '0')}:'
    '${dt.minute.toString().padLeft(2, '0')}';
