import 'dart:convert';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show Color;
import 'package:home_widget/home_widget.dart';

import '../app_palette.dart';

import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/cache_store.dart';
import '../data/calendar/calendar_service.dart';
import '../data/chaoxing/chaoxing_cache.dart';
import '../data/date_format.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/jwgl_schedule.dart';
import '../data/life_cache.dart';
import '../data/lms/todo_api.dart';
import '../data/models.dart';
import '../data/course_name.dart';
import '../data/widget_appearance.dart';
import '../pages/today/models/course_theme.dart';
import 'weather_service.dart';

/// 桌面小组件课表与天气数据同步服务
class WidgetSyncService {
  WidgetSyncService({
    this.identityLoader,
    this.weatherLoader,
    this.upcomingMinutesLoader,
    this.saveData,
    this.notifyWidget,
  });
  static final WidgetSyncService instance = WidgetSyncService();
  final Future<String> Function()? identityLoader;
  final Future<WeatherSummary> Function(bool force)? weatherLoader;
  final Future<int> Function()? upcomingMinutesLoader;
  final Future<void> Function(String key, Object? value)? saveData;
  final Future<void> Function()? notifyWidget;
  int _requested = 0;
  int _publishedGeneration = 0;
  Future<void>? _localInFlight;
  Future<void>? _weatherInFlight;

  Future<String> _identity() async {
    if (identityLoader != null) return identityLoader!();
    final active = JwglAuth.instance.activeAccount;
    if (active.isNotEmpty) return active;
    return SessionStore().loadUsername();
  }

  Future<void> _write<T>(String key, T value) async {
    if (saveData != null) {
      await saveData!(key, value);
    } else {
      await HomeWidget.saveWidgetData<T>(key, value);
    }
  }

  Future<void> _save<T>(String key, T value) async {
    if (_publishedGeneration != _requested) throw const _StaleWidgetUpdate();
    await _write<T>(key, value);
  }

  Future<void> _notify() async {
    if (notifyWidget != null) {
      await notifyWidget!();
    } else {
      await notifyAndroidWidgets();
    }
  }

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static const String androidWidgetProvider = 'TodayScheduleWidgetProvider';
  static const String androidCompactWidgetProvider =
      'TodayCompactWidgetProvider';

  /// 通知 4×2 与 4×1 两个原生小组件刷新（只放了其中一种尺寸时也能收到更新）。
  static Future<void> notifyAndroidWidgets() async {
    if (!isSupported) return;
    for (final name in const <String>[
      androidWidgetProvider,
      androidCompactWidgetProvider,
    ]) {
      await HomeWidget.updateWidget(name: name, androidName: name);
    }
  }

  /// 把一次有效的天气摘要写入原生共享存储（由 `WidgetSyncService` 和设置页共用）。
  static Future<void> writeWeatherSummary(
    WeatherSummary weather, {
    Future<void> Function(String key, Object? value)? writer,
    int? syncedAtMs,
  }) async {
    if (writer == null && !isSupported) return;
    Future<void> put<T>(String key, T value) async {
      if (writer != null) {
        await writer(key, value);
      } else {
        await HomeWidget.saveWidgetData<T>(key, value);
      }
    }

    await put<bool>('weather_has_rain', weather.hasRainOrSnow);
    await put<String>('weather_time_window', weather.rainTimeWindow);
    await put<String>('weather_probability', weather.probabilityText);
    await put<String>('weather_umbrella_advice', weather.umbrellaAdvice);
    await put<String>('weather_temp_range', weather.tempRange);
    await put<String>('weather_icon_type', weather.iconType);
    if (syncedAtMs != null) {
      await put<String>('weather_source', '中国天气网');
      await put<int>('weather_synced_at', syncedAtMs);
      await put<String>('weather_last_error', '');
    }
  }

  Future<int> _loadUpcomingMinutes() async {
    if (upcomingMinutesLoader != null) {
      return (await upcomingMinutesLoader!()).clamp(0, 120);
    }
    if (isSupported) {
      try {
        final raw = await HomeWidget.getWidgetData<int>(
          'widget_upcoming_minutes',
        );
        if (raw != null) return raw.clamp(0, 120);
      } catch (_) {}
    }
    try {
      final entry = await CacheStore.read('widget_appearance_v1');
      final decoded = WidgetAppearance.decode(entry?.data);
      if (decoded != null) return decoded.effectiveUpcoming;
    } catch (_) {}
    return WidgetAppearance.defaults.effectiveUpcoming;
  }

