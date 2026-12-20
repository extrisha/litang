import 'dart:math' as math;

import '../lms/todo_api.dart';
import 'jwgl_schedule.dart';

/// 考试临考紧急度。
enum ExamUrgency { ongoing, today, tomorrow, soon, upcoming, finished, pending }

/// 考试临考倒计时展示信息。
class ExamCountdown {
  const ExamCountdown({required this.label, required this.urgency});

  final String label;
  final ExamUrgency urgency;
}

/// 计算单场考试的临考倒计时与紧急度。
ExamCountdown examCountdownOf(LmsExam exam, {DateTime? now}) {
  final start = exam.startAt;
  if (exam.timePending || start == null) {
    return const ExamCountdown(label: '时间待公布', urgency: ExamUrgency.pending);
  }
  final t = now ?? DateTime.now();
  if (exam.isFinished(now: t)) {
    return const ExamCountdown(label: '已结束', urgency: ExamUrgency.finished);
  }
  if (exam.isOngoing(now: t)) {
    return const ExamCountdown(label: '进行中', urgency: ExamUrgency.ongoing);
  }

  final dayDiff = DateTime.utc(
    start.year,
    start.month,
    start.day,
  ).difference(DateTime.utc(t.year, t.month, t.day)).inDays;

  if (dayDiff <= 0) {
    final diff = start.difference(t);
    if (diff.inMinutes < 60) {
      final mins = diff.inMinutes.clamp(1, 59);
      return ExamCountdown(label: '$mins分钟后', urgency: ExamUrgency.today);
    }
    final hours = diff.inHours.clamp(1, 23);
    return ExamCountdown(label: '今天 · $hours小时后', urgency: ExamUrgency.today);
  }
  if (dayDiff == 1) {
    return const ExamCountdown(label: '明天', urgency: ExamUrgency.tomorrow);
  }
  if (dayDiff <= 7) {
    return ExamCountdown(label: '$dayDiff 天后', urgency: ExamUrgency.soon);
  }
  return ExamCountdown(label: '$dayDiff 天后', urgency: ExamUrgency.upcoming);
}

/// 映射到课表周视图的一场考试。
class ScheduledExam {
  const ScheduledExam({
    required this.exam,
    required this.week,
    required this.day,
    required this.start,
    required this.span,
    required this.clockRange,
    required this.exactDate,
    this.startMinute = 0,
    this.endMinute = 120,
  });

  final LmsExam exam;

  /// 教学周（1 起）。
  final int week;

  /// 星期（0 = 周一 ... 6 = 周日）。
  final int day;

  /// 起始节次（0 起，对应 [JwglSchedule.periods] 下标）。
  final int start;

  /// 占用节数（>= 1）。
  final int span;

  /// 精确考试时间文本（例如 `08:30-10:30`）。
  final String clockRange;

  /// 考试日期（年月日）。
  final DateTime exactDate;

  /// 考试开始分钟（从当日 00:00 起算，`0 <= startMinute < endMinute <= 1440`）。
  final int startMinute;

  /// 考试结束分钟（从当日 00:00 起算，`0 <= startMinute < endMinute <= 1440`）。
  final int endMinute;

  /// 考试时长（分钟）。
  int get durationMinutes => endMinute - startMinute;
}

/// 纯考试周自适应连续钟表时间轴。
class ExamTimeAxis {
  const ExamTimeAxis({
    required this.startMinute,
    required this.endMinute,
    required this.hourTicks,
    required this.accentHalfHourTicks,
    required this.sessionDividers,
  });

  /// 轴起点（整点分钟，60 的倍数）。
  final int startMinute;

  /// 轴终点（整点分钟，60 的倍数）。
  final int endMinute;

  /// 含首尾整点刻度（步长 60 分钟）。
  final List<int> hourTicks;

