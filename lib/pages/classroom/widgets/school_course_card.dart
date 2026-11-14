import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/classroom_api.dart';
import '../../../widgets/app_surfaces.dart';

/// 全校排课结果卡片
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
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.md),
      padding: const EdgeInsets.all(AppSpace.md),
      bordered: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 顶部：课程名 + 本研标签 + 课程类型
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Text(
                  course.courseName,
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // 本研标签：研究生用主色标、本科生用信息色，底色同族浅底
              AppTag(
                course.isGraduate ? '研究生' : '本科',
                color: course.isGraduate ? p.usstRed : p.info,
                background: course.isGraduate ? p.redTintBg : p.infoBg,
              ),
              if (course.courseType.isNotEmpty) ...<Widget>[
                const SizedBox(width: 4),
                AppTag(course.courseType),
              ],
            ],
          ),
          const SizedBox(height: 8),

          // 教师与学院
          Row(
            children: <Widget>[
              Icon(Icons.person_outline, size: 15, color: p.textSecondary),
              const SizedBox(width: 4),
              Text(
                course.teacherDisplay,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              if (course.college.isNotEmpty) ...<Widget>[
                Icon(
                  Icons.apartment_outlined,
                  size: 15,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    course.college,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),

          // 学分与班级名
          Row(
            children: <Widget>[
              if (course.creditHoursDisplay.isNotEmpty) ...<Widget>[
                Icon(
                  Icons.credit_card_outlined,
                  size: 15,
                  color: p.textSecondary,
                ),
                const SizedBox(width: 4),
                Text(
                  course.creditHoursDisplay,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(
                  course.className.isNotEmpty
                      ? course.className
                      : (course.classCode.isNotEmpty
                            ? '班级：${course.classCode}'
                            : ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // 排课时段明细框
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              border: Border.all(color: p.border, width: 0.6),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: course.slots.map((slot) {
                final isThisWeek = slot.isActiveInWeek(currentWeek);
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Row(
                    children: <Widget>[
                      // 星期与节次
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: p.card,
                          borderRadius: BorderRadius.circular(AppRadius.micro),
                          border: Border.all(color: p.border, width: 0.6),
                        ),
                        child: Text(
                          '${slot.dayOfWeekName} ${slot.sectionDesc}',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            fontWeight: FontWeight.bold,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // 上课地点
                      Icon(Icons.place_outlined, size: 13, color: p.usstRed),
                      const SizedBox(width: 2),
                      Text(
                        slot.classroom.isNotEmpty ? slot.classroom : '待定',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 8),

                      // 周次区间
                      Text(
                        '(${slot.weeksText.isNotEmpty ? slot.weeksText : "${slot.startWeek}-${slot.endWeek}"}周)',
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                      const Spacer(),

                      // 本周有课徽章
                      if (isThisWeek)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: p.successBg,
                            borderRadius: BorderRadius.circular(
                              AppRadius.micro,
                            ),
                          ),
                          child: Text(
                            '本周有课',
                            style: TextStyle(
                              fontSize: AppType.caption2,
                              fontWeight: FontWeight.bold,
                              color: p.successText,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
