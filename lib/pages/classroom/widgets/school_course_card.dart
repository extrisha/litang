import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/classroom_api.dart';
import '../../../widgets/app_surfaces.dart';

/// 全校排课结果卡片。
///
/// 之前的信息是"一行图标 + 一行图标 + 一坨时段框"：教师/学院/学分各带一个
/// 小图标挤成三行，时段框里 [星期节次][地点][周次][本周徽章] 五段塞在一行，
/// 窄屏或大字号互相顶、右半截被吃掉。
///
/// 现在按重要性分三层，和「空间预约」的房间卡同一套骨架：
///   1. 课程名（主标题）+ 右侧本研/类型标签；
///   2. 一行次要信息：教师 · 学院 · 学分（无图标，用 `·` 分隔）；
///   3. 时段块：每行「星期节次（固定宽度）+ 地点（可压缩）+ 周次」，本周
///      有课的那行右侧挂「本周」小标签。
class SchoolCourseCard extends StatelessWidget {
  const SchoolCourseCard({
    super.key,
    required this.course,
    required this.currentWeek,
  });

  final SchoolCourse course;
  final int currentWeek;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final meta = <String>[
      if (course.teacherDisplay.isNotEmpty) course.teacherDisplay,
      if (course.college.isNotEmpty) course.college,
      if (course.creditHoursDisplay.isNotEmpty) course.creditHoursDisplay,
      if (course.className.isNotEmpty) course.className,
    ];

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      padding: const EdgeInsets.all(AppSpace.md),
      bordered: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  course.courseName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              AppTag(
                course.isGraduate ? '研究生' : '本科',
                color: course.isGraduate ? p.usstRedText : p.info,
                background: course.isGraduate ? p.redTintBg : p.infoBg,
                dense: true,
              ),
              if (course.courseType.isNotEmpty) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                AppTag(course.courseType, dense: true),
              ],
            ],
          ),
          if (meta.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xs),
            Text(
              meta.join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ],
          if (course.slots.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm + 2),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.sm + 2,
                vertical: AppSpace.xs + 2,
              ),
              decoration: BoxDecoration(
                // 和「待办」「考试」的行一样：浅灰块 + 中圆角
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < course.slots.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: AppSpace.xs + 2),
                    _slotRow(context, course.slots[i]),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 一个上课时段。
  ///
  /// 三段固定分工：左边"周几 + 第几节"（不压缩，扫一眼就知道什么时候）、
  /// 中间地点（唯一可压缩的，名字长就省略）、右边周次 + 本周标记。
  Widget _slotRow(BuildContext context, CourseTimeSlot slot) {
    final p = context.palette;
    final isThisWeek = slot.isActiveInWeek(currentWeek);
    final weeks = slot.weeksText.isNotEmpty
        ? slot.weeksText
        : '${slot.startWeek}-${slot.endWeek}';

    return Row(
      children: <Widget>[
        Text(
          '${slot.dayOfWeekName} ${slot.sectionDesc}',
          style: TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Expanded(
          child: Text(
            slot.classroom.isNotEmpty ? slot.classroom : '地点待定',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.caption1,
              color: slot.classroom.isNotEmpty ? p.textSecondary : p.textMuted,
            ),
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Text(
          '$weeks 周',
          style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
        ),
        if (isThisWeek) ...<Widget>[
          const SizedBox(width: AppSpace.xs + 2),
          AppTag(
            '本周',
            color: p.successText,
            background: p.successBg,
            dense: true,
            emphasis: true,
          ),
        ],
      ],
    );
  }
}