  /// 当周考试起止时刻中严格位于 `(startMinute, endMinute)` 内且 `:30` 的唯一升序刻度。
  final List<int> accentHalfHourTicks;

  /// 午/晚时段分隔线（`12:00`、`18:00` 中严格位于 `(startMinute, endMinute)` 内的时刻）。
  final List<int> sessionDividers;

  int get totalMinutes => endMinute - startMinute;

  int get hourCount => totalMinutes ~/ 60;

  /// 将当日分钟映射到 `[0.0, 1.0]`。
  double fractionOf(int minute) {
    final total = totalMinutes;
    if (total <= 0) return 0.0;
    return ((minute - startMinute) / total).clamp(0.0, 1.0);
  }

  /// 将 0 点起算分钟格式化为 `HH:mm`。
  static String formatMinute(int minute) {
    final clamped = minute.clamp(0, 24 * 60);
    final hour = clamped ~/ 60;
    final min = clamped % 60;
    return '${hour.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
  }

  /// 根据当周考试起止时刻动态生成连续时间轴。
  factory ExamTimeAxis.fromExams(List<ScheduledExam> exams) {
    if (exams.isEmpty) {
      return const ExamTimeAxis(
        startMinute: 8 * 60,
        endMinute: 18 * 60,
        hourTicks: <int>[
          480,
          540,
          600,
          660,
          720,
          780,
          840,
          900,
          960,
          1020,
          1080,
        ],
        accentHalfHourTicks: <int>[],
        sessionDividers: <int>[12 * 60],
      );
    }

    var minStart = 24 * 60;
    var maxEnd = 0;
    for (final item in exams) {
      final s = item.startMinute.clamp(0, 24 * 60);
      final e = item.endMinute.clamp(s + 1, 24 * 60);
      if (s < minStart) minStart = s;
      if (e > maxEnd) maxEnd = e;
    }

    final floorStart = (minStart ~/ 60) * 60;
    final ceilEnd = ((maxEnd + 59) ~/ 60) * 60;

    int axisStart;
    if (minStart >= 8 * 60 && minStart <= 10 * 60) {
      axisStart = 8 * 60;
    } else if (minStart < 8 * 60) {
      axisStart = floorStart;
    } else {
      axisStart = math.max(8 * 60, floorStart - 60);
    }

    int axisEnd;
    if (maxEnd % 60 == 0) {
      axisEnd = math.min(24 * 60, ceilEnd + 60);
    } else {
      axisEnd = math.min(24 * 60, ceilEnd);
    }

    // 最小跨度保障 8 小时，避免只有单场短考试时卡片被拉伸过大。
    const minSpan = 8 * 60;
    if (axisEnd - axisStart < minSpan) {
      final softMaxEnd = math.max(axisEnd, 22 * 60);
      axisEnd = math.min(softMaxEnd, axisStart + minSpan);
      if (axisEnd - axisStart < minSpan) {
        axisStart = math.max(8 * 60, axisEnd - minSpan);
      }
      if (axisEnd - axisStart < minSpan) {
        axisEnd = math.min(24 * 60, axisStart + minSpan);
      }
      if (axisEnd - axisStart < minSpan) {
        axisStart = math.max(0, axisEnd - minSpan);
      }
    }

    final hourTicks = <int>[for (var m = axisStart; m <= axisEnd; m += 60) m];

    final halfSet = <int>{};
    for (final item in exams) {
      final s = item.startMinute.clamp(0, 24 * 60);
      final e = item.endMinute.clamp(s + 1, 24 * 60);
      if (s > axisStart && s < axisEnd && s % 60 == 30) {
        halfSet.add(s);
      }
      if (e > axisStart && e < axisEnd && e % 60 == 30) {
        halfSet.add(e);
      }
    }
    final accentHalfHourTicks = halfSet.toList()..sort();

    final sessionDividers = <int>[
      for (final m in const <int>[12 * 60, 18 * 60])
        if (m > axisStart && m < axisEnd) m,
    ];

    return ExamTimeAxis(
      startMinute: axisStart,
      endMinute: axisEnd,
      hourTicks: hourTicks,
      accentHalfHourTicks: accentHalfHourTicks,
      sessionDividers: sessionDividers,
    );
  }
}

