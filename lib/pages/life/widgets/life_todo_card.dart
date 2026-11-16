import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_client.dart';
import '../../../data/chaoxing/chaoxing_course_detail.dart';
import '../../../data/course_name.dart';
import '../../../data/lms/todo_api.dart';
import '../../../data/task_deadline.dart';
import '../../../widgets/app_chevron.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

/// 待办事项卡片（整合一网畅学待办与学习通作业）。
///
/// 有的老师开学就把整学期作业一次布置完，卡片会铺十几二十行——所以默认只铺
/// 前几条，右上角的小箭头负责展开/收起；「N 项」跟在标题后面（计数是标题的
/// 注解，右上角留给动作）。
class LifeTodoCard extends StatefulWidget {
  const LifeTodoCard({
    super.key,
    required this.todos,
    required this.cxWorks,
    this.cxExams = const <({ChaoxingCourse course, ChaoxingExam exam})>[],
    this.todosError,
    this.cxError,
    required this.onOpenTodo,
    required this.onOpenCxWork,
    this.onOpenCxExam,
    this.onRetry,
  });

  final List<LmsTodo> todos;
  final List<ChaoxingWork> cxWorks;

  /// 学习通的考试：和作业一样进待办（不是教务处的期中/期末考）
  final List<({ChaoxingCourse course, ChaoxingExam exam})> cxExams;

  final String? todosError;
  final String? cxError;
  final void Function(LmsTodo todo) onOpenTodo;
  final void Function(ChaoxingWork work) onOpenCxWork;
  final void Function(ChaoxingCourse course, ChaoxingExam exam)? onOpenCxExam;

  /// 失败重试（复用页面级刷新）
  final VoidCallback? onRetry;

  /// 保留这个静态入口给 `WidgetSyncService` 用，实现统一在 [CourseName]。
  static String cleanCourseName(String raw) => CourseName.clean(raw);

  static DateTime? parseTaskDeadline(String raw, {DateTime? now}) =>
      TaskDeadline.parse(raw, now: now);

  @override
  State<LifeTodoCard> createState() => _LifeTodoCardState();
}

class _LifeTodoCardState extends State<LifeTodoCard> {
  /// 收起时铺几条
  static const int _collapsedCount = 3;

  bool _expanded = false;

  static String _humanRemaining(Duration diff) {
    if (diff.isNegative) return '已逾期';
    if (diff.inMinutes < 1) return '即将截止';
    if (diff.inMinutes < 60) return '还有 ${diff.inMinutes} 分钟';
    if (diff.inHours < 24) return '还有 ${diff.inHours} 小时';
    if (diff.inDays > 0) return '还有 ${diff.inDays} 天';
    return '还有不到 1 小时';
  }

  static String _ddlCountdown(DateTime? deadline) => deadline == null
      ? ''
      : _humanRemaining(deadline.difference(DateTime.now()));

  /// 把「剩余 3 天 / 剩余 12 小时」换成排序用的近似截止时间。
  ///
  /// 学习通考试只给一句倒计时文本，没有绝对时间；只用来排序，不显示。
  static DateTime? _remainingDeadline(String remaining) {
    final match = RegExp(r'(\d+)\s*天').firstMatch(remaining);
    if (match != null) {
      return DateTime.now().add(
        Duration(days: int.tryParse(match.group(1)!) ?? 0),
      );
    }
    final hours = RegExp(r'(\d+)\s*小时').firstMatch(remaining);
    if (hours != null) {
      return DateTime.now().add(
        Duration(hours: int.tryParse(hours.group(1)!) ?? 0),
      );
    }
    return null;
  }

  static Color _urgencyColor(BuildContext context, Duration? diff) {
    final p = context.palette;
    if (diff == null) return p.textSecondary;
    if (diff.isNegative || diff.inHours < 24) return p.usstRedText;
    if (diff.inDays < 3) return p.warning;
    return p.textSecondary;
  }

