import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_client.dart';
import '../../../data/chaoxing/chaoxing_course_detail.dart';
import '../../../data/course_name.dart';
import '../../../data/lms/todo_api.dart';
import '../../../data/task_deadline.dart';
import '../../../widgets/app_chevron.dart';
import '../../../widgets/app_expandable_list.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

typedef _TodoItem = ({
  String id,
  String title,
  String course,
  String source,
  String typeLabel,
  bool isExam,
  DateTime? deadline,
  String deadlineText,
  VoidCallback onTap,
});

/// 待办事项卡片（整合一网畅学待办与学习通作业/考试）。
///
/// 采用零嵌套滚动的纵向折叠列表：默认展示前 3 条，超出部分由底部按钮展开，
/// 页面级滑动手势直接交由外层滚动视图处理。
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
    this.now,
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

  /// 仅供测试注入当前时间，验证倒计时按分钟自动刷新。
  final DateTime Function()? now;

  /// 保留这个静态入口给 `WidgetSyncService` 用，实现统一在 [CourseName]。
  static String cleanCourseName(String raw) => CourseName.clean(raw);

  static DateTime? parseTaskDeadline(String raw, {DateTime? now}) =>
      TaskDeadline.parse(raw, now: now);

  @override
  State<LifeTodoCard> createState() => _LifeTodoCardState();
}

class _LifeTodoCardState extends State<LifeTodoCard>
    with WidgetsBindingObserver {
  static const int _collapsedCount = 3;

  bool _expanded = false;
  Timer? _ticker;
  bool _isAppResumed = true;
  bool _isTickerActive = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _syncTicker();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final active = TickerMode.valuesOf(context).enabled;
    if (active != _isTickerActive) {
      _isTickerActive = active;
      _syncTicker();
    }
  }

  @override
  void didUpdateWidget(covariant LifeTodoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台切回前台时可能已经跨过好几分钟，立刻重算一次倒计时和逾期颜色
    if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      _syncTicker();
      if (mounted && _isTickerActive && _hasTickingDeadline()) {
        setState(() {});
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isAppResumed = false;
      _syncTicker();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _ticker = null;
    super.dispose();
  }

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  bool _hasTickingDeadline() {
    final now = _now();
    return widget.todos.any(
          (t) => t.deadline != null && !t.isExpired(now: now),
        ) ||
        widget.cxWorks.any((w) => !_cxWorkExpired(w, now) && w.dueAt != null) ||
        widget.cxExams.any(
          (e) =>
              !e.exam.isFinishedOrExpired(now: now) &&
              e.exam.dueAt(now: now) != null,
        );
  }

  void _syncTicker() {
    if (!mounted ||
        !_isAppResumed ||
        !_isTickerActive ||
        !_hasTickingDeadline()) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(minutes: 1), _onTick);
  }

  void _onTick(Timer _) {
    if (!mounted) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    setState(() {});
    _syncTicker();
  }

  static bool _cxWorkExpired(ChaoxingWork work, DateTime now) {
    if (work.finished || work.expired) return true;
    if (ChaoxingExam.hasEndedText(work.deadline)) return true;
    final due = work.dueAt;
    return due != null && due.isBefore(now);
  }

  @override
  Widget build(BuildContext context) {
    final now = _now();
    final items = _collectTodoItems(
      todos: widget.todos,
      cxWorks: widget.cxWorks,
      cxExams: widget.cxExams,
      now: now,
      onOpenTodo: widget.onOpenTodo,
      onOpenCxWork: widget.onOpenCxWork,
      onOpenCxExam: widget.onOpenCxExam,
    );
    final total = items.length;
    final collapsible = total > _collapsedCount;
    if (!collapsible && _expanded) {
      _expanded = false;
    }
    final err = widget.todosError ?? widget.cxError;

    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppCardTitle(
            '待办事项',
            icon: PhosphorIconsRegular.clipboardText,
            iconRole: AppAccentRole.todo,
            count: '$total 项',
            padding: EdgeInsets.only(
              left: AppSpace.lg,
              top: AppSpace.lg,
              right: AppSpace.lg,
              bottom: items.isEmpty ? AppSpace.md : AppSpace.snug,
            ),
            trailing: collapsible
                ? AppChevronButton(
                    open: _expanded,
                    onTap: () => setState(() => _expanded = !_expanded),
                    tooltip: _expanded ? '收起待办' : '展开全部 $total 项待办',
                  )
                : null,
          ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.lg,
                right: AppSpace.lg,
                bottom: AppSpace.lg,
              ),
              child: Center(
                child: err != null
                    ? AsyncStateView(
                        compact: true,
                        error: err,
                        onRetry: widget.onRetry,
                      )
                    : const AsyncStateView(compact: true, emptyText: '暂无待办作业'),
              ),
            )
          else ...<Widget>[
            const AppInsetDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
            AppExpandableList(
              itemCount: items.length,
              expanded: _expanded,
              collapsedCount: _collapsedCount,
              separator: const AppInsetDivider(
                indent: AppSpace.lg,
                endIndent: AppSpace.lg,
              ),
              itemBuilder: (context, i) => _TodoRow(item: items[i], now: now),
            ),
          ],
        ],
      ),
    );
  }
}

