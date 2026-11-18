import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_auth.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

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
    return AppCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 标题在左、切源胶囊钉在**右上角**（计数跟着标题走）。
          AppCardTitle(
            '课程信息',
            icon: Icons.menu_book_outlined,
            count: '${courseInfos.length} 门',
            trailing: _buildCourseSourceSwitch(context),
          ),
          const SizedBox(height: AppSpace.md),
          if (coursesLoading)
            const Center(child: AsyncStateView(compact: true, loading: true))
          else if (coursesError != null)
            // 学习通没登录时，「重试」点了也没用，直接给登录入口
            showChaoxingCourses && !ChaoxingAuth.instance.isLoggedIn
                ? _buildChaoxingLoginHint(context, coursesError!)
                : Center(
                    child: AsyncStateView(
                      compact: true,
                      error: coursesError,
                      onRetry: onRetry,
                    ),
                  )
          else if (courseInfos.isEmpty)
            const Center(
              child: AsyncStateView(compact: true, emptyText: '本学期暂无课程'),
            )
          else
            SizedBox(
              height: 52 + MediaQuery.textScalerOf(context).scale(40),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: courseInfos.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpace.snug),
                itemBuilder: (context, i) =>
                    _buildCourseTile(context, courseInfos[i]),
              ),
            ),
        ],
      ),
    );
  }

  /// 一网畅学 / 学习通切换胶囊。
  ///
  /// 形状和可点区必须对齐，否则按下去会"漏馅"：
  ///   * 形状是**胶囊**（`AppRadius.pill`），不是卡片那种圆角——它比卡片小得多，
  ///     用 `AppRadius.lg` 看着像块被磨圆的方块；
  ///   * `AppPressable` 的 `borderRadius` 必须传同一个值：柔光层是按它裁的，
  ///     不传就是**直角矩形**，压在胶囊上会露出四个角（"点一下出现方框"）。
  ///
  /// 切换动画只做两件事：**底色渐变 + 内容交叉淡化**。
  /// 之前还叠了 `AnimatedSize` 和 4px 上浮位移，两个问题：
  ///   1. 两态文案长度不同（4 字 / 3 字），`AnimatedSwitcher` 的 Stack 会先取
  ///      两者最大宽，`AnimatedSize` 再把它收回去——胶囊等于"撑开一下再缩回"；
  ///   2. 26px 高的胶囊里再让文字上浮 16%，看起来像整块文字"抖一下"。
  ///
  /// 现在：图标放进固定的 13×13 坑位、文字槽按**较长的那个文案**隐形占位，
  /// 所以胶囊宽度从头到尾不变，只剩颜色与内容的淡入淡出。
  Widget _buildCourseSourceSwitch(BuildContext context) {
    final p = context.palette;
    final isCx = showChaoxingCourses;
    final color = isCx ? p.usstRed : p.info;
    final radius = BorderRadius.circular(AppRadius.pill);
    final duration = AppMotion.of(context, AppMotion.quick);
    final textStyle = TextStyle(
      fontSize: AppType.caption2,
      color: color,
      fontWeight: FontWeight.w600,
    );

    /// 交叉淡化（不位移）：同一位置上新旧两份重叠 200ms
    Widget crossFade(Widget child, bool state) => AnimatedSwitcher(
      duration: duration,
      switchInCurve: AppMotion.standard,
      switchOutCurve: AppMotion.exit,
      transitionBuilder: (child, animation) =>
          FadeTransition(opacity: animation, child: child),
      child: KeyedSubtree(key: ValueKey<bool>(state), child: child),
    );

    // 两态文案长度不同（4 字 / 3 字）：槽宽取较长的那个，胶囊因此**定宽**，
    // 切换时没有任何宽度动画，不会出现"撑开再缩回"。
    double measureText(String text) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: TextDirection.ltr,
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
      tooltip: isCx ? '切到一网畅学课程' : '切到学习通课程',
      onTap: onToggleSource,
      child: AnimatedContainer(
        duration: duration,
        curve: AppMotion.standard,
        constraints: const BoxConstraints(minHeight: 26),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.snug,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          // 换源时底色在红/蓝之间过渡，不是"啪"地跳一下
          color: isCx ? p.redTint : p.infoBg,
          borderRadius: radius,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            // 图标坑位固定 13×13：两态用不同图片，但坑位不变胶囊就不会跳宽
            SizedBox(
              width: 13,
              height: 13,
              child: crossFade(
                Image.asset(
                  isCx
                      ? 'assets/sources/chaoxing_tab.png'
                      : 'assets/sources/tronclass_tab.png',
                  filterQuality: FilterQuality.high,
                ),
                isCx,
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            // 文字槽按**较长的那个文案**占位：宽度用 TextPainter 量出来，
            // 切到「学习通」时胶囊宽度不变，只剩内容淡换。
            // （不塞透明 Text 占位——那会让 `find.text('一网畅学')` 同时命中
            // 两个，测试与读屏都会被它干扰。）
            SizedBox(
              width: textSlotWidth,
              child: Center(
                child: crossFade(
                  Text(isCx ? '学习通' : '一网畅学', style: textStyle, maxLines: 1),
                  isCx,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xxs),
            Icon(Icons.swap_horiz, size: 13, color: color),
          ],
        ),
      ),
    );
  }

  Widget _buildChaoxingLoginHint(BuildContext context, String text) {
    // 学习通没登录：错误是"需要登录"，所以给的是登录按钮而不是重试
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: AppNoticeBlock(
        tone: AppNoticeTone.info,
        dense: true,
        message: text,
        action: FilledButton(
          onPressed: onLoginChaoxing,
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

  Widget _buildCourseTile(BuildContext context, LmsCourseInfo course) {
    final p = context.palette;
    final color = showChaoxingCourses ? p.redTintBg : p.infoBg;
    // 底色固定、只缩内容：整块缩下去会在横向列表里露出页面底色
    return PressableCard(
      borderRadius: AppRadius.md,
      color: color,
      width: 148,
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => onOpenCourse(course),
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
    );
  }
}
