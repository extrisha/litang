import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/models.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_refresh.dart';
import '../../../data/jwc/exam_schedule.dart';
import '../../../data/jwc/jwgl_schedule.dart';
import '../models/course_theme.dart';

/// 一页（一周）需要的课表数据。
///
/// 按周惰性构造：只有真正被 `PageView` 构建的页才会去算主题色，
/// 不会为了翻页把 20 周全部预先算好。
class WeekPage {
  const WeekPage({
    required this.week,
    required this.courses,
    required this.themeMap,
    required this.isCurrentWeek,
    this.exams = const <ScheduledExam>[],
  });

  final int week;

  /// 该周生效的课程（已按 `activeInWeek` 过滤）。
  final List<Course> courses;

  /// 该周映射进课表网格的考试安排。
  final List<ScheduledExam> exams;

  final Map<String, CourseTheme> themeMap;

  /// 是否「本周」。只有本周才画当前节次高亮和今天列高亮——
  /// 否则拖拽时相邻那一页也会被画上红带，看起来就是「高亮漂到别的周」。
  final bool isCurrentWeek;
}

/// 课表主网格：吸顶星期表头 + 左侧节次列固定，只有右侧课程区左右翻页。
class ScheduleGrid extends StatelessWidget {
  const ScheduleGrid({
    super.key,
    required this.weekCount,
    required this.pageOf,
    this.pageController,
    required this.onPageChanged,
    required this.activePeriod,
    this.currentMinute,
    required this.dateForDay,
    required this.displayedWeek,
    required this.currentWeek,
    required this.isToday,
    required this.onRefresh,
    required this.onCourseTap,
    required this.onCourseLongPress,
    this.onExamTap,
    this.onExamLongPress,
    this.jumpAnimation,
    this.jumpFromWeek,
    this.jumpDirection = 0,
    this.periodWidth = 34.0,
    this.headerHeight = 38.0,
  });

  /// 总周数（1..weekCount）。
  final int weekCount;

  /// 按周取数据；只对实际构建的页调用。
  final WeekPage Function(int week) pageOf;
  final PageController? pageController;
  final ValueChanged<int> onPageChanged;

  /// 跨多周跳转时的双向滑入淡入动画（由 `TodayPage` 驱动）。
  final Animation<double>? jumpAnimation;
  final int? jumpFromWeek;
  final int jumpDirection;

  /// 当前节次；只有本周页会用（见 [WeekPage.isCurrentWeek]）。
  final int? activePeriod;

  /// 当前分钟（0 点起算）；仅纯考试周的本周页用来绘制当前时刻指示线。
  final int? currentMinute;

  /// 有课就展示周末列。按**这一页自己**判断（见 [visibleDaysOf]）。

  final DateTime? Function(int week, int dayIndex) dateForDay;
  final RefreshCallback onRefresh;
  final void Function(Course course) onCourseTap;
  final void Function(Course course) onCourseLongPress;
  final void Function(ScheduledExam exam)? onExamTap;
  final void Function(ScheduledExam exam)? onExamLongPress;
  final double periodWidth;
  final double headerHeight;

  /// 表头显示哪一周的日期（跟随当前翻到的页）。
  final int displayedWeek;

  /// 本周是第几周（表头「今天」高亮用）。
  final int currentWeek;

  /// 某天是不是今天（只有本周页会用到）。
  final bool Function(int dayIndex) isToday;