/// 将 0 点起算分钟按 13 节常规作息分段线性插值到 `[0.0, 13.0]`。
double periodOffsetForMinute(int minute) {
  final periods = JwglSchedule.periods;
  final firstStart = _toMinutes(periods.first.start);
  final lastEnd = _toMinutes(periods.last.end);
  if (minute <= firstStart) return 0.0;
  if (minute >= lastEnd) return periods.length.toDouble();

  for (var i = 0; i < periods.length; i++) {
    final pStart = _toMinutes(periods[i].start);
    final pEnd = _toMinutes(periods[i].end);
    if (minute >= pStart && minute <= pEnd) {
      final len = pEnd - pStart;
      if (len <= 0) return i.toDouble();
      return i + (minute - pStart) / len;
    }
    if (i + 1 < periods.length) {
      final nextStart = _toMinutes(periods[i + 1].start);
      if (minute > pEnd && minute < nextStart) {
        return (i + 1).toDouble();
      }
    }
  }
  return periods.length.toDouble();
}

/// 计算混合周内考试在 13 节作息轴上的连续偏移与高度跨度（保底 1 节）。
({double startOffset, double span}) examPeriodSpan(
  int startMinute,
  int endMinute,
) {
  final s = periodOffsetForMinute(startMinute);
  final e = periodOffsetForMinute(endMinute);
  var span = e - s;
  var startOffset = s;
  if (span < 1.0) {
    span = 1.0;
    startOffset = startOffset.clamp(
      0.0,
      (JwglSchedule.periodCount - 1).toDouble(),
    );
  }
  return (startOffset: startOffset, span: span);
}

/// 同日考试的水平分栏布局结果。
class ExamLanePlacement {
  const ExamLanePlacement({
    required this.exam,
    required this.lane,
    required this.laneCount,
  });

  final ScheduledExam exam;
  final int lane;
  final int laneCount;
}

/// 对同一天的考试进行连通簇聚与贪心分栏，避免时间重叠时卡片相互遮挡。
List<ExamLanePlacement> layoutExamLanes(List<ScheduledExam> dayExams) {
  if (dayExams.isEmpty) return const <ExamLanePlacement>[];
  final sorted = List<ScheduledExam>.from(dayExams)
    ..sort((a, b) {
      final s = a.startMinute.compareTo(b.startMinute);
      if (s != 0) return s;
      final d = b.durationMinutes.compareTo(a.durationMinutes);
      if (d != 0) return d;
      return a.endMinute.compareTo(b.endMinute);
    });

  final out = <ExamLanePlacement>[];
  var clusterStart = 0;
  while (clusterStart < sorted.length) {
    var clusterEnd = clusterStart + 1;
    var clusterMaxEnd = sorted[clusterStart].endMinute;
    while (clusterEnd < sorted.length &&
        sorted[clusterEnd].startMinute < clusterMaxEnd) {
      final end = sorted[clusterEnd].endMinute;
      if (end > clusterMaxEnd) clusterMaxEnd = end;
      clusterEnd++;
    }

    final laneEnds = <int>[];
    final assignedLanes = <int>[];
    for (var i = clusterStart; i < clusterEnd; i++) {
      final item = sorted[i];
      var chosen = -1;
      for (var k = 0; k < laneEnds.length; k++) {
        if (laneEnds[k] <= item.startMinute) {
          chosen = k;
          break;
        }
      }
      if (chosen == -1) {
        chosen = laneEnds.length;
        laneEnds.add(item.endMinute);
      } else {
        laneEnds[chosen] = item.endMinute;
      }
      assignedLanes.add(chosen);
    }

    final laneCount = laneEnds.length;
    for (var i = 0; i < assignedLanes.length; i++) {
      out.add(
        ExamLanePlacement(
          exam: sorted[clusterStart + i],
          lane: assignedLanes[i],
          laneCount: laneCount,
        ),
      );
    }
    clusterStart = clusterEnd;
  }
  return out;
}

