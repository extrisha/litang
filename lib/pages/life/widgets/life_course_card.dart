import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_auth.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_chevron.dart';
import '../../../widgets/app_expandable_list.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';
import '../../../widgets/auth_gate.dart';

/// 课程信息纵向折叠卡片（支持一网畅学 / 学习通切换）。
class LifeCourseCard extends StatefulWidget {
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
  State<LifeCourseCard> createState() => _LifeCourseCardState();
}

class _LifeCourseCardState extends State<LifeCourseCard> {
  static const int _collapsedCount = 3;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final collapsible =
        !widget.coursesLoading &&
        widget.coursesError == null &&
        widget.courseInfos.length > _collapsedCount;
    if (!collapsible && _expanded) {
      _expanded = false;
    }

    final hasList =
        !widget.coursesLoading &&
        widget.coursesError == null &&
        widget.courseInfos.isNotEmpty;

    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppCardTitle(
            '课程信息',
            icon: PhosphorIconsRegular.bookOpen,
            iconRole: AppAccentRole.course,
            count: '${widget.courseInfos.length} 门',
            padding: EdgeInsets.only(
              left: AppSpace.lg,
              top: AppSpace.lg,
              right: AppSpace.lg,
              bottom: hasList ? AppSpace.snug : AppSpace.md,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _CourseSourceSwitch(
                  showChaoxing: widget.showChaoxingCourses,
                  onToggle: widget.onToggleSource,
                ),
                if (collapsible)
                  AppChevronButton(
                    open: _expanded,
                    onTap: () => setState(() => _expanded = !_expanded),
                    tooltip: _expanded
                        ? '收起课程'
                        : '展开全部 ${widget.courseInfos.length} 门课程',
                  ),
              ],
            ),
          ),
          _buildBody(context),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (widget.coursesLoading) {
      return const Padding(
        padding: EdgeInsets.only(
          left: AppSpace.lg,
          right: AppSpace.lg,
          bottom: AppSpace.lg,
        ),
        child: Center(child: AsyncStateView(compact: true, loading: true)),
      );
    }
    if (widget.coursesError != null) {
      if (widget.showChaoxingCourses && !ChaoxingAuth.instance.isLoggedIn) {
        return Padding(
          padding: const EdgeInsets.only(
            left: AppSpace.lg,
            right: AppSpace.lg,
            bottom: AppSpace.lg,
          ),
          child: _ChaoxingLoginHint(
            message: widget.coursesError!,
            onLogin: widget.onLoginChaoxing,
          ),
        );
      }
      return Padding(
        padding: const EdgeInsets.only(
          left: AppSpace.lg,
          right: AppSpace.lg,
          bottom: AppSpace.lg,
        ),
        child: Center(
          child: AuthAwareErrorState(
            compact: true,
            message: widget.coursesError!,
            onRetry: widget.onRetry,
          ),
        ),
      );
    }
    if (widget.courseInfos.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(
          left: AppSpace.lg,
          right: AppSpace.lg,
          bottom: AppSpace.lg,
        ),
        child: Center(
          child: AsyncStateView(compact: true, emptyText: '本学期暂无课程'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const AppInsetDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
        AppExpandableList(
          itemCount: widget.courseInfos.length,
          expanded: _expanded,
          collapsedCount: _collapsedCount,
          separator: const AppInsetDivider(
            indent: AppSpace.lg,
            endIndent: AppSpace.lg,
          ),
          itemBuilder: (context, i) => _CourseRow(
            course: widget.courseInfos[i],
            onTap: () => widget.onOpenCourse(widget.courseInfos[i]),
          ),
        ),
      ],
    );
  }
}

/// 一网畅学 / 学习通切换胶囊（定宽 + 交叉淡化，按下柔光与 `AppRadius.sm` 对齐）。
class _CourseSourceSwitch extends StatelessWidget {
  const _CourseSourceSwitch({
    required this.showChaoxing,
    required this.onToggle,
  });

  final bool showChaoxing;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final color = showChaoxing ? p.usstRedText : p.info;
    final radius = BorderRadius.circular(AppRadius.sm);
    final duration = AppMotion.of(context, AppMotion.quick);
    final textStyle = TextStyle(
      fontSize: AppType.caption2,
      color: color,
      fontWeight: FontWeight.w600,
    );

    Widget crossFade(Widget child) => AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: KeyedSubtree(key: ValueKey<bool>(showChaoxing), child: child),
    );

    final resolvedStyle = DefaultTextStyle.of(context).style.merge(textStyle);
    final textDirection = Directionality.of(context);
    double measureText(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: resolvedStyle),
        textDirection: textDirection,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      final width = painter.width;
      painter.dispose();
      return width;
    }

    final textSlotWidth =
        math.max(measureText('一网畅学'), measureText('学习通')).ceilToDouble() + 1;

    return AppPressable(
      borderRadius: radius,
      tooltip: showChaoxing ? '切到一网畅学课程' : '切到学习通课程',
      onTap: onToggle,
      child: AnimatedContainer(
        duration: duration,
        curve: AppMotion.standard,
        constraints: const BoxConstraints(minHeight: 26),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.snug,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: showChaoxing ? p.redTintBg : p.infoBg,
          borderRadius: radius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              width: 13,
              height: 13,
              child: crossFade(
                Image.asset(
                  showChaoxing
                      ? 'assets/sources/chaoxing_tab.png'
                      : 'assets/sources/tronclass_tab.png',
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            SizedBox(
              width: textSlotWidth,
              child: Center(
                child: crossFade(
                  Text(
                    showChaoxing ? '学习通' : '一网畅学',
                    style: textStyle,
                    maxLines: 1,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xxs),
            Icon(PhosphorIconsRegular.arrowsLeftRight, size: 13, color: color),
          ],
        ),
      ),
    );
  }
}

class _ChaoxingLoginHint extends StatelessWidget {
  const _ChaoxingLoginHint({required this.message, required this.onLogin});

  final String message;
  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: AppNoticeBlock(
        tone: AppNoticeTone.info,
        dense: true,
        message: message,
        action: FilledButton(
          onPressed: onLogin,
          style: FilledButton.styleFrom(
            backgroundColor: context.palette.usstRed,
            minimumSize: const Size(0, 30),
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
          ),
          child: const Text('登录', style: TextStyle(fontSize: AppType.footnote)),
        ),
      ),
    );
  }
}

class _CourseRow extends StatelessWidget {
  const _CourseRow({required this.course, required this.onTap});

  final LmsCourseInfo course;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      key: ValueKey<String>('course-row-${course.id}'),
      tooltip: '打开课程：${course.name}',
      onTap: onTap,
      builder: (context, pressed) => PressScaleContent(
        pressed: pressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      course.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                        height: AppType.lineSnug,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      course.teacher.isEmpty ? '教师待补充' : course.teacher,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Icon(
                PhosphorIconsRegular.caretRight,
                size: 18,
                color: p.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