  /// Local data publishes first. Background entry points can keep their isolate
  /// alive for the independently bounded weather update.
  Future<void> syncTodayWidget({
    bool forceWeather = false,
    bool awaitWeather = false,
  }) async {
    if (!isSupported && saveData == null && notifyWidget == null) return;
    _requested++;
    _localInFlight ??= _drainLocal().whenComplete(() => _localInFlight = null);
    final local = _localInFlight!;
    await local;
    _weatherInFlight ??= _syncWeather(forceWeather)
        .whenComplete(() => _weatherInFlight = null);
    if (awaitWeather) await _weatherInFlight;
  }

  Future<void> _drainLocal() async {
    var completed = -1;
    while (completed != _requested) {
      final generation = _requested;
      await _syncLocal(generation);
      completed = generation;
    }
  }

  Future<void> _syncWeather(bool force) async {
    try {
      final weather =
          await (weatherLoader?.call(force) ??
                  WeatherService.instance.getTodayWeather(forceRefresh: force))
              // 后台 isolate 是冷启动，DNS + TLS 建连比前台慢，
              // 8 秒偶尔不够，失败一次就会被当成「没有天气」
              .timeout(const Duration(seconds: 12));
      // 离线兜底数据会把上一次的有效天气覆盖成「暂无气象信息」，
      // 宁可显示几小时前的旧数据，也不要显示占位符。
      if (weather.isFallback) {
        debugPrint('[WidgetSyncService] 天气取到兜底值，保留上一次的数据');
        return;
      }
      await writeWeatherSummary(
        weather,
        writer: _write,
        syncedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      await _notify();
    } catch (e) {
      debugPrint('[WidgetSyncService] 天气稍后更新，保留已发布课表和待办: $e');
    }
  }

  static const List<String> _weekdays = <String>[
    '周一',
    '周二',
    '周三',
    '周四',
    '周五',
    '周六',
    '周日',
  ];

  /// 同步刷新桌面小组件（获取最新天气、课表/明日预告与待办，并通知 Android RemoteViews 更新）
  Future<void> _syncLocal(int generation) async {
    try {
      final now = DateTime.now();
      final username = await _identity();
      final upcomingMinutes = await _loadUpcomingMinutes();

      // 1. 获取当前学期与教学周（已加载校历但处于学期外时返回 null，不能硬退回第 1 周）
      final calendarService = CalendarService.instance;
      if (calendarService.calendar == null) {
        await calendarService.load(refreshRemote: false);
      }
      final activeTerm = calendarService.currentTerm;
      final int? currentWeek = activeTerm != null
          ? calendarService.currentWeek
          : 1;
      final totalWeeks = activeTerm?.totalWeeks ?? 20;

      // 2. 计算日期与周次文本
      final weekText = activeTerm == null
          ? '第 ${currentWeek ?? 1} 周'
          : currentWeek == null
          ? (now.isBefore(activeTerm.week1Monday) ? '开学前' : '假期中')
          : '第 $currentWeek 周';
      final dateText = DateFmt.mdCn(now);
      final weekdayIndex = now.weekday - 1; // 0 = 周一 ... 6 = 周日
      final weekdayText = _weekdays[weekdayIndex.clamp(0, 6)];

      // 3. 读取本地课表并筛选今日课程（未登录直接空课表，避免串号）
      final snapshot = username.isEmpty
          ? null
          : await CourseRepository.loadCache(username: username);
      final allCourses = snapshot?.courses ?? <Course>[];
      final themeMap = buildCourseThemeMap(allCourses);

      final todayCourses = currentWeek == null
          ? <Course>[]
          : (allCourses.where((c) {
              return c.day == weekdayIndex && c.activeInWeek(currentWeek);
            }).toList()..sort((a, b) => a.start.compareTo(b.start)));

      // 4. 智能判断：今天没课（或今天课程全部已结束）时，自动转为展示下一次上课那天的课程
      int daysAhead = 0;
      List<Course> displayCourses = todayCourses;

      final allPastToday =
          todayCourses.isNotEmpty &&
          todayCourses.every(
            (c) =>
                _computeStatus(
                  now,
                  c.start,
                  c.span,
                  upcomingMinutes: upcomingMinutes,
                ).status ==
                'past',
          );

      if (todayCourses.isEmpty || allPastToday) {
        for (int offset = 1; offset <= 14; offset++) {
          final targetDate = DateTime(now.year, now.month, now.day + offset);
          final targetWeekdayIndex = targetDate.weekday - 1; // 0..6
          final int? targetWeek = activeTerm != null
              ? activeTerm.weekFor(targetDate)
              : ((currentWeek ?? 1) + ((offset + now.weekday - 1) ~/ 7));
          if (targetWeek == null || targetWeek < 1 || targetWeek > totalWeeks) {
            continue;
          }

          final targetCourses = allCourses.where((c) {
            return c.day == targetWeekdayIndex && c.activeInWeek(targetWeek);
          }).toList()..sort((a, b) => a.start.compareTo(b.start));

          if (targetCourses.isNotEmpty) {
            daysAhead = offset;
            displayCourses = targetCourses;
            break;
          }
        }
      }

      final scheduleTitle = daysAhead == 0
          ? '今日课表'
          : (daysAhead == 1 ? '明日' : '$daysAhead天后');

      // 5. 解析课程状态与时间区间
      final courseListJson = <Map<String, dynamic>>[];
      for (final c in displayCourses) {
        final theme = themeMap[c.name] ?? themeForCourse(c.name);
        final startSection = c.start + 1;
        final endSection = c.start + c.span;
        final periodText =
            '第 $startSection${c.span > 1 ? "-$endSection" : ""} 节';
        final timeRange = JwglSchedule.rangeOf(c.start, c.span) ?? '';

        String status;
        String statusTag;

        if (daysAhead > 0) {
          status = 'upcoming';
          statusTag = '';
        } else {
          final statusInfo = _computeStatus(
            now,
            c.start,
            c.span,
            upcomingMinutes: upcomingMinutes,
          );
          status = statusInfo.status;
          statusTag = statusInfo.tag;
        }

        final linkUri = Uri(scheme: 'litang', host: 'schedule').toString();

        final startMin = JwglSchedule.startMinuteOf(c.start);
        final endMin = JwglSchedule.endMinuteOf(c.start, c.span);

        courseListJson.add(<String, dynamic>{
          'name': c.name,
          'period': periodText,
          'time': timeRange,
          'room': c.room.isEmpty ? '待定教室' : c.room,
          'teacher': c.teacher ?? '',
          // 原生层（WidgetData / TodayScheduleWidgetService）靠这两个值渲染时现算
          // 状态、隐藏已上完的课、算「今日还剩几节」。只写 `time` 文本的话，
          // 这里就成了「两种 schema」：Dart 写的不带分钟，原生推演写的带，
          // 于是没跑过推演时 4×1 卡片会把有课的一天显示成「今日已无课」。
          'startMin': ?startMin,
          'endMin': ?endMin,
          'accentColor':
              '#${theme.accent.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
          'bgColor':
              '#${theme.bg.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
          'textColor':
              '#${theme.text.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
          'status': status,
          'statusTag': statusTag,
          'linkUri': linkUri,
        });
      }

      // 6. 整合待办事项（一网畅学待办 + 学习通作业）
      final todos =
          (username.isEmpty
              ? null
              : await LifeCache.readTodos(username: username)) ??
          <LmsTodo>[];

      final cxData =
          (username.isEmpty ? null : await ChaoxingCache.read(username)) ??
          const ChaoxingCacheData(courses: [], works: [], activities: []);

      final activeCxWorks = cxData.works
          .where((w) => !w.finished && !w.expired)
          .toList();

      final todoListJson = <Map<String, dynamic>>[];

      // 转换一网畅学待办
      for (final t in todos) {
        final ddl = t.deadline;
        final diff = ddl?.difference(now);
        final isPast = diff != null && diff.isNegative;
        final isUrgent = diff != null && !isPast && diff.inHours < 24;
        final isNear = diff != null && !isPast && diff.inDays < 3;
        final ddlText = formatDeadlineText(ddl, now);

        final linkUri = Uri(
          scheme: 'litang',
          host: 'todo',
          queryParameters: <String, String>{
            'kind': 'tron',
            'id': t.id.toString(),
            'courseId': t.courseId.toString(),
            'title': t.title,
            'courseName': t.courseName,
            'type': t.type,
          },
        ).toString();

        todoListJson.add(<String, dynamic>{
          'name': t.title,
          'period': ddlText,
          'time': ddlText,
          'room': CourseName.clean(t.courseName),
          'teacher': '一网畅学 · ${t.typeLabel}',
          'accentColor': _colorHex(AppPalette.light.info),
          'status': isPast
              ? 'past'
              : (isUrgent ? 'urgent' : (isNear ? 'near' : 'normal')),
          'statusTag': '',
          'deadlineMs': ddl?.millisecondsSinceEpoch ?? 9999999999999,
          'linkUri': linkUri,
        });
      }

      // 转换学习通作业
      for (final w in activeCxWorks) {
        final ddl = w.dueAt;
        final diff = ddl?.difference(now);
        final isPast = (diff != null && diff.isNegative) || w.expired;
        final isUrgent = diff != null && !isPast && diff.inHours < 24;
        final isNear = diff != null && !isPast && diff.inDays < 3;
        final ddlText = formatDeadlineText(ddl, now, raw: w.deadline);

        final linkUri = Uri(
          scheme: 'litang',
          host: 'todo',
          queryParameters: <String, String>{
            'kind': 'cx',
            'workId': w.workId,
            'title': w.title,
            'courseName': w.courseName,
            'taskUrl': w.taskUrl,
            'deadline': w.deadline,
            'deadlineAt': w.dueAt?.toIso8601String() ?? '',
            'fetchedAt': w.fetchedAt?.toIso8601String() ?? '',
            'statusText': w.statusText,
            'expired': w.expired.toString(),
          },
        ).toString();

        todoListJson.add(<String, dynamic>{
          'name': w.title,
          'period': ddlText,
          'time': ddlText,
          'room': CourseName.clean(w.courseName),
          'teacher': '学习通 · 作业',
          'accentColor': _colorHex(AppPalette.light.usstRed),
          'status': isPast
              ? 'past'
              : (isUrgent ? 'urgent' : (isNear ? 'near' : 'normal')),
          'statusTag': '',
          'deadlineMs': ddl?.millisecondsSinceEpoch ?? 9999999999999,
          'linkUri': linkUri,
        });
      }

      // 待办按截止时间升序排序（最紧急的排在最前）
      todoListJson.sort(
        (a, b) => (a['deadlineMs'] as int).compareTo(b['deadlineMs'] as int),
      );

      if (generation != _requested) return;
      if (await _identity() != username) {
        _requested++;
        return;
      }
      _publishedGeneration = generation;

      // 8. 保存数据至 SharedPreferences 供 Android AppWidget 读取
      await _save<String>('today_week_text', weekText);
      await _save<String>('today_date_text', dateText);
      await _save<String>('today_weekday_text', weekdayText);

      // 准备全学期课程数据供 Android 原生层离线跨天推演
      final week1MondayStr = activeTerm != null
          ? DateFmt.ymd(activeTerm.week1Monday)
          : '';

      final semesterAllCoursesList = <Map<String, dynamic>>[];
      for (final c in allCourses) {
        final theme = themeMap[c.name] ?? themeForCourse(c.name);
        semesterAllCoursesList.add(<String, dynamic>{
          'name': c.name,
          'day': c.day,
          'start': c.start,
          'span': c.span,
          'room': c.room,
          'teacher': c.teacher ?? '',
          'weeks': c.weeks,
          'accentColor':
              '#${theme.accent.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
          'bgColor':
              '#${theme.bg.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
          'textColor':
              '#${theme.text.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}',
        });
      }

      // 课表与下一次上课预告
      await _save<bool>('schedule_is_tomorrow', daysAhead == 1);
      await _save<int>('schedule_days_ahead', daysAhead);
      await _save<String>('schedule_title_text', scheduleTitle);
      // 条数以 `courses_json` 的长度为准（原生层自己数），不再单独写一份
      await _save<String>('courses_json', jsonEncode(courseListJson));

      // 作息时间让原生层直接用这里的，别再各自维护一份（曾经因为原生表
      // 还是 50 分钟一节的旧作息，小组件显示的时间和主课表对不上）。
      // 与教学周无关，所以不放进下面的 if。
      await _save<String>(
        'semester_period_times_json',
        jsonEncode(JwglSchedule.periodStrings),
      );

      // 原生离线跨天推演数据：未登录、无课或缺少学期首周一时显式清空，避免登出后仍残留旧账号课表
      if (week1MondayStr.isNotEmpty && allCourses.isNotEmpty) {
        await _save<String>('semester_week1_monday', week1MondayStr);
        await _save<int>('semester_total_weeks', totalWeeks);
        await _save<String>(
          'semester_all_courses_json',
          jsonEncode(semesterAllCoursesList),
        );
      } else {
        await _save<String>('semester_week1_monday', '');
        await _save<String>('semester_all_courses_json', '[]');
      }

      // 待办作业
      await _save<String>('todos_json', jsonEncode(todoListJson));

      // 9. 通知原生组件更新
      if (generation != _requested) return;
      await _notify();

      debugPrint(
        '[WidgetSyncService] 桌面小组件已同步刷新 (课表数: ${displayCourses.length}, 标题: $scheduleTitle, 待办数: ${todoListJson.length})',
      );
    } on _StaleWidgetUpdate {
      // A newer request will publish from the serialized local refresh loop.
    } catch (e, stack) {
      debugPrint('[WidgetSyncService] 刷新小组件失败: $e\n$stack');
    }
  }

  static String _colorHex(Color color) =>
      '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';

  @visibleForTesting
  static ({String status, String tag}) computeCourseStatus(
    DateTime now,
    int start,
    int span, {
    int upcomingMinutes = 45,
  }) => _computeStatus(now, start, span, upcomingMinutes: upcomingMinutes);

  static ({String status, String tag}) _computeStatus(
    DateTime now,
    int start,
    int span, {
    int upcomingMinutes = 45,
  }) {
    final startMinute = JwglSchedule.startMinuteOf(start);
    final endMinute = JwglSchedule.endMinuteOf(start, span);
    if (startMinute == null || endMinute == null) {
      return (status: 'upcoming', tag: '');
    }

    final nowMinute = now.hour * 60 + now.minute;
    if (nowMinute > endMinute) {
      return (status: 'past', tag: '已结课');
    }

    if (nowMinute >= startMinute) {
      final remaining = endMinute - nowMinute;
      return (status: 'ongoing', tag: '进行中 (剩${remaining}m)');
    }

    final diffToStart = startMinute - nowMinute;
    if (upcomingMinutes > 0 &&
        diffToStart <= upcomingMinutes &&
        diffToStart > 0) {
      return (status: 'upcoming', tag: '距上课${diffToStart}m');
    }

    return (status: 'upcoming', tag: '');
  }

  /// 统一将待办截止时间转换为倒计时文本（如“剩 5 小时”、“剩 3 天”），避免显示绝对日期
  static String formatDeadlineText(
    DateTime? ddl,
    DateTime now, {
    String raw = '',
  }) {
    if (ddl == null) {
      if (raw.isNotEmpty) {
        if (raw.contains('已截止') || raw.contains('已逾期') || raw.contains('已结束')) {
          return '已截止';
        }
        return raw;
      }
      return '暂无截止';
    }

    final diff = ddl.difference(now);
    if (diff.isNegative) {
      return '已截止';
    }
    if (diff.inMinutes < 60) {
      final m = diff.inMinutes;
      return '剩 ${m <= 0 ? 1 : m} 分钟';
    }
    if (diff.inHours < 24) {
      return '剩 ${diff.inHours} 小时';
    }
    return '剩 ${diff.inDays} 天';
  }
}

class _StaleWidgetUpdate implements Exception {
  const _StaleWidgetUpdate();
}
