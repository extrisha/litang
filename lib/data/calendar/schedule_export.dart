import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../chaoxing/chaoxing_client.dart';
import '../jwc/jwgl_schedule.dart';
import '../lms/todo_api.dart';
import '../models.dart';
import 'academic_calendar.dart';

/// 日程导出的大类分组（用于独立目标日历绑定、静默同步、分类导出与按类清理）。
enum ScheduleExportGroup {
  academic('课表与考试'),
  deadline('作业 DDL');

  const ScheduleExportGroup(this.label);

  final String label;

  static ScheduleExportGroup fromName(String? raw) {
    for (final g in values) {
      if (g.name == raw) return g;
    }
    return ScheduleExportGroup.academic;
  }
}

/// 导出日程的类别。
enum ExportEventKind {
  course('课程', ScheduleExportGroup.academic, '课表'),
  exam('考试', ScheduleExportGroup.academic, '考试'),
  deadline('作业DDL', ScheduleExportGroup.deadline, 'DDL');

  const ExportEventKind(this.categoryLabel, this.group, this.markerLabel);

  final String categoryLabel;
  final ScheduleExportGroup group;
  final String markerLabel;
}

/// 单类日程（课程 / 考试 / 作业 DDL）的默认提醒配置。
@immutable
class EventReminderConfig {
  const EventReminderConfig({
    this.useCalendarDefault = false,
    this.minutes = const <int>[],
  });

  /// true 时理堂不主动写入提醒，交由目标日历（如 Google 日历）默认提醒规则接管。
  final bool useCalendarDefault;

  /// 自定义提前提醒分钟数列表（正整数）。[useCalendarDefault] 为 true 时忽略。
  final List<int> minutes;

  /// 实际写入日程的提醒分钟数（升序去重；跟随日历默认时返回空列表）。
  List<int> get effectiveMinutes {
    if (useCalendarDefault) return const <int>[];
    final sorted = minutes.where((m) => m > 0).toSet().toList()..sort();
    return List<int>.unmodifiable(sorted);
  }

  /// 是否等效于不写入显式提醒（跟随目标日历默认提醒）。
  bool get isCalendarDefault => useCalendarDefault || effectiveMinutes.isEmpty;

  String get summaryLabel {
    if (isCalendarDefault) return '跟随日历默认';
    return effectiveMinutes.map(formatReminderMinutes).join('、');
  }

  EventReminderConfig copyWith({bool? useCalendarDefault, List<int>? minutes}) {
    return EventReminderConfig(
      useCalendarDefault: useCalendarDefault ?? this.useCalendarDefault,
      minutes: minutes ?? this.minutes,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'useCalendarDefault': isCalendarDefault,
    'minutes': effectiveMinutes,
  };

  static EventReminderConfig fromJson(
    Object? raw, {
    required EventReminderConfig fallback,
  }) {
    if (raw is! Map) return fallback;
    final useDefault = raw['useCalendarDefault'] == true;
    final rawMinutes = raw['minutes'];
    final parsed = <int>[];
    if (rawMinutes is List) {
      for (final item in rawMinutes) {
        final v = (item as num?)?.toInt();
        if (v != null && v > 0) parsed.add(v);
      }
    }
    final dedup = parsed.toSet().toList()..sort();
    if (useDefault || dedup.isEmpty) {
      return const EventReminderConfig(useCalendarDefault: true);
    }
    return EventReminderConfig(useCalendarDefault: false, minutes: dedup);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EventReminderConfig) return false;
    return isCalendarDefault == other.isCalendarDefault &&
        listEquals(effectiveMinutes, other.effectiveMinutes);
  }

  @override
  int get hashCode =>
      Object.hash(isCalendarDefault, Object.hashAll(effectiveMinutes));
}

/// 课程、考试、作业 DDL 三项独立的默认提醒配置。
@immutable
class ScheduleReminderPrefs {
  const ScheduleReminderPrefs({
    this.course = defaultCourse,
    this.exam = defaultExam,
    this.deadline = defaultDeadline,
  });

  static const EventReminderConfig defaultCourse = EventReminderConfig(
    minutes: <int>[15],
  );
  static const EventReminderConfig defaultExam = EventReminderConfig(
    minutes: <int>[60, 1440],
  );
  static const EventReminderConfig defaultDeadline = EventReminderConfig(
    minutes: <int>[120, 1440],
  );

  static const ScheduleReminderPrefs defaults = ScheduleReminderPrefs();

  static const List<int> coursePresets = <int>[5, 10, 15, 30, 60, 120];
  static const List<int> examPresets = <int>[15, 30, 60, 120, 1440, 2880];
  static const List<int> deadlinePresets = <int>[30, 60, 120, 360, 1440, 2880];

