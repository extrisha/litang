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

    final slot = _mapMinutesToPeriods(
      startMin,
      endMin > startMin ? endMin : startMin + 60,
    );
    out.add(
      ScheduledExam(
        exam: exam,
        week: week,
        day: day,
        start: slot.start,
        span: slot.span,
        clockRange: exam.clockRangeText,
        exactDate: DateTime(start.year, start.month, start.day),
      ),
    );
  }
  out.sort((a, b) {
    final w = a.week.compareTo(b.week);
    if (w != 0) return w;
    final d = a.day.compareTo(b.day);
    if (d != 0) return d;
    return a.start.compareTo(b.start);
  });
  return out;
}
