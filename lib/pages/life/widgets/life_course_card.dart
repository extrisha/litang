import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_auth.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_surfaces.dart';

/// 课程信息横向滑动卡片（支持一网畅学 / 学习通切换）
class LifeCourseCard extends StatelessWidget {
  const LifeCourseCard({
    super.key,
    required this.courseInfos,
    required this.onOpenCourse,
    required this.coursesLoading,
    required this.coursesError,
    required this.showChaoxingCourses,
    required this.onToggleSource,
    required this.onRetry,
    required this.onLoginChaoxing,
  });

  final List<LmsCourseInfo> courseInfos;
  final ValueChanged<LmsCourseInfo> onOpenCourse;
  final bool coursesLoading;
  final String? coursesError;
  final bool showChaoxingCourses;
  final VoidCallback onToggleSource;
  final VoidCallback onRetry;
  final VoidCallback onLoginChaoxing;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Icon(Icons.menu_book_outlined, size: 18, color: p.usstRed),
                  const SizedBox(width: AppSpace.sm),
                  Text(
                    '课程信息',
                    style: TextStyle(
                      fontSize: AppType.callout,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      height: AppType.lineSnug,
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '${courseInfos.length} 门',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                  _buildCourseSourceSwitch(context),
                ],
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          if (coursesLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
              child: Center(child: AppSpinner()),
            )
          else if (coursesError != null)
            // 学习通没登录时，「重试」点了也没用，直接给登录入口
            showChaoxingCourses && !ChaoxingAuth.instance.isLoggedIn
                ? _buildChaoxingLoginHint(context, coursesError!)
                : Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          coursesError!,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: onRetry,
                        child: const Text(
                          '重试',
                          style: TextStyle(fontSize: AppType.footnote),
                        ),
                      ),
                    ],
                  )
          else if (courseInfos.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                '本学期暂无课程',
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textSecondary,
                ),
              ),
            )
          else
            SizedBox(
              height: 52 + MediaQuery.textScalerOf(context).scale(40),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: courseInfos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 10),
                itemBuilder: (context, i) =>
                    _buildCourseTile(context, courseInfos[i]),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCourseSourceSwitch(BuildContext context) {
    final p = context.palette;
    final isCx = showChaoxingCourses;
    final color = isCx ? p.usstRed : p.info;
    return GestureDetector(
      onTap: onToggleSource,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: isCx ? p.redTint : p.infoBg,
          borderRadius: BorderRadius.circular(AppRadius.lg),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Image.asset(
              isCx
                  ? 'assets/sources/chaoxing_tab.png'
                  : 'assets/sources/tronclass_tab.png',
              width: 13,
              height: 13,
              filterQuality: FilterQuality.high,
            ),
            const SizedBox(width: 4),
            Text(
              isCx ? '学习通' : '一网畅学',
              style: TextStyle(
                fontSize: AppType.caption2,
                color: color,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.swap_horiz, size: 13, color: color),
          ],
        ),
      ),
    );
  }

  Widget _buildChaoxingLoginHint(BuildContext context, String text) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          ),
          FilledButton(
            onPressed: onLoginChaoxing,
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              minimumSize: const Size(0, 30),
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            ),
            child: const Text(
              '登录',
              style: TextStyle(fontSize: AppType.footnote),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCourseTile(BuildContext context, LmsCourseInfo course) {
    final p = context.palette;
    final color = showChaoxingCourses ? p.redTintBg : p.infoBg;
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadius.md),
      onTap: () => onOpenCourse(course),
      child: Container(
        width: 148,
        padding: const EdgeInsets.all(AppSpace.md),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              course.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
                height: AppType.lineSnug,
              ),
            ),
            const Spacer(),
            Text(
              course.teacher.isEmpty ? '教师待补充' : course.teacher,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption2,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
