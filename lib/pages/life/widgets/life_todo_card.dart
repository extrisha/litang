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

class _LifeTodoCardState extends State<LifeTodoCard>
    with SingleTickerProviderStateMixin {
  /// 收起时铺几条
  static const int _collapsedCount = 3;

  bool _expanded = false;

  /// 展开进度（0 = 收起，1 = 全展开）。
  ///
  /// 和学习通课程详情的章节卡（`ExpansionTile` + `AppMotion.quick/standard`）
  /// 同一档参数：点标题行 → 剩下的几行往下长出来，收起反向播。
  /// 为什么不用 `ExpansionTile` 本身：它是"收起时子项整块不显示"，而这里
  /// 收起态还要留前 3 条预览，两者语义对不上；但节奏和曲线保持完全一致。
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: AppMotion.quick,
  );

  late final Animation<double> _expandCurve = CurvedAnimation(
    parent: _expand,
    curve: AppMotion.standard,
  );

  @override
  void dispose() {
    _expand.dispose();
    super.dispose();
  }

  /// 展开/收起：系统开了「移除动画」就直接跳到终态。
  void _toggle() {
    final next = !_expanded;
    setState(() => _expanded = next);
    if (AppMotion.reduce(context)) {
      _expand.value = next ? 1 : 0;
    } else if (next) {
      _expand.forward();
    } else {
      _expand.reverse();
    }
  }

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
      // 卡片本身**不再是按钮**：点和作业无关的空白不该有反应
      // （之前整卡可点，点哪儿都能展开，等于到处是热区）。
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // 展开/收起的唯一入口 = 标题行（含右侧箭头），和学习通课程详情
          // 里"点章节往下展开"是同一个交互。
          AppPressable(
            tooltip: collapsible
                ? (_expanded ? '收起待办' : '展开全部 $total 项待办')
                : null,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: collapsible ? _toggle : null,
            builder: (context, pressed) => PressScaleContent(
              pressed: pressed,
              child: AppCardTitle(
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
            ),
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
    // 前 N 条常驻；多出来的那一截始终构建、由 [_expandCurve] 控制高度与透明度
    // 一起进场（收起时 sizeFactor = 0，占位为 0）。
    //
    // 注意不能像以前那样"展开才把多出来的行塞进列表"：那样 SizeTransition
    // 在收起态根本不存在，点展开时还是瞬间多出一截。
    final head = items.take(_collapsedCount).toList(growable: false);
    final tail = items.length > _collapsedCount
        ? items.skip(_collapsedCount).toList(growable: false)
        : const <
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

    return Column(
      children: <Widget>[
        const SizedBox(height: AppSpace.sm),
        for (var i = 0; i < head.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(height: AppSpace.sm),
          _todoRow(context, head[i]),
        ],
        if (tail.isNotEmpty)
          SizeTransition(
            sizeFactor: _expandCurve,
            alignment: Alignment.topCenter,
            child: FadeTransition(
              opacity: _expandCurve,
              child: Column(
                children: <Widget>[
                  for (var i = 0; i < tail.length; i++) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    _todoRow(context, tail[i]),
                  ],
                ],
              ),
            ),
          ),
      ],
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
    // 整行（含内边距）都是"打开作业"的热区。行的视觉范围 = 可点范围。
    //
    // 展开入口只留标题行（见 build）：卡片自身不再可点，所以行间空隙、
    // 底部留白点了没有任何反应。
    return Container(
      // 行级 key：测试要量"行"的实际矩形（文字矩形比行小一圈，用它算空隙会
      // 落回行内部，结论正好反过来）
      key: ValueKey<String>('todo-row-${item.id}'),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        tooltip: '打开${item.typeLabel}：${item.title}',
        onTap: item.onTap,
        builder: (context, pressed) => PressScaleContent(
          pressed: pressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.md,
            ),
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
      ),
    );
  }
}
