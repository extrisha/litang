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
              Flexible(
                flex: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 168),
                  child: Wrap(
                    spacing: AppSpace.xs,
                    runSpacing: AppSpace.xs,
                    alignment: WrapAlignment.end,
                    children: <Widget>[
                      AppTag(
                        course.isGraduate ? '研究生' : '本科',
                        color: course.isGraduate ? p.usstRedText : p.info,
                        background: course.isGraduate ? p.redTintBg : p.infoBg,
                        dense: true,
                      ),
                      if (course.courseType.isNotEmpty)
                        AppTag(course.courseType, dense: true),
                    ],
                  ),
                ),
              ),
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
            const SizedBox(height: AppSpace.snug),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.snug,
                vertical: AppSpace.tight,
              ),
              decoration: BoxDecoration(
                // 和「待办」「考试」的行一样：浅灰块 + 中圆角
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < course.slots.length; i++) ...<Widget>[
                    if (i > 0) const SizedBox(height: AppSpace.tight),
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
  /// 常规宽度保持单行四段：左边"周几 + 第几节"、中间地点（自适应压缩）、
  /// 右边周次（限宽省略，防止长逗号周次串把整行挤爆）+ 本周标记；
  /// 极窄屏或大字号下自动折成两行，避免文字碰撞或被吃掉。
  Widget _slotRow(BuildContext context, CourseTimeSlot slot) {
    final p = context.palette;
    final isThisWeek = slot.isActiveInWeek(currentWeek);
    final weeks = slot.formattedWeeks;
    final textScale =
        MediaQuery.textScalerOf(context).scale(AppType.footnote) /
        AppType.footnote;

    final timeText = Text(
      '${slot.dayOfWeekName} ${slot.sectionDesc}',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.footnote,
        fontWeight: FontWeight.w600,
        color: p.textPrimary,
      ),
    );
    final roomText = Text(
      slot.classroom.isNotEmpty ? slot.classroom : '地点待定',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.caption1,
        color: slot.classroom.isNotEmpty ? p.textSecondary : p.textMuted,
      ),
    );
    final weeksText = Text(
      '$weeks 周',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
    );
    final thisWeekTag = isThisWeek
        ? AppTag(
            '本周',
            color: p.successText,
            background: p.successBg,
            dense: true,
            emphasis: true,
          )
        : null;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compactTwoLine = textScale > 1.35 || constraints.maxWidth < 240;
        if (compactTwoLine) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: timeText),
                  if (thisWeekTag != null) ...<Widget>[
                    const SizedBox(width: AppSpace.xs),
                    thisWeekTag,
                  ],
                ],
              ),
              const SizedBox(height: AppSpace.xxs),
              Row(
                children: <Widget>[
                  Expanded(child: roomText),
                  const SizedBox(width: AppSpace.sm),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.45,
                    ),
                    child: weeksText,
                  ),
                ],
              ),
            ],
          );
        }
        return Row(
          children: <Widget>[
            timeText,
            const SizedBox(width: AppSpace.sm),
            Expanded(child: roomText),
            const SizedBox(width: AppSpace.xs),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: constraints.maxWidth * 0.34,
              ),
              child: weeksText,
            ),
            if (thisWeekTag != null) ...<Widget>[
              const SizedBox(width: AppSpace.tight),
              thisWeekTag,
            ],
          ],
        );
      },
    );
  }
}