  static Color _ddlColor(BuildContext context, DateTime? deadline) =>
      _urgencyColor(context, deadline?.difference(DateTime.now()));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cxActive = widget.cxWorks
        .where((w) => !w.finished && !w.expired)
        .length;
    final total = cxActive + widget.todos.length + widget.cxExams.length;
    final collapsible = total > _collapsedCount;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.sm,
      ),
      // 整卡可点 = 展开/收起：箭头只在右上角的话，手指得瞄准一颗 20dp 的图标；
      // 卡片本身是一个整体的"折叠块"，点哪儿都该展开（行内的点按优先，
      // 那是进作业详情）。
      onTap: collapsible ? () => setState(() => _expanded = !_expanded) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCardTitle(
            '待办事项',
            icon: Icons.assignment_outlined,
            count: '$total 项',
            trailing: collapsible
                ? Padding(
                    padding: const EdgeInsets.only(left: AppSpace.sm),
                    child: AppChevronFlip(
                      open: _expanded,
                      size: 20,
                      color: p.textSecondary,
                    ),
                  )
                : null,
          ),
          _buildBody(context),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final items =
        <
          ({
            String id,
            String title,
            String course,
            String source,
            String typeLabel,
            DateTime? deadline,
            String deadlineText,
            VoidCallback onTap,
          })
        >[];

    for (final t in widget.todos) {
      items.add((
        id: 'tron_${t.id}',
        title: t.title,
        course: LifeTodoCard.cleanCourseName(t.courseName),
        source: '一网畅学',
        typeLabel: t.typeLabel,
        deadline: t.deadline,
        deadlineText: _ddlCountdown(t.deadline),
        onTap: () => widget.onOpenTodo(t),
      ));
    }

    for (final w in widget.cxWorks) {
      if (w.finished || w.expired) continue;
      final dt = w.dueAt;
      items.add((
        id: 'cx_${w.workId}',
        title: w.title,
        course: LifeTodoCard.cleanCourseName(w.courseName),
        source: '学习通',
        typeLabel: '作业',
        deadline: dt,
        deadlineText: dt != null ? _ddlCountdown(dt) : w.deadline,
        onTap: () => widget.onOpenCxWork(w),
      ));
    }

    // 学习通考试：状态（待考/已结束）+ 剩余时间都由接口给，这里只做排序
    for (final e in widget.cxExams) {
      final onOpen = widget.onOpenCxExam;
      final remaining = e.exam.remaining;
      items.add((
        id: 'cxexam_${e.course.courseId}_${e.exam.id}',
        title: e.exam.title,
        course: LifeTodoCard.cleanCourseName(e.course.name),
        source: '学习通',
        typeLabel: '考试',
        deadline: _remainingDeadline(remaining),
        deadlineText: remaining.isNotEmpty
            ? remaining
            : (e.exam.status.isEmpty ? '' : e.exam.status),
        onTap: onOpen == null ? () {} : () => onOpen(e.course, e.exam),
      ));
    }

    items.sort((a, b) {
      if (a.deadline == null && b.deadline == null) return 0;
      if (a.deadline == null) return 1;
      if (b.deadline == null) return -1;
      return a.deadline!.compareTo(b.deadline!);
    });

    if (items.isEmpty) {
      final err = widget.todosError ?? widget.cxError;
      // 「取不到」和「没有」必须分开：错误态带重试，空态才是「暂无」
      if (err != null) {
        return Center(
          child: AsyncStateView(
            compact: true,
            error: err,
            onRetry: widget.onRetry,
          ),
        );
      }
      return const Center(
        child: AsyncStateView(compact: true, emptyText: '暂无待办作业'),
      );
    }

    // 收起时只铺前几条：右上角箭头负责展开
    final shown = _expanded
        ? items
        : items.take(_collapsedCount).toList(growable: false);

    final list = Column(
      children: <Widget>[
        const SizedBox(height: AppSpace.sm),
        for (var i = 0; i < shown.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          _todoRow(context, shown[i]),
        ],
      ],
    );

    // 展开/收起要有过渡：原来是直接增删行，高度是"啪"地跳一下。
    // 用 AnimatedSize 让**高度**平滑变化（多出来的行被裁在容器里，随高度长出来），
    // 行本身不做位移/缩放——列表变长时逐行动反而晕。
    //
    // 系统开了「移除动画」时绕开 AnimatedSize：`RenderAnimatedSize` 在
    // duration 为 0 时会在自己的 performLayout 里重新标脏，直接触发断言。
    final duration = AppMotion.of(context, AppMotion.base);
    if (duration == Duration.zero) return list;
    return AnimatedSize(
      duration: duration,
      curve: AppMotion.standard,
      alignment: Alignment.topCenter,
      clipBehavior: Clip.hardEdge,
      child: list,
    );
  }

  Widget _todoRow(
    BuildContext context,
    ({
      String id,
      String title,
      String course,
      String source,
      String typeLabel,
      DateTime? deadline,
      String deadlineText,
      VoidCallback onTap,
    })
    item,
  ) {
    final p = context.palette;
    final isTron = item.source == '一网畅学';
    final isExam = item.typeLabel == '考试';
    // 行的**底色**铺满整行，但**可点区只有内容块**：
    // 内边距留在 AppPressable 外面，所以点行内边距 / 行尾空白会落到卡片上，
    // 走「整卡展开/收起」。之前内边距在可点区里，整行都是"进作业"的死区，
    // 看起来就像展开判定被作业行整块吃掉了。
    return Container(
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      child: AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        tooltip: '打开${item.typeLabel}：${item.title}',
        onTap: item.onTap,
        builder: (context, pressed) => PressScaleContent(
          pressed: pressed,
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                        height: AppType.lineSnug,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Row(
                      children: <Widget>[
                        AppTag(
                          item.source,
                          color: isTron ? p.info : p.usstRedText,
                          background: isTron ? p.infoBg : p.redTintBg,
                          dense: true,
                        ),
                        // 「考试」单独标出来：它比作业更该被看见。
                        // 作业不标——来源 + 课程名已经够，多一个标签反而挤。
                        if (isExam) ...<Widget>[
                          const SizedBox(width: 4),
                          AppTag(
                            '考试',
                            color: p.warningText,
                            background: p.warningBg,
                            dense: true,
                          ),
                        ],
                        const SizedBox(width: AppRadius.xs),
                        Expanded(
                          child: Text(
                            item.course,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (item.deadlineText.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: AppSpace.sm),
                  child: Text(
                    item.deadlineText,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      fontWeight: FontWeight.w600,
                      color: _ddlColor(context, item.deadline),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
