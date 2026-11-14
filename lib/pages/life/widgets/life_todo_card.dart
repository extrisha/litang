import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_client.dart';
import '../../../data/course_name.dart';
import '../../../data/lms/todo_api.dart';
import '../../../data/task_deadline.dart';
import '../../../widgets/app_surfaces.dart';

/// 待办事项卡片（整合一网畅学待办与学习通作业）
class LifeTodoCard extends StatelessWidget {
  const LifeTodoCard({
    super.key,
    required this.todos,
    required this.cxWorks,
    this.todosError,
    this.cxError,
    required this.onOpenTodo,
    required this.onOpenCxWork,
  });

  final List<LmsTodo> todos;
  final List<ChaoxingWork> cxWorks;
  final String? todosError;
  final String? cxError;
  final void Function(LmsTodo todo) onOpenTodo;
  final void Function(ChaoxingWork work) onOpenCxWork;

  /// 保留这个静态入口给 `WidgetSyncService` 用，实现统一在 [CourseName]。
  static String cleanCourseName(String raw) => CourseName.clean(raw);

  static DateTime? parseTaskDeadline(String raw, {DateTime? now}) =>
      TaskDeadline.parse(raw, now: now);

  static String _humanRemaining(Duration diff) {
    if (diff.isNegative) return '已逾期';
    if (diff.inMinutes < 1) return '即将截止';
    if (diff.inMinutes < 60) return '还有 ${diff.inMinutes} 分钟';
    if (diff.inHours < 24) return '还有 ${diff.inHours} 小时';
    return '还有 ${diff.inDays} 天';
  }

  static String _ddlCountdown(DateTime? deadline) => deadline == null
      ? ''
      : _humanRemaining(deadline.difference(DateTime.now()));

  static Color _urgencyColor(BuildContext context, Duration? diff) {
    final p = context.palette;
    if (diff == null) return p.textSecondary;
    if (diff.isNegative || diff.inHours < 24) return p.usstRed;
    if (diff.inDays < 3) return p.warning;
    return p.textSecondary;
  }

  static Color _ddlColor(BuildContext context, DateTime? deadline) =>
      _urgencyColor(context, deadline?.difference(DateTime.now()));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final cxActive = cxWorks.where((w) => !w.finished && !w.expired).length;
    final tronActive = todos.length;
    final total = cxActive + tronActive;

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.assignment_outlined, size: 18, color: p.usstRed),
              const SizedBox(width: AppSpace.sm),
              Text(
                '待办事项',
                style: TextStyle(
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const Spacer(),
              Text(
                '$total 项',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          _buildUnifiedTodoBody(context),
        ],
      ),
    );
  }

  Widget _buildUnifiedTodoBody(BuildContext context) {
    final p = context.palette;
    final items =
        <
          ({
            String id,
            String title,
            String course,
            String source,
            DateTime? deadline,
            String deadlineText,
            VoidCallback onTap,
          })
        >[];

    for (final t in todos) {
      items.add((
        id: 'tron_${t.id}',
        title: t.title,
        course: cleanCourseName(t.courseName),
        source: '一网畅学',
        deadline: t.deadline,
        deadlineText: _ddlCountdown(t.deadline),
        onTap: () => onOpenTodo(t),
      ));
    }

    for (final w in cxWorks) {
      if (w.finished || w.expired) continue;
      final dt = w.dueAt;
      items.add((
        id: 'cx_${w.workId}',
        title: w.title,
        course: cleanCourseName(w.courseName),
        source: '学习通',
        deadline: dt,
        deadlineText: dt != null ? _ddlCountdown(dt) : w.deadline,
        onTap: () => onOpenCxWork(w),
      ));
    }

    items.sort((a, b) {
      if (a.deadline == null && b.deadline == null) return 0;
      if (a.deadline == null) return 1;
      if (b.deadline == null) return -1;
      return a.deadline!.compareTo(b.deadline!);
    });

    if (items.isEmpty) {
      final err = todosError ?? cxError;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Center(
          child: Text(
            err ?? '暂无待办作业',
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
            ),
          ),
        ),
      );
    }

    return Container(
      constraints: const BoxConstraints(maxHeight: 220),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.only(top: AppSpace.sm),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpace.sm),
        itemBuilder: (context, i) {
          final item = items[i];
          final isTron = item.source == '一网畅学';
          return InkWell(
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: item.onTap,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.md,
              ),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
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
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.xs,
                                vertical: AppSpace.xxs,
                              ),
                              decoration: BoxDecoration(
                                color: isTron ? p.infoBg : p.redTintBg,
                                borderRadius: BorderRadius.circular(
                                  AppRadius.micro,
                                ),
                              ),
                              child: Text(
                                item.source,
                                style: TextStyle(
                                  fontSize: AppType.micro,
                                  fontWeight: FontWeight.w600,
                                  color: isTron ? p.info : p.usstRed,
                                ),
                              ),
                            ),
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
          );
        },
      ),
    );
  }
}