  static const List<String> dayNames = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];

  static String formatTeacher(String? raw) {
    if (raw == null || raw.trim().isEmpty) return '';
    final trimmed = raw.trim();
    final parts = trimmed
        .split(RegExp(r'[,，;；/、\s]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '';
    if (parts.length == 1) return parts.first;
    return '${parts.first}等';
  }

  /// 纯考试周：当周没有常规课程且存在考试安排。
  static bool isExamOnlyWeek(WeekPage page) =>
      page.courses.isEmpty && page.exams.isNotEmpty;

  /// 某一周要展示哪几天。
  ///
  /// 按**这一周自己**有没有周末课判断：本周只有工作日就只显示 5 列，
  /// 某周周六有课就为那一页展开周六。列数变化不会让整表跳动——
  /// `dayWidth = (可用宽 - 节次列) / 列数`，一页的总宽度恒等于
  /// `可用宽 - 节次列`，变的只是列宽。
  static List<int> visibleDaysOf(
    List<Course> courses, {
    List<ScheduledExam> exams = const <ScheduledExam>[],
  }) {
    final hasSat =
        courses.any((c) => c.day == 5) || exams.any((e) => e.day == 5);
    final hasSun =
        courses.any((c) => c.day == 6) || exams.any((e) => e.day == 6);
    return <int>[
      if (hasSun) 6, // 周日置于周一左侧
      0,
      1,
      2,
      3,
      4, // 周一至周五
      if (hasSat) 5, // 周六置于周五右侧
    ];
  }

  Size _textSize(
    BuildContext context,
    String text,
    TextStyle style, {
    double maxWidth = double.infinity,
  }) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: DefaultTextStyle.of(context).style.merge(style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: maxWidth);
    final size = painter.size;
    painter.dispose();
    return size;
  }

  static (double, TextScaler, String?)? _cachedPeriodKey;
  static Size? _cachedPeriodSize;

  Size _periodCellSize(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final family = DefaultTextStyle.of(context).style.fontFamily;
    final key = (periodWidth, scaler, family);
    if (_cachedPeriodKey == key && _cachedPeriodSize != null) {
      return _cachedPeriodSize!;
    }
    var width = periodWidth;
    var height = 40.0;
    for (final period in JwglSchedule.periods) {
      final number = _textSize(
        context,
        '${period.period}',
        const TextStyle(
          fontSize: AppType.caption2,
          fontWeight: FontWeight.w700,
        ),
      );
      final start = _textSize(
        context,
        period.start,
        const TextStyle(fontSize: AppType.micro),
      );
      final end = _textSize(
        context,
        period.end,
        const TextStyle(fontSize: AppType.micro),
      );
      // 时间保持完整一行；字号变大时扩展节次列及行高，课表仍可纵向滚动。
      width = math.max(
        width,
        math.max(number.width + 8, math.max(start.width, end.width)) + 4.6,
      );
      height = math.max(
        height,
        number.height + start.height + end.height + 6.5,
      );
    }
    final result = Size(width.ceilToDouble(), height.ceilToDouble());
    _cachedPeriodKey = key;
    _cachedPeriodSize = result;
    return result;
  }

  double _dayHeaderHeight(
    BuildContext context,
    List<int> visibleDays,
    double dayWidth,
  ) {
    var height = headerHeight;
    for (final day in visibleDays) {
      final today = displayedWeek == currentWeek && isToday(day);
      final label = _textSize(
        context,
        '周${dayNames[day]}',
        TextStyle(
          fontSize: AppType.caption1,
          fontWeight: today ? FontWeight.w700 : FontWeight.w600,
        ),
        maxWidth: math.max(1, dayWidth - 0.5 - (today ? 12 : 0)),
      );
      final date = dateForDay(displayedWeek, day);
      final dateHeight = date == null
          ? 0.0
          : _textSize(
              context,
              '${date.month}/${date.day}',
              TextStyle(
                fontSize: AppType.micro,
                fontWeight: today ? FontWeight.w600 : FontWeight.w400,
              ),
              maxWidth: math.max(1, dayWidth - 0.5),
            ).height;
      height = math.max(height, label.height + dateHeight + 9.5);
    }
    return height.ceilToDouble();
  }

  _ExamAxisMetrics _examAxisMetrics(
    BuildContext context, {
    required ExamTimeAxis axis,
    required double viewportHeight,
    required Size periodCellSize,
  }) {
    final labelSize = _textSize(
      context,
      '08:00',
      const TextStyle(
        fontSize: AppType.micro,
        fontWeight: FontWeight.w600,
        fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
      ),
    );
    final labelHeight = labelSize.height;
    final axisInset = math.max(10.0, (labelHeight / 2 + 3.0).ceilToDouble());
    final minHourHeight = math.max(58.0, periodCellSize.height * 1.15);
    final maxHourHeight = math.max(minHourHeight, 108.0);
    final fitHeight =
        (viewportHeight - 1.0 - axisInset * 2) / math.max(1, axis.hourCount);
    final hourHeight = fitHeight.clamp(minHourHeight, maxHourHeight);
    final totalHeight = axisInset * 2 + axis.hourCount * hourHeight;
    return _ExamAxisMetrics(
      hourHeight: hourHeight,
      axisInset: axisInset,
      totalHeight: totalHeight,
      labelHeight: labelHeight,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 课程块配色是数据（16 套莫兰迪色），深色下取派生出来的那一套
    final brightness = Theme.of(context).brightness;
    // 表头固定不动，但它的列集合要跟"当前显示的那一页"一致，
    // 否则列宽对不上。
    final displayedPage = pageOf(displayedWeek);
    final visibleDays = visibleDaysOf(
      displayedPage.courses,
      exams: displayedPage.exams,
    );
    final isExamMode = isExamOnlyWeek(displayedPage);
    final examAxis = isExamMode
        ? ExamTimeAxis.fromExams(displayedPage.exams)
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth;
        final availableHeight = constraints.maxHeight;

        // 单元格横向宽度均分（根据可见星期数 5~7 动态伸缩，充满屏幕）
        final periodCellSize = _periodCellSize(context);
        final columnWidth = periodCellSize.width;
        final dayWidth = (availableWidth - columnWidth) / visibleDays.length;
        final dayHeaderHeight = _dayHeaderHeight(
          context,
          visibleDays,
          dayWidth,
        );

        // 课表视口净高度（扣除顶部固定星期栏高度）
        final viewportHeight = availableHeight - dayHeaderHeight;

        // 让第十一节课与第十二节课的分界线与底部导航栏齐平：rowHeight * 11 = viewportHeight
        final rowHeight = math.max(
          (viewportHeight - 1.0) / 11.0,
          periodCellSize.height,
        );

        final examMetrics = examAxis == null
            ? null
            : _examAxisMetrics(
                context,
                axis: examAxis,
                viewportHeight: viewportHeight,
                periodCellSize: periodCellSize,
              );

        // 纯考试周使用自适应连续时间轴总高度；常规/混合周保持 13 节高度不变。
        final totalGridHeight = examMetrics?.totalHeight ?? 13 * rowHeight;

        return Column(
          children: <Widget>[
            // 顶部固定星期表头 (吸顶固定，横向与每一列精确对齐)
            Row(
              children: <Widget>[
                Container(
                  width: columnWidth,
                  height: dayHeaderHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p.bg,
                    border: Border(
                      top: BorderSide(color: p.divider, width: 0.6),
                      bottom: BorderSide(color: p.divider),
                      right: BorderSide(color: p.divider, width: 0.6),
                    ),
                  ),
                  child: Text(
                    isExamMode ? '时间' : '节次',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                for (final dayIndex in visibleDays)
                  _buildDayHeaderCell(
                    context,
                    dayIndex,
                    dayWidth,
                    dayHeaderHeight,
                  ),
              ],
            ),
            // 垂直滚动区域：左侧轴列与右侧网格同属同一垂直滚动视图，彻底修复不同步 bug
            Expanded(
              child: AppRefreshView(
                onRefresh: onRefresh,
                child: SingleChildScrollView(
                  physics: kAppListPhysics,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      // 左侧节次 / 钟表时间轴列 (随课表整体上下滚动)
                      RepaintBoundary(
                        child: AnimatedSwitcher(
                          duration: AppMotion.of(context, AppMotion.quick),
                          switchInCurve: AppMotion.standard,
                          switchOutCurve: AppMotion.standard,
                          child: examAxis != null && examMetrics != null
                              ? _buildExamTimeAxisColumn(
                                  context,
                                  key: ValueKey<String>(
                                    'exam:${examAxis.startMinute}-${examAxis.endMinute}',
                                  ),
                                  axis: examAxis,
                                  metrics: examMetrics,
                                  columnWidth: columnWidth,
                                  currentMinute: displayedPage.isCurrentWeek
                                      ? currentMinute
                                      : null,
                                )
                              : KeyedSubtree(
                                  key: const ValueKey<String>('period'),
                                  child: _buildPeriodNumbersColumn(
                                    context,
                                    activePeriod,
                                    rowHeight,
                                    totalGridHeight,
                                    columnWidth,
                                  ),
                                ),
                        ),
                      ),
                      // 右侧课程/考试网格：只有这一块左右翻页，左侧轴列与表头不动
                      Semantics(
                        container: true,
                        explicitChildNodes: true,
                        label: '第$displayedWeek周课表网格',
                        child: SizedBox(
                          width: dayWidth * visibleDays.length,
                          height: totalGridHeight,
                          child: _buildPagedGrid(
                            context,
                            availableWidth: availableWidth,
                            viewportHeight: viewportHeight,
                            periodCellSize: periodCellSize,
                            columnWidth: columnWidth,
                            rowHeight: rowHeight,
                            brightness: brightness,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildPagedGrid(
    BuildContext context, {
    required double availableWidth,
    required double viewportHeight,
    required Size periodCellSize,
    required double columnWidth,
    required double rowHeight,
    required Brightness brightness,
  }) {
    final currentLayer = RepaintBoundary(
      child: _buildWeekLayer(
        context,
        page: pageOf(displayedWeek),
        availableWidth: availableWidth,
        viewportHeight: viewportHeight,
        periodCellSize: periodCellSize,
        columnWidth: columnWidth,
        rowHeight: rowHeight,
        brightness: brightness,
      ),
    );

    final anim = jumpAnimation;
    final fromWeek = jumpFromWeek;
    final Widget content;
    if (anim == null || fromWeek == null || jumpDirection == 0) {
      content = currentLayer;
    } else {
      final curved = anim.drive(CurveTween(curve: AppMotion.standard));
      final outgoingLayer = anim.isCompleted
          ? null
          : RepaintBoundary(
              child: _buildWeekLayer(
                context,
                page: pageOf(fromWeek),
                availableWidth: availableWidth,
                viewportHeight: viewportHeight,
                periodCellSize: periodCellSize,
                columnWidth: columnWidth,
                rowHeight: rowHeight,
                brightness: brightness,
              ),
            );

      content = ClipRect(
        child: Stack(
          children: <Widget>[
            if (!anim.isCompleted && outgoingLayer != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: SlideTransition(
                    position: curved.drive(
                      Tween<Offset>(
                        begin: Offset.zero,
                        end: Offset(-jumpDirection * 0.25, 0),
                      ),
                    ),
                    child: FadeTransition(
                      opacity: curved.drive(
                        Tween<double>(begin: 1.0, end: 0.0),
                      ),
                      child: outgoingLayer,
                    ),
                  ),
                ),
              ),
            Positioned.fill(
              child: SlideTransition(
                position: curved.drive(
                  Tween<Offset>(
                    begin: Offset(jumpDirection * 0.25, 0),
                    end: Offset.zero,
                  ),
                ),
                child: FadeTransition(opacity: curved, child: currentLayer),
              ),
            ),
          ],
        ),
      );
    }

    return _HorizontalSwipeDetector(
      canSwipeLeft: displayedWeek < weekCount,
      canSwipeRight: displayedWeek > 1,
      onSwipeLeft: () {
        if (displayedWeek < weekCount) {
          onPageChanged(displayedWeek);
        }
      },
      onSwipeRight: () {
        if (displayedWeek > 1) {
          onPageChanged(displayedWeek - 2);
        }
      },
      child: content,
    );
  }

  Widget _buildWeekLayer(
    BuildContext context, {
    required WeekPage page,
    required double availableWidth,
    required double viewportHeight,
    required Size periodCellSize,
    required double columnWidth,
    required double rowHeight,
    required Brightness brightness,
  }) {
    final p = context.palette;
    // 每一页按**自己这周**的周末课/周末考试决定列集合
    final pageDays = visibleDaysOf(page.courses, exams: page.exams);
    final pageDayWidth = (availableWidth - columnWidth) / pageDays.length;
    final pageExamOnly = isExamOnlyWeek(page);

    // 按星期分桶计算同日重叠考试水平分栏
    final examsByDay = <int, List<ScheduledExam>>{};
    for (final exam in page.exams) {
      if (pageDays.contains(exam.day)) {
        (examsByDay[exam.day] ??= <ScheduledExam>[]).add(exam);
      }
    }

    if (pageExamOnly) {
      final axis = ExamTimeAxis.fromExams(page.exams);
      final metrics = _examAxisMetrics(
        context,
        axis: axis,
        viewportHeight: viewportHeight,
        periodCellSize: periodCellSize,
      );
      final pageMinute = page.isCurrentWeek ? currentMinute : null;
      return SizedBox(
        width: pageDayWidth * pageDays.length,
        height: metrics.totalHeight,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: ExcludeSemantics(
                child: CustomPaint(
                  painter: ExamGridPainter(
                    axis: axis,
                    visibleDays: pageDays,
                    isTodayCol: (d) => page.isCurrentWeek && isToday(d),
                    dayWidth: pageDayWidth,
                    hourHeight: metrics.hourHeight,
                    axisInset: metrics.axisInset,
                    dividerColor: p.divider,
                    accentColor: p.usstRed,
                    currentMinute: pageMinute,
                  ),
                ),
              ),
            ),
            for (final entry in examsByDay.entries)
              for (final placement in layoutExamLanes(entry.value))
                () {
                  final item = placement.exam;
                  final colIndex = pageDays.indexOf(item.day);
                  final subWidth = pageDayWidth / placement.laneCount;
                  final left =
                      colIndex * pageDayWidth + placement.lane * subWidth + 1.5;
                  final width = math.max(24.0, subWidth - 3.0);
                  final top =
                      metrics.axisInset +
                      (item.startMinute - axis.startMinute) /
                          60.0 *
                          metrics.hourHeight +
                      1.5;
                  final cardHeight = math.max(
                    36.0,
                    (item.endMinute - item.startMinute) /
                            60.0 *
                            metrics.hourHeight -
                        3.0,
                  );
                  return _buildExamCard(
                    context,
                    item,
                    left: left,
                    top: top,
                    width: width,
                    cardHeight: cardHeight,
                    brightness: brightness,
                  );
                }(),
          ],
        ),
      );
    }

    // 只有本周页才画「当前节次」红带与今天列高亮
    final pageActive = page.isCurrentWeek ? activePeriod : null;
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: ExcludeSemantics(
            child: CustomPaint(
              painter: GridPainter(
                periods: JwglSchedule.periodCount,
                activePeriod: pageActive,
                visibleDays: pageDays,
                isTodayCol: (d) => page.isCurrentWeek && isToday(d),
                dayWidth: pageDayWidth,
                rowHeight: rowHeight,
                dividerColor: p.divider,
                accentColor: p.usstRed,
              ),
            ),
          ),
        ),
        for (final course in page.courses)
          if (pageDays.contains(course.day))
            _buildCourseCard(
              course,
              pageDayWidth,
              rowHeight,
              pageDays.indexOf(course.day),
              page.themeMap[course.name] ??
                  themeForCourse(course.name, brightness: brightness),
              brightness,
            ),
        for (final entry in examsByDay.entries)
          for (final placement in layoutExamLanes(entry.value))
            () {
              final item = placement.exam;
              final colIndex = pageDays.indexOf(item.day);
              final subWidth = pageDayWidth / placement.laneCount;
              final left =
                  colIndex * pageDayWidth + placement.lane * subWidth + 1.5;
              final width = math.max(24.0, subWidth - 3.0);
              final mapped = examPeriodSpan(item.startMinute, item.endMinute);
              final top = mapped.startOffset * rowHeight + 1.5;
              final cardHeight = math.max(34.0, mapped.span * rowHeight - 3.5);
              return _buildExamCard(
                context,
                item,
                left: left,
                top: top,
                width: width,
                cardHeight: cardHeight,
                brightness: brightness,
              );
            }(),
      ],
    );
  }

  Widget _buildDayHeaderCell(
    BuildContext context,
    int dayIndex,
    double dayWidth,
    double cellHeight,
  ) {
    final p = context.palette;
    // 表头固定不动，但日期要跟着当前显示的周走
    final isT = displayedWeek == currentWeek && isToday(dayIndex);
    final date = dateForDay(displayedWeek, dayIndex);
    final dateStr = date != null ? '${date.month}/${date.day}' : '';

    return Expanded(
      child: AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.standard,
        height: cellHeight,
        padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
        decoration: BoxDecoration(
          color: isT ? p.redWash : p.bg,
          border: Border(
            top: BorderSide(color: p.divider, width: 0.6),
            bottom: BorderSide(
              color: isT ? p.usstRed : p.divider,
              width: isT ? 2.5 : 1,
            ),
            right: BorderSide(color: p.divider, width: 0.5),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: isT ? AppSpace.tight : 0,
                vertical: 1,
              ),
              decoration: isT
                  ? BoxDecoration(
                      color: p.usstRed,
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                    )
                  : null,
              child: Text(
                '周${dayNames[dayIndex]}',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  fontWeight: isT ? FontWeight.w700 : FontWeight.w600,
                  color: isT ? Colors.white : p.textPrimary,
                ),
              ),
            ),
            if (dateStr.isNotEmpty) ...<Widget>[
              Text(
                dateStr,
                style: TextStyle(
                  fontSize: AppType.micro,
                  fontWeight: isT ? FontWeight.w600 : FontWeight.w400,
                  color: isT ? p.usstRedText : p.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildExamTimeAxisColumn(
    BuildContext context, {
    Key? key,
    required ExamTimeAxis axis,
    required _ExamAxisMetrics metrics,
    required double columnWidth,
    required int? currentMinute,
  }) {
    final p = context.palette;
    final examRole = context.skin.roleOf(AppAccentRole.exam);
    final halfColor = Color.lerp(
      examRole?.fg ?? p.warningText,
      p.textSecondary,
      0.38,
    )!;
    final showHalfLabels = metrics.hourHeight >= metrics.labelHeight * 2 + 6.0;
    final showNowBadge =
        currentMinute != null &&
        currentMinute >= axis.startMinute &&
        currentMinute <= axis.endMinute;
    final labelBoxHeight = math.max(12.0, metrics.labelHeight + 2.0);
    final nowY = showNowBadge
        ? metrics.axisInset +
              (currentMinute - axis.startMinute) / 60.0 * metrics.hourHeight
        : -100.0;

    return Container(
      key: key,
      width: columnWidth,
      height: metrics.totalHeight,
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(right: BorderSide(color: p.divider, width: 0.6)),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          for (final minute in axis.hourTicks)
            () {
              final y =
                  metrics.axisInset +
                  (minute - axis.startMinute) / 60.0 * metrics.hourHeight;
              if (showNowBadge && (y - nowY).abs() < labelBoxHeight * 0.85) {
                return const SizedBox.shrink();
              }
              return Positioned(
                left: 0,
                right: 0,
                top: y - labelBoxHeight / 2,
                height: labelBoxHeight,
                child: Align(
                  alignment: Alignment.center,
                  child: Text(
                    ExamTimeAxis.formatMinute(minute),
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: AppType.micro,
                      height: AppType.lineSingle,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                      fontFeatures: const <FontFeature>[
                        FontFeature.tabularFigures(),
                      ],
                    ),
                  ),
                ),
              );
            }(),
          if (showHalfLabels)
            for (final minute in axis.accentHalfHourTicks)
              () {
                final y =
                    metrics.axisInset +
                    (minute - axis.startMinute) / 60.0 * metrics.hourHeight;
                if (showNowBadge && (y - nowY).abs() < labelBoxHeight * 0.85) {
                  return const SizedBox.shrink();
                }
                return Positioned(
                  left: 0,
                  right: 0,
                  top: y - labelBoxHeight / 2,
                  height: labelBoxHeight,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Text(
                        ExamTimeAxis.formatMinute(minute),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: AppType.micro,
                          height: AppType.lineSingle,
                          fontWeight: FontWeight.w500,
                          color: halfColor,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                      Positioned(
                        right: 0,
                        child: Container(
                          width: 3.0,
                          height: 0.9,
                          color: halfColor.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                  ),
                );
              }(),
          if (showNowBadge)
            Positioned(
              left: 1.5,
              right: 1.5,
              top: nowY - labelBoxHeight / 2,
              height: labelBoxHeight,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.usstRed,
                  borderRadius: BorderRadius.circular(AppRadius.micro),
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.0),
                      child: Text(
                        ExamTimeAxis.formatMinute(currentMinute),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: AppType.micro,
                          height: AppType.lineSingle,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontFeatures: const <FontFeature>[
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPeriodNumbersColumn(
    BuildContext context,
    int? activePeriod,
    double rowHeight,
    double totalHeight,
    double columnWidth,
  ) {
    final p = context.palette;
    return Container(
      width: columnWidth,
      height: totalHeight,
      color: p.bg,
      child: Column(
        children: <Widget>[
          for (var period = 1; period <= JwglSchedule.periodCount; period++)
            _buildPeriodCell(
              context,
              period,
              activePeriod == period,
              rowHeight,
              columnWidth,
            ),
        ],
      ),
    );
  }

  Widget _buildPeriodCell(
    BuildContext context,
    int period,
    bool isActive,
    double rowHeight,
    double columnWidth,
  ) {
    final p = context.palette;
    final baseStyle = DefaultTextStyle.of(context).style;
    final timeStr = JwglSchedule.periodAt(period);
    final quick = AppMotion.of(context, AppMotion.quick);
    // "当前节次"是随时间自己跳的，不是用户点出来的；原来底色/序号块/文字
    // 三处一起硬切，像闪了一下。现在底色和序号块都跟着 quick 过渡。
    return AnimatedContainer(
      duration: quick,
      curve: AppMotion.standard,
      width: columnWidth,
      height: rowHeight,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: isActive ? p.redWash : p.bg,
        border: Border(
          bottom: BorderSide(color: p.divider, width: 0.5),
          right: BorderSide(color: p.divider, width: 0.6),
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          AnimatedContainer(
            duration: quick,
            curve: AppMotion.standard,
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xs,
              vertical: 0.5,
            ),
            decoration: BoxDecoration(
              color: isActive ? p.usstRed : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.micro),
            ),
            child: AnimatedDefaultTextStyle(
              duration: quick,
              curve: AppMotion.standard,
              style: baseStyle.merge(
                TextStyle(
                  fontSize: AppType.caption2,
                  fontWeight: FontWeight.w700,
                  color: isActive ? Colors.white : p.textPrimary,
                ),
              ),
              child: Text('$period'),
            ),
          ),
          if (timeStr != null) ...<Widget>[
            const SizedBox(height: 1),
            AnimatedDefaultTextStyle(
              duration: quick,
              curve: AppMotion.standard,
              style: baseStyle.merge(
                TextStyle(
                  fontSize: AppType.micro,
                  color: isActive ? p.usstRedText : p.textSecondary,
                ),
              ),
              child: Text(timeStr.start),
            ),
            AnimatedDefaultTextStyle(
              duration: quick,
              curve: AppMotion.standard,
              style: baseStyle.merge(
                TextStyle(
                  fontSize: AppType.micro,
                  color: isActive ? p.usstRedText : p.textSecondary,
                ),
              ),
              child: Text(timeStr.end),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCourseCard(
    Course course,
    double dayWidth,
    double rowHeight,
    int colIndex,
    CourseTheme theme,
    Brightness brightness,
  ) {
    final cardHeight = rowHeight * course.span - 3.5;
    final compact = course.span <= 1;
    final teacher = formatTeacher(course.teacher);
    // 深底 + 亮描边本来就像"发光"，这里用课程自己的 accent 色做成真的外发光
    // （浅色下同样加一层，只是更淡），两种模式观感一致。
    final dark = brightness == Brightness.dark;
    final radius = BorderRadius.circular(AppRadius.sm);
    final periodLabel = course.span <= 1
        ? '第${course.start + 1}节'
        : '第${course.start + 1}-${course.start + course.span}节';
    final dayLabel = course.day >= 0 && course.day < dayNames.length
        ? '周${dayNames[course.day]}'
        : '';
    final semanticParts = <String>[
      if (dayLabel.isNotEmpty) dayLabel,
      periodLabel,
      course.name,
      if (course.room.isNotEmpty) course.room,
      if (teacher.isNotEmpty) teacher,
    ];

    return Positioned(
      left: colIndex * dayWidth + 1.5,
      top: course.start * rowHeight + 1.5,
      width: dayWidth - 3.0,
      height: cardHeight,
      child: Semantics(
        label: semanticParts.join('，'),
        child: AppPressable(
          borderRadius: radius,
          onTap: () {
            unawaited(HapticFeedback.lightImpact());
            onCourseTap(course);
          },
          onLongPress: () {
            unawaited(HapticFeedback.mediumImpact());
            onCourseLongPress(course);
          },
          builder: (context, pressed) {
            final scaler = MediaQuery.textScalerOf(context);
            final titleSize = compact ? AppType.micro : AppType.caption2;
            final titleLine = scaler.scale(titleSize) * AppType.lineTight;
            final metaLine = scaler.scale(AppType.micro) * AppType.lineTight;
            final innerHeight = math.max(0.0, cardHeight - 6.0);
            final hasRoom = course.room.isNotEmpty;
            final hasTeacher = teacher.isNotEmpty;
            final hasMeta = hasRoom || hasTeacher;
            final showMeta = hasMeta && innerHeight >= titleLine + metaLine + 2;
            final showBothMeta =
                !compact &&
                hasTeacher &&
                hasRoom &&
                innerHeight >= titleLine + metaLine * 2 + 4;
            final roomMaxLines =
                !compact &&
                    innerHeight >=
                        titleLine + metaLine * (showBothMeta ? 3 : 2) + 6
                ? 2
                : 1;
            return Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 3.0,
                vertical: 3.0,
              ),
              decoration: BoxDecoration(
                color: theme.bg,
                borderRadius: radius,
                border: Border.all(color: theme.border, width: 0.7),
                boxShadow: AppShadow.tileGlow(theme.accent, dark: dark),
              ),
              child: PressScaleContent(
                pressed: pressed,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        course.name,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          // 课表格子小，两种密度各取阶梯上最低的相邻两档
                          fontSize: titleSize,
                          height: AppType.lineTight,
                          fontWeight: FontWeight.w700,
                          color: theme.text,
                        ),
                      ),
                    ),
                    if (showMeta)
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          if (showBothMeta) ...<Widget>[
                            Row(
                              children: <Widget>[
                                Icon(
                                  PhosphorIconsRegular.user,
                                  size: 8.5,
                                  color: theme.subText,
                                ),
                                const SizedBox(width: 1),
                                Expanded(
                                  child: Text(
                                    teacher,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: AppType.micro,
                                      height: AppType.lineTight,
                                      color: theme.subText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1.5),
                          ],
                          if (hasRoom)
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Icon(
                                  PhosphorIconsFill.mapPin,
                                  size: 8.5,
                                  color: theme.subText,
                                ),
                                const SizedBox(width: 1),
                                Expanded(
                                  child: Text(
                                    course.room,
                                    maxLines: roomMaxLines,
                                    softWrap: true,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: AppType.micro,
                                      height: AppType.lineTight,
                                      fontWeight: FontWeight.w600,
                                      color: theme.subText,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          else if (hasTeacher)
                            Row(
                              children: <Widget>[
                                Icon(
                                  PhosphorIconsRegular.user,
                                  size: 8.5,
                                  color: theme.subText,
                                ),
                                const SizedBox(width: 1),
                                Expanded(
                                  child: Text(
                                    teacher,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: AppType.micro,
                                      height: AppType.lineTight,
                                      color: theme.subText,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildExamCard(
    BuildContext context,
    ScheduledExam item, {
    required double left,
    required double top,
    required double width,
    required double cardHeight,
    required Brightness brightness,
  }) {
    final p = context.palette;
    final role = context.skin.roleOf(AppAccentRole.exam);
    final bg = role?.bg ?? p.warningBg;
    final border = role?.border ?? p.warningBorder;
    final accent = role?.fg ?? p.warning;
    final titleColor = role?.fg ?? p.warningText;
    final subColor = p.textSecondary;

    final compact = cardHeight < 58.0;
    final spacious = cardHeight >= 96.0;
    final dark = brightness == Brightness.dark;
    final radius = BorderRadius.circular(AppRadius.sm);
    final roomText = item.exam.roomWithSeat;
    final dayLabel = item.day >= 0 && item.day < dayNames.length
        ? '周${dayNames[item.day]}'
        : '';
    final semanticParts = <String>[
      '考试',
      if (dayLabel.isNotEmpty) dayLabel,
      item.exam.courseName,
      if (item.clockRange.isNotEmpty) item.clockRange,
      if (roomText.isNotEmpty) roomText,
    ];

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: cardHeight,
      child: Semantics(
        label: semanticParts.join('，'),
        child: AppPressable(
          borderRadius: radius,
          onTap: onExamTap == null
              ? null
              : () {
                  unawaited(HapticFeedback.lightImpact());
                  onExamTap!(item);
                },
          onLongPress: onExamLongPress == null
              ? null
              : () {
                  unawaited(HapticFeedback.mediumImpact());
                  onExamLongPress!(item);
                },
          builder: (context, pressed) {
            final scaler = MediaQuery.textScalerOf(context);
            final titleSize = compact ? AppType.micro : AppType.caption2;
            final titleLine = scaler.scale(titleSize) * AppType.lineTight;
            final metaLine = scaler.scale(AppType.micro) * AppType.lineTight;
            final padV = spacious ? 4.0 : 3.0;
            final padH = spacious ? 4.0 : 3.0;
            final innerHeight = math.max(0.0, cardHeight - padV * 2);
            final hasTime = item.clockRange.isNotEmpty;
            final hasRoom = roomText.isNotEmpty;
            final showTime = hasTime && innerHeight >= titleLine + metaLine + 2;
            final showRoom =
                hasRoom &&
                innerHeight >= titleLine + metaLine * (showTime ? 2 : 1) + 4;

            return Container(
              decoration: BoxDecoration(
                color: bg,
                borderRadius: radius,
                border: Border.all(color: border, width: 0.9),
                boxShadow: AppShadow.tileGlow(accent, dark: dark),
              ),
              child: PressScaleContent(
                pressed: pressed,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Container(
                      width: 2.5,
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: const BorderRadius.only(
                          topLeft: Radius.circular(AppRadius.sm),
                          bottomLeft: Radius.circular(AppRadius.sm),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: padH,
                          vertical: padV,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: <Widget>[
                            Flexible(
                              child: Text(
                                '考 · ${item.exam.courseName}',
                                maxLines: spacious ? 3 : (compact ? 1 : 2),
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: titleSize,
                                  height: AppType.lineTight,
                                  fontWeight: FontWeight.w700,
                                  color: titleColor,
                                ),
                              ),
                            ),
                            if (showTime || showRoom)
                              Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  if (showTime) ...<Widget>[
                                    Row(
                                      children: <Widget>[
                                        Icon(
                                          PhosphorIconsFill.clock,
                                          size: 8.5,
                                          color: titleColor,
                                        ),
                                        const SizedBox(width: 1),
                                        Expanded(
                                          child: Text(
                                            item.clockRange,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: AppType.micro,
                                              height: AppType.lineTight,
                                              fontWeight: FontWeight.w700,
                                              color: titleColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (showRoom) const SizedBox(height: 1.5),
                                  ],
                                  if (showRoom)
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Icon(
                                          PhosphorIconsFill.mapPin,
                                          size: 8.5,
                                          color: subColor,
                                        ),
                                        const SizedBox(width: 1),
                                        Expanded(
                                          child: Text(
                                            roomText,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: AppType.micro,
                                              height: AppType.lineTight,
                                              fontWeight: FontWeight.w600,
                                              color: subColor,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ExamAxisMetrics {
  const _ExamAxisMetrics({
    required this.hourHeight,
    required this.axisInset,
    required this.totalHeight,
    required this.labelHeight,
  });

  final double hourHeight;
  final double axisInset;
  final double totalHeight;
  final double labelHeight;
}

class ExamGridPainter extends CustomPainter {
  ExamGridPainter({
    required this.axis,
    required this.visibleDays,
    required this.isTodayCol,
    required this.dayWidth,
    required this.hourHeight,
    required this.axisInset,
    required this.dividerColor,
    required this.accentColor,
    required this.currentMinute,
  }) : _todayColIndex = GridPainter._findTodayColIndex(visibleDays, isTodayCol);

  final ExamTimeAxis axis;
  final List<int> visibleDays;
  final bool Function(int dayIndex) isTodayCol;
  final double dayWidth;
  final double hourHeight;
  final double axisInset;
  final Color dividerColor;
  final Color accentColor;
  final int? currentMinute;
  final int? _todayColIndex;

  void _drawDashedLine(
    Canvas canvas,
    double startX,
    double endX,
    double y,
    Paint paint,
  ) {
    const dash = 4.0;
    const gap = 4.0;
    var x = startX;
    while (x < endX) {
      final segEnd = math.min(x + dash, endX);
      canvas.drawLine(Offset(x, y), Offset(segEnd, y), paint);
      x += dash + gap;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final todayCol = _todayColIndex;
    if (todayCol != null) {
      final todayBg = Paint()..color = accentColor.withValues(alpha: 0.06);
      canvas.drawRect(
        Rect.fromLTWH(todayCol * dayWidth, 0, dayWidth, size.height),
        todayBg,
      );
    }

    final halfPaint = Paint()
      ..color = dividerColor.withValues(alpha: 0.42)
      ..strokeWidth = 0.6;
    final accentHalfPaint = Paint()
      ..color = dividerColor.withValues(alpha: 0.72)
      ..strokeWidth = 0.8;
    for (var m = axis.startMinute + 30; m < axis.endMinute; m += 60) {
      final y = axisInset + (m - axis.startMinute) / 60.0 * hourHeight;
      final isAccent = axis.accentHalfHourTicks.contains(m);
      _drawDashedLine(
        canvas,
        0,
        size.width,
        y,
        isAccent ? accentHalfPaint : halfPaint,
      );
    }

    final linePaint = Paint()
      ..color = dividerColor
      ..strokeWidth = 0.6;
    final sessionDividerPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.44)
      ..strokeWidth = 1.5;

    for (final m in axis.hourTicks) {
      final y = axisInset + (m - axis.startMinute) / 60.0 * hourHeight;
      if (axis.sessionDividers.contains(m)) {
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y),
          sessionDividerPaint,
        );
      } else {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
    }

    for (var c = 0; c <= visibleDays.length; c++) {
      final x = c * dayWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }

    final now = currentMinute;
    if (now != null && now >= axis.startMinute && now <= axis.endMinute) {
      final nowY = axisInset + (now - axis.startMinute) / 60.0 * hourHeight;
      final nowPaint = Paint()
        ..color = accentColor
        ..strokeWidth = 1.4;
      canvas.drawLine(Offset(0, nowY), Offset(size.width, nowY), nowPaint);
      final dotX = todayCol != null ? todayCol * dayWidth : 0.0;
      canvas.drawCircle(Offset(dotX, nowY), 3.2, Paint()..color = accentColor);
    }
  }

  @override
  bool shouldRepaint(covariant ExamGridPainter oldDelegate) {
    return oldDelegate.axis.startMinute != axis.startMinute ||
        oldDelegate.axis.endMinute != axis.endMinute ||
        !listEquals(
          oldDelegate.axis.accentHalfHourTicks,
          axis.accentHalfHourTicks,
        ) ||
        !listEquals(oldDelegate.axis.sessionDividers, axis.sessionDividers) ||
        oldDelegate._todayColIndex != _todayColIndex ||
        !listEquals(oldDelegate.visibleDays, visibleDays) ||
        oldDelegate.dayWidth != dayWidth ||
        oldDelegate.hourHeight != hourHeight ||
        oldDelegate.axisInset != axisInset ||
        oldDelegate.dividerColor != dividerColor ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.currentMinute != currentMinute;
  }
}

class GridPainter extends CustomPainter {
  GridPainter({
    required this.periods,
    required this.activePeriod,
    required this.visibleDays,
    required this.isTodayCol,
    required this.dayWidth,
    required this.rowHeight,
    required this.dividerColor,
    required this.accentColor,
  }) : _todayColIndex = _findTodayColIndex(visibleDays, isTodayCol);

  final int periods;
  final int? activePeriod;
  final List<int> visibleDays;
  final bool Function(int dayIndex) isTodayCol;
  final double dayWidth;
  final double rowHeight;

  /// 网格线的颜色（来自 `context.palette.divider`，深色下更暗）。
  final Color dividerColor;

  /// 主色（今天列/当前节次的微红底与时段分割线都从这里派生）。
  final Color accentColor;

  final int? _todayColIndex;

  static int? _findTodayColIndex(
    List<int> visibleDays,
    bool Function(int dayIndex) isTodayCol,
  ) {
    for (var c = 0; c < visibleDays.length; c++) {
      if (isTodayCol(visibleDays[c])) return c;
    }
    return null;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = dividerColor
      ..strokeWidth = 0.6;

    // 统一日期列与节次行微红高亮底色 (约 6.3% 透明度)，保持色相与深度完全一致
    final highlightColor = accentColor.withValues(alpha: 0.06);

    // 今天所在的列涂微红背景
    final todayCol = _todayColIndex;
    if (todayCol != null) {
      final todayBg = Paint()..color = highlightColor;
      canvas.drawRect(
        Rect.fromLTWH(todayCol * dayWidth, 0, dayWidth, size.height),
        todayBg,
      );
    }

    // 如果当前正处于某一节次 (activePeriod != null)，整行使用与日期列完全一致的高亮底色
    if (activePeriod != null &&
        activePeriod! >= 1 &&
        activePeriod! <= periods) {
      final activeY = (activePeriod! - 1) * rowHeight;
      final activeRowPaint = Paint()..color = highlightColor;
      canvas.drawRect(
        Rect.fromLTWH(0, activeY, size.width, rowHeight),
        activeRowPaint,
      );
    }

    // 横向网格线 (13节) 与时段红线分割 (第5节底上午下午、第10节底下 cruise 晚上)
    final sessionDividerPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.44)
      ..strokeWidth = 1.5;

    for (var i = 0; i <= periods; i++) {
      final y = i * rowHeight;
      if (i == 5 || i == 10) {
        canvas.drawLine(
          Offset(0, y),
          Offset(size.width, y),
          sessionDividerPaint,
        );
      } else {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
    }

    // 纵向网格线
    for (var c = 0; c <= visibleDays.length; c++) {
      final x = c * dayWidth;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
    }
  }

  @override
  bool shouldRepaint(covariant GridPainter oldDelegate) {
    // `visibleDays` 每次 build 都是新 List，用 `!=` 比的是引用 → 恒为 true，
    // 等于这个 shouldRepaint 完全没生效。必须按内容比。
    return oldDelegate.periods != periods ||
        oldDelegate.activePeriod != activePeriod ||
        oldDelegate._todayColIndex != _todayColIndex ||
        !listEquals(oldDelegate.visibleDays, visibleDays) ||
        oldDelegate.dayWidth != dayWidth ||
        oldDelegate.rowHeight != rowHeight ||
        oldDelegate.dividerColor != dividerColor ||
        oldDelegate.accentColor != accentColor;
  }
}

class _HorizontalSwipeDetector extends StatefulWidget {
  const _HorizontalSwipeDetector({
    required this.canSwipeLeft,
    required this.canSwipeRight,
    required this.onSwipeLeft,
    required this.onSwipeRight,
    required this.child,
  });

  final bool canSwipeLeft;
  final bool canSwipeRight;
  final VoidCallback onSwipeLeft;
  final VoidCallback onSwipeRight;
  final Widget child;

  @override
  State<_HorizontalSwipeDetector> createState() =>
      _HorizontalSwipeDetectorState();
}

class _HorizontalSwipeDetectorState extends State<_HorizontalSwipeDetector> {
  static const double _minVelocity = 220.0;
  static const double _minDistance = 48.0;

  double _dragDx = 0;
  bool _ignoreDrag = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (details) {
        _dragDx = 0;
        _ignoreDrag = details.kind == PointerDeviceKind.mouse;
      },
      onHorizontalDragUpdate: (details) {
        if (_ignoreDrag) return;
        _dragDx += details.delta.dx;
      },
      onHorizontalDragCancel: () {
        _dragDx = 0;
        _ignoreDrag = false;
      },
      onHorizontalDragEnd: (details) {
        if (_ignoreDrag) {
          _ignoreDrag = false;
          _dragDx = 0;
          return;
        }
        final v = details.primaryVelocity ?? 0;
        final dx = _dragDx;
        _dragDx = 0;
        final swipeLeft =
            (v.abs() >= _minVelocity && v < 0) ||
            (v.abs() < _minVelocity && dx.abs() >= _minDistance && dx < 0);
        final swipeRight =
            (v.abs() >= _minVelocity && v > 0) ||
            (v.abs() < _minVelocity && dx.abs() >= _minDistance && dx > 0);
        if (swipeLeft && widget.canSwipeLeft) {
          widget.onSwipeLeft();
        } else if (swipeRight && widget.canSwipeRight) {
          widget.onSwipeRight();
        }
      },
      child: widget.child,
    );
  }
}