int _toMinutes(String hhmm) {
  final parts = hhmm.split(':');
  return int.parse(parts[0]) * 60 + int.parse(parts[1]);
}

({int start, int span}) _mapMinutesToPeriods(int startMin, int endMin) {
  int? first;
  int? last;
  for (var i = 0; i < JwglSchedule.periods.length; i++) {
    final p = JwglSchedule.periods[i];
    final pStart = _toMinutes(p.start);
    final pEnd = _toMinutes(p.end);
    if (startMin < pEnd && endMin > pStart) {
      first ??= i;
      last = i;
    }
  }
  if (first != null && last != null) {
    return (start: first, span: last - first + 1);
  }

  // 若考试时间恰好落在大课间或午休，则吸附到起始分钟最接近的节次，默认占 2 节。
  var bestIndex = 0;
  var bestDist = 1 << 30;
  for (var i = 0; i < JwglSchedule.periods.length; i++) {
    final pStart = _toMinutes(JwglSchedule.periods[i].start);
    final dist = (pStart - startMin).abs();
    if (dist < bestDist) {
      bestDist = dist;
      bestIndex = i;
    }
  }
  final maxSpan = JwglSchedule.periodCount - bestIndex;
  return (start: bestIndex, span: maxSpan >= 2 ? 2 : 1);
}

/// 将教务考试列表按校历第 1 周周一与 13 节作息映射到课表周视图。
List<ScheduledExam> mapExamsToSchedule(
  List<LmsExam> exams, {
  required DateTime week1Monday,
  int maxWeek = 24,
}) {
  final mondayUtc = DateTime.utc(
    week1Monday.year,
    week1Monday.month,
    week1Monday.day,
  );
  final out = <ScheduledExam>[];
  for (final exam in exams) {
    final parsed = LmsExam.parseTimeRange(exam.timeText);
    if (parsed == null || !parsed.hasClockTime) {
      continue;
    }
    final start = parsed.start;
    final examUtc = DateTime.utc(start.year, start.month, start.day);
    final days = examUtc.difference(mondayUtc).inDays;
    if (days < 0) continue;

    final week = days ~/ 7 + 1;
    if (week < 1 || week > maxWeek) continue;
    final day = days % 7;

    final startMin = start.hour * 60 + start.minute;
    final end = parsed.end;
    final endMin =
        end != null &&
            end.year == start.year &&
            end.month == start.month &&
            end.day == start.day
        ? end.hour * 60 + end.minute
        : startMin + 120;

    final clampedStartMin = startMin.clamp(0, 24 * 60 - 1);
    final effectiveEndMin =
        (endMin > clampedStartMin ? endMin : clampedStartMin + 60).clamp(
          clampedStartMin + 1,
          24 * 60,
        );

    final slot = _mapMinutesToPeriods(clampedStartMin, effectiveEndMin);
    out.add(
      ScheduledExam(
        exam: exam,
        week: week,
        day: day,
        start: slot.start,
        span: slot.span,
        clockRange: exam.clockRangeText,
        exactDate: DateTime(start.year, start.month, start.day),
        startMinute: clampedStartMin,
        endMinute: effectiveEndMin,
      ),
    );
  }
  out.sort((a, b) {
    final w = a.week.compareTo(b.week);
    if (w != 0) return w;
    final d = a.day.compareTo(b.day);
    if (d != 0) return d;
    final s = a.startMinute.compareTo(b.startMinute);
    if (s != 0) return s;
    return a.endMinute.compareTo(b.endMinute);
  });
  return out;
}
