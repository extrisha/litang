import 'package:flutter/material.dart';

import '../../../widgets/app_scroll_list.dart';

import '../../../widgets/app_overlays.dart';
import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/campus_places.dart';
import '../../../data/jwc/jwgl_schedule.dart';
import '../../../data/models.dart';
import '../models/course_theme.dart';

/// 课程详情弹窗
void showCourseDetailModal(
  BuildContext context, {
  required Course course,
  required CourseTheme theme,
  required bool activeInThisWeek,
  required VoidCallback onLocateOnMap,
}) {
  const dayNames = <String>['一', '二', '三', '四', '五', '六', '日'];
  final place = placeForRoom(course.room);
  final timeStr = JwglSchedule.rangeOf(course.start, course.span);
  // rangeOf 拿不到时不要留下空括号「第1~2节 ()」
  final timeSuffix = (timeStr == null || timeStr.isEmpty) ? '' : ' ($timeStr)';

  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (modalContext) {
      final p = modalContext.palette;
      return Container(
        decoration: BoxDecoration(
          color: p.card,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(AppRadius.xxl),
          ),
        ),
        // 大字号 / 小屏时内容会超过弹窗高度，必须可滚动，否则直接溢出（黄黑条）
        child: AppScrollList.children(
          // 弹层按内容长高：不 shrinkWrap 的话列表会撑满上限高度
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            AppSpace.xl,
            AppSpace.md,
            AppSpace.xl,
            AppSpace.xxl,
          ),
          children: <Widget>[
            SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: p.borderStrong,
                        borderRadius: BorderRadius.circular(AppRadius.hairline),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    children: <Widget>[
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(
                          color: theme.accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          course.name,
                          style: TextStyle(
                            fontSize: AppType.title3,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                            height: AppType.lineSnug,
                          ),
                        ),
                      ),
                      if (activeInThisWeek)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpace.sm,
                            vertical: AppSpace.xxs,
                          ),
                          decoration: BoxDecoration(
                            color: theme.bg,
                            borderRadius: BorderRadius.circular(AppRadius.xs),
                            border: Border.all(color: theme.border),
                          ),
                          child: Text(
                            '本周有课',
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              fontWeight: FontWeight.w600,
                              color: theme.subText,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.lg),
                  _buildDetailTile(
                    modalContext,
                    icon: Icons.access_time_rounded,
                    title: '上课时间',
                    content:
                        '周${dayNames[course.day]} 第${course.start + 1}~${course.start + course.span}节$timeSuffix',
                  ),
                  _buildDetailTile(
                    modalContext,
                    icon: Icons.location_on_outlined,
                    title: '教室地点',
                    content: course.room.isEmpty ? '待定' : course.room,
                    subtitle: place != null ? '属于【${place.name}】' : null,
                  ),
                  if (course.teacher != null && course.teacher!.isNotEmpty)
                    _buildDetailTile(
                      modalContext,
                      icon: Icons.person_outline,
                      title: '授课教师',
                      content: course.teacher!,
                    ),
                  _buildDetailTile(
                    modalContext,
                    icon: Icons.date_range_outlined,
                    title: '周次安排',
                    content: course.weeksText.isNotEmpty
                        ? course.weeksText
                        : '全学期',
                  ),
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    children: <Widget>[
                      if (place != null || course.room.isNotEmpty)
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: p.usstRed,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpace.md,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  AppRadius.md,
                                ),
                              ),
                            ),
                            onPressed: () {
                              Navigator.of(modalContext).pop();
                              onLocateOnMap();
                            },
                            icon: const Icon(Icons.map_outlined, size: 18),
                            label: const Text('在地图中定位教室'),
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget _buildDetailTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String content,
  String? subtitle,
}) {
  final p = context.palette;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: p.textSecondary),
        const SizedBox(width: AppSpace.md),
        SizedBox(
          width: 72,
          child: Text(
            title,
            style: TextStyle(fontSize: AppType.subhead, color: p.textSecondary),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                content,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: AppSpace.xxs),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.usstRedText,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}