  final EventReminderConfig course;
  final EventReminderConfig exam;
  final EventReminderConfig deadline;

  EventReminderConfig configFor(ExportEventKind kind) => switch (kind) {
    ExportEventKind.course => course,
    ExportEventKind.exam => exam,
    ExportEventKind.deadline => deadline,
  };

  ScheduleReminderPrefs copyWithKind(
    ExportEventKind kind,
    EventReminderConfig config,
  ) => switch (kind) {
    ExportEventKind.course => copyWith(course: config),
    ExportEventKind.exam => copyWith(exam: config),
    ExportEventKind.deadline => copyWith(deadline: config),
  };

  ScheduleReminderPrefs copyWith({
    EventReminderConfig? course,
    EventReminderConfig? exam,
    EventReminderConfig? deadline,
  }) {
    return ScheduleReminderPrefs(
      course: course ?? this.course,
      exam: exam ?? this.exam,
      deadline: deadline ?? this.deadline,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'course': course.toJson(),
    'exam': exam.toJson(),
    'deadline': deadline.toJson(),
  };

  static ScheduleReminderPrefs fromJson(Object? raw) {
    if (raw is! Map) return defaults;
    return ScheduleReminderPrefs(
      course: EventReminderConfig.fromJson(
        raw['course'],
        fallback: defaultCourse,
      ),
      exam: EventReminderConfig.fromJson(raw['exam'], fallback: defaultExam),
      deadline: EventReminderConfig.fromJson(
        raw['deadline'],
        fallback: defaultDeadline,
      ),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ScheduleReminderPrefs &&
        course == other.course &&
        exam == other.exam &&
        deadline == other.deadline;
  }

  @override
  int get hashCode => Object.hash(course, exam, deadline);
}

/// 将提前分钟数格式化为中文易读文案（如 `15 分钟`、`1 小时`、`提前 1 天`）。
String formatReminderMinutes(int minutes) {
  if (minutes >= 1440 && minutes % 1440 == 0) {
    return '提前 ${minutes ~/ 1440} 天';
  }
  if (minutes >= 60 && minutes % 60 == 0) {
    return '提前 ${minutes ~/ 60} 小时';
  }
  return '提前 $minutes 分钟';
}

/// 生成云端往返不丢失的短同步令牌（由 UID 确定性派生，10 位十六进制）。
String computeScheduleSyncTag(String uid) {
  return sha256.convert(utf8.encode(uid.trim())).toString().substring(0, 10);
}

/// 生成附在日历事件备注末尾的简短理堂识别标记，用于云端编辑后身份找回与分类隔离。
String buildScheduleSyncMarker(ExportEventKind kind, String uid) {
  return '[理堂同步·${kind.markerLabel} #${computeScheduleSyncTag(uid)}]';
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
    this.useCalendarDefaultReminder = false,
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

  /// true 时跟随目标日历默认提醒（不写入显式提醒）。
  final bool useCalendarDefaultReminder;
  final bool allDay;

  /// 可选 RFC 5545 重复规则（不含 `RRULE:` 前缀，如 `FREQ=WEEKLY;COUNT=16`）。
  final String? rrule;

  ScheduleExportGroup get group => kind.group;

  /// 云端备注标记使用的短哈希标识。
  String get syncTag => computeScheduleSyncTag(uid);

  /// 附于日历事件备注末尾的简短标识行。
  String get syncMarker => buildScheduleSyncMarker(kind, uid);

  /// 实际生效的提醒分钟数（跟随日历默认时为空）。
  List<int> get effectiveReminderMinutes {
    if (useCalendarDefaultReminder) return const <int>[];
    final sorted = reminderMinutes.where((m) => m > 0).toSet().toList()..sort();
    return List<int>.unmodifiable(sorted);
  }

  /// 教务/待办源字段的确定性摘要（不含提醒时间，供字段级 diff 保护外部修改）。
  Map<String, dynamic> toSourceSnapshotJson() => <String, dynamic>{
    'title': title,
    'startMillis': start.millisecondsSinceEpoch,
    'endMillis': end.millisecondsSinceEpoch,
    'allDay': allDay,
    'location': location,
    'description': description,
    'rrule': rrule ?? '',
  };

  /// 提供给 Android `litang/calendar` 通道的数据结构。
  Map<String, dynamic> toChannelJson() => <String, dynamic>{
    'uid': uid,
    'syncTag': syncTag,
    'syncMarker': syncMarker,
    'kind': kind.name,
    'group': group.name,
    'title': title,
    'startMillis': start.millisecondsSinceEpoch,
    'endMillis': end.millisecondsSinceEpoch,
    'location': location,
    'description': description,
    'reminderMinutes': effectiveReminderMinutes,
    'useCalendarDefaultReminder':
        useCalendarDefaultReminder || effectiveReminderMinutes.isEmpty,
    'allDay': allDay,
    if (rrule != null && rrule!.isNotEmpty) 'rrule': rrule,
  };

  /// 提供给 `.ltplug` 扩展（Host API v10 `data.schedule`）的脱敏事件结构。
  Map<String, dynamic> toPluginJson() => <String, dynamic>{
    'uid': uid,
    'kind': kind.name,
    'group': group.name,
    'title': title,
    'start': start.toIso8601String(),
    'end': end.toIso8601String(),
    'location': location,
    'description': description,
    'reminderMinutes': effectiveReminderMinutes,
    'useCalendarDefaultReminder':
        useCalendarDefaultReminder || effectiveReminderMinutes.isEmpty,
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

  /// 用于静默同步变更判定的确定性内容哈希（仅涵盖日程源内容，不含提醒偏好，避免改默认提醒触发无意义同步）。
  final String contentHash;

  bool get isEmpty => events.isEmpty;

  /// 切分出指定大类分组的子包（保留独立统计与独立内容哈希）。
  ScheduleExportBundle forGroup(ScheduleExportGroup group) {
    final filtered = events
        .where((e) => e.group == group)
        .toList(growable: false);
    return ScheduleExportBundle(
      termId: termId,
      termLabel: termLabel,
      generatedAt: generatedAt,
      events: List<ScheduleExportEvent>.unmodifiable(filtered),
      courseCount: group == ScheduleExportGroup.academic ? courseCount : 0,
      examCount: group == ScheduleExportGroup.academic ? examCount : 0,
      deadlineCount: group == ScheduleExportGroup.deadline ? deadlineCount : 0,
      week1Monday: week1Monday,
      totalWeeks: totalWeeks,
    );
  }

  String summaryLabelFor(ScheduleExportGroup group) {
    final sub = forGroup(group);
    if (group == ScheduleExportGroup.academic) {
      final parts = <String>[
        if (sub.courseCount > 0) '${sub.courseCount} 门课程',
        if (sub.examCount > 0) '${sub.examCount} 场考试',
      ];
      if (parts.isEmpty) return '暂无可导出的课表或考试';
      return '${parts.join(' · ')}（共 ${sub.events.length} 条日程）';
    }
    if (sub.deadlineCount <= 0) return '当前暂无未完成作业 DDL';
    return '${sub.deadlineCount} 项待办（共 ${sub.events.length} 条日程）';
  }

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
        ..writeln(e.rrule ?? '');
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
  ScheduleReminderPrefs reminders = ScheduleReminderPrefs.defaults,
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
            reminderMinutes: reminders.course.effectiveMinutes,
            useCalendarDefaultReminder: reminders.course.isCalendarDefault,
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
    final examReminderMinutes = reminders.exam.isCalendarDefault
        ? const <int>[]
        : (allDay && reminders.exam == ScheduleReminderPrefs.defaultExam
              ? const <int>[1440]
              : reminders.exam.effectiveMinutes);
    events.add(
      ScheduleExportEvent(
        uid: reserveUid('litang-exam-$safeTermId-$hash@litang.local'),
        kind: ExportEventKind.exam,
        title: '[考试] ${exam.courseName.trim()}',
        start: start,
        end: end,
        location: place,
        description: descLines.join('\n'),
        reminderMinutes: examReminderMinutes,
        useCalendarDefaultReminder: reminders.exam.isCalendarDefault,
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
        reminderMinutes: reminders.deadline.effectiveMinutes,
        useCalendarDefaultReminder: reminders.deadline.isCalendarDefault,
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
        reminderMinutes: reminders.deadline.effectiveMinutes,
        useCalendarDefaultReminder: reminders.deadline.isCalendarDefault,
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

  static String generate(ScheduleExportBundle bundle, {String? calendarName}) {
    final calTitle = (calendarName ?? '').trim().isEmpty
        ? '理堂日程 · ${bundle.termLabel}'
        : calendarName!.trim();
    final lines = <String>[
      'BEGIN:VCALENDAR',
      'VERSION:2.0',
      'PRODID:-//LiTang//USST Schedule//ZH',
      'CALSCALE:GREGORIAN',
      'METHOD:PUBLISH',
      'X-WR-CALNAME:${escapeText(calTitle)}',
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

      final dedupReminders = event.effectiveReminderMinutes;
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