List<_TodoItem> _collectTodoItems({
  required List<LmsTodo> todos,
  required List<ChaoxingWork> cxWorks,
  required List<({ChaoxingCourse course, ChaoxingExam exam})> cxExams,
  required DateTime now,
  required void Function(LmsTodo todo) onOpenTodo,
  required void Function(ChaoxingWork work) onOpenCxWork,
  required void Function(ChaoxingCourse course, ChaoxingExam exam)?
  onOpenCxExam,
}) {
  final items = <_TodoItem>[];

  for (final t in todos) {
    if (t.isExpired(now: now)) continue;
    items.add((
      id: 'tron_${t.id}',
      title: t.title,
      course: LifeTodoCard.cleanCourseName(t.courseName),
      source: '一网畅学',
      typeLabel: t.typeLabel,
      isExam: t.isExamOrQuiz,
      deadline: t.deadline,
      deadlineText: TaskDeadline.remainingLabel(t.deadline, now: now),
      onTap: () => onOpenTodo(t),
    ));
  }

  for (final w in cxWorks) {
    if (_LifeTodoCardState._cxWorkExpired(w, now)) continue;
    final dt = w.dueAt;
    items.add((
      id: 'cx_${w.workId}',
      title: w.title,
      course: LifeTodoCard.cleanCourseName(w.courseName),
      source: '学习通',
      typeLabel: '作业',
      isExam: false,
      deadline: dt,
      deadlineText: dt != null
          ? TaskDeadline.remainingLabel(dt, now: now)
          : w.deadline,
      onTap: () => onOpenCxWork(w),
    ));
  }

  for (final e in cxExams) {
    if (e.exam.isFinishedOrExpired(now: now)) continue;
    final dt = e.exam.dueAt(now: now);
    final remaining = e.exam.remaining;
    final displayText = e.exam.deadlineAt != null
        ? TaskDeadline.remainingLabel(dt, now: now)
        : (remaining.isNotEmpty
              ? remaining
              : (e.exam.status.isEmpty ? '' : e.exam.status));
    items.add((
      id: 'cxexam_${e.course.courseId}_${e.exam.id}',
      title: e.exam.title,
      course: LifeTodoCard.cleanCourseName(e.course.name),
      source: '学习通',
      typeLabel: '考试',
      isExam: true,
      deadline: dt,
      deadlineText: displayText,
      onTap: onOpenCxExam == null
          ? () {}
          : () => onOpenCxExam(e.course, e.exam),
    ));
  }

  items.sort((a, b) {
    final da = a.deadline;
    final db = b.deadline;
    if (da == null && db == null) {
      if (a.isExam != b.isExam) return a.isExam ? -1 : 1;
      final byTitle = a.title.compareTo(b.title);
      return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
    }
    if (da == null) return 1;
    if (db == null) return -1;
    final cmp = da.compareTo(db);
    if (cmp != 0) return cmp;
    if (a.isExam != b.isExam) return a.isExam ? -1 : 1;
    final byTitle = a.title.compareTo(b.title);
    return byTitle != 0 ? byTitle : a.id.compareTo(b.id);
  });

  return items;
}

class _TodoRow extends StatelessWidget {
  const _TodoRow({required this.item, required this.now});

  final _TodoItem item;
  final DateTime now;

  Color _deadlineColor(BuildContext context) {
    final p = context.palette;
    final diff = item.deadline?.difference(now);
    if (diff == null) return p.textSecondary;
    if (diff.isNegative || diff.inHours < 24) return p.danger;
    if (diff.inDays < 3) return p.warningText;
    return p.textSecondary;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isTron = item.source == '一网畅学';
    return AppPressable(
      key: ValueKey<String>('todo-row-${item.id}'),
      tooltip: '打开${item.typeLabel}：${item.title}',
      onTap: item.onTap,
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
                        if (item.isExam) ...<Widget>[
                          const SizedBox(width: AppSpace.xs),
                          AppTag(
                            item.typeLabel,
                            color: p.warningText,
                            background: p.warningBg,
                            dense: true,
                          ),
                        ],
                        const SizedBox(width: AppSpace.tight),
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
                      color: _deadlineColor(context),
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
