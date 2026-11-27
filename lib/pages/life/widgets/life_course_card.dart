import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show GestureBinding, PointerScrollEvent, PointerSignalEvent;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_auth.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';
import '../../../widgets/auth_gate.dart';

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
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.snug,
      ),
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
                    child: AuthAwareErrorState(
                      compact: true,
                      message: coursesError!,
                      onRetry: onRetry,
                    ),
                  )
          else if (courseInfos.isEmpty)
            const Center(
              child: AsyncStateView(compact: true, emptyText: '本学期暂无课程'),
            )
          else if (AppMotion.isDesktop)
            _DesktopCourseStrip(
              height: _courseStripHeight(context),
              itemCount: courseInfos.length,
              itemBuilder: (context, i) =>
                  _buildCourseTile(context, courseInfos[i]),
            )
          else
            SizedBox(
              height: _courseStripHeight(context),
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

  double _courseStripHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final titleHeight = scaler.scale(AppType.footnote) * AppType.lineSnug * 2;
    final teacherHeight = scaler.scale(AppType.caption2) * AppType.lineNormal;
    final minNeeded =
        AppSpace.md * 2 + AppSpace.sm + titleHeight + teacherHeight;
    return math.max(92.0, minNeeded.ceilToDouble());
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
    final color = isCx ? p.usstRedText : p.info;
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
          color: isCx ? p.redTintBg : p.infoBg,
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

class _DesktopCourseStrip extends StatefulWidget {
  const _DesktopCourseStrip({
    required this.height,
    required this.itemCount,
    required this.itemBuilder,
  });

  final double height;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_DesktopCourseStrip> createState() => _DesktopCourseStripState();
}

class _DesktopCourseStripState extends State<_DesktopCourseStrip> {
  final ScrollController _controller = ScrollController();
  bool _canLeft = false;
  bool _canRight = false;
  bool _postFramePending = false;
  ScrollBehavior? _behavior;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncButtons);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncButtons());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _behavior = ScrollConfiguration.of(context).copyWith(scrollbars: false);
  }

  @override
  void didUpdateWidget(covariant _DesktopCourseStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _syncButtons());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_syncButtons);
    _controller.dispose();
    super.dispose();
  }

  void _scheduleSyncButtons() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      if (_postFramePending) return;
      _postFramePending = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _postFramePending = false;
        _syncButtons();
      });
      return;
    }
    _syncButtons();
  }

  void _syncButtons() {
    if (!mounted || !_controller.hasClients) return;
    final pos = _controller.position;
    if (!pos.hasContentDimensions) return;
    final left = pos.pixels > 1.0;
    final right = pos.pixels < pos.maxScrollExtent - 1.0;
    if (left != _canLeft || right != _canRight) {
      setState(() {
        _canLeft = left;
        _canRight = right;
      });
    }
  }

  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || !_controller.hasClients) return;
    final pos = _controller.position;
    if (!pos.hasContentDimensions || pos.maxScrollExtent <= 0) return;
    final dx = event.scrollDelta.dx;
    final dy = event.scrollDelta.dy;
    final shift = HardwareKeyboard.instance.isShiftPressed;
    final double delta;
    if (dx.abs() >= dy.abs() && dx != 0) {
      delta = dx;
    } else if (shift && dy != 0) {
      delta = dy;
    } else {
      return;
    }
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if ((target - pos.pixels).abs() < 0.5) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      if (_controller.hasClients) {
        _controller.jumpTo(target);
      }
    });
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final pos = _controller.position;
    if (!pos.hasContentDimensions) return;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    if (AppMotion.reduce(context)) {
      _controller.jumpTo(target);
      return;
    }
    unawaited(
      _controller.animateTo(
        target,
        duration: AppMotion.quick,
        curve: AppMotion.standard,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = appScrollbarTheme(context);
    final thumbColor = skin.thumbColor?.resolve(const <WidgetState>{});
    const step = 2 * (148.0 + AppSpace.snug);
    return SizedBox(
      height: widget.height + AppSpace.sm,
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (notification) {
              if (notification.depth == 0 &&
                  notification.metrics.axis == Axis.horizontal) {
                _scheduleSyncButtons();
              }
              return false;
            },
            child: Listener(
              onPointerSignal: _onPointerSignal,
              child: ScrollConfiguration(
                behavior: _behavior ?? const ScrollBehavior(),
                child: RawScrollbar(
                  controller: _controller,
                  thumbVisibility: _canLeft || _canRight,
                  interactive: true,
                  thickness: AppScrollbar.thickness,
                  radius: skin.radius,
                  padding: EdgeInsets.zero,
                  thumbColor: thumbColor,
                  child: ListView.separated(
                    controller: _controller,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: AppSpace.sm),
                    itemCount: widget.itemCount,
                    separatorBuilder: (_, _) =>
                        const SizedBox(width: AppSpace.snug),
                    itemBuilder: widget.itemBuilder,
                  ),
                ),
              ),
            ),
          ),
          if (_canLeft)
            Positioned(
              left: 0,
              child: _StripArrowButton(
                icon: Icons.chevron_left_rounded,
                tooltip: '向左滚动',
                onTap: () => _scrollBy(-step),
              ),
            ),
          if (_canRight)
            Positioned(
              right: 0,
              child: _StripArrowButton(
                icon: Icons.chevron_right_rounded,
                tooltip: '向右滚动',
                onTap: () => _scrollBy(step),
              ),
            ),
        ],
      ),
    );
  }
}

class _StripArrowButton extends StatelessWidget {
  const _StripArrowButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.card,
        shape: BoxShape.circle,
        border: Border.all(color: p.border, width: 0.8),
        boxShadow: AppShadow.tile,
      ),
      child: AppPressable(
        tooltip: tooltip,
        borderRadius: BorderRadius.circular(AppRadius.pill),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(child: Icon(icon, size: 18, color: p.textPrimary)),
        ),
      ),
    );
  }
}
