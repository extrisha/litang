import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/exam_schedule.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

/// 考试安排卡片（教务处：期中 / 期末这类排考）。
///
/// 显示规则：
///   * **自动隐藏已结束场次**，只保留待考 / 进行中 / 时间待公布；
///   * **没有待考场次且无错时不占位**（学期初或全部考完后不留空白卡）；
///   * 拉取失败**而且**没有可用数据时 → 卡片出现并给重试；
///   * 有旧数据时刷新失败 → 照常显示，上面补一条「下面是上次的结果」。
class LifeExamCard extends StatelessWidget {
  const LifeExamCard({
    super.key,
    required this.exams,
    this.error,
    this.onRetry,
    this.onTapExam,
    this.now,
  });

  final List<LmsExam> exams;

  /// 最近一次拉取失败的原因（有旧数据时也会传）
  final String? error;
  final VoidCallback? onRetry;
  final void Function(LmsExam exam)? onTapExam;

  /// 仅供测试注入当前时间。
  final DateTime Function()? now;

  /// 过滤掉已结束场次，并按开考时间升序排列（时间未公布排最后）。
  static List<LmsExam> visibleExams(List<LmsExam> exams, {DateTime? now}) {
    final currentNow = now ?? DateTime.now();
    final active = exams.where((e) => !e.isFinished(now: currentNow)).toList();
    active.sort((a, b) {
      final sa = a.startAt;
      final sb = b.startAt;
      if (sa == null && sb == null) return 0;
      if (sa == null) return 1;
      if (sb == null) return -1;
      return sa.compareTo(sb);
    });
    return active;
  }

  @override
  Widget build(BuildContext context) {
    final currentNow = now?.call() ?? DateTime.now();
    final visible = visibleExams(exams, now: currentNow);

    // 没待考场次且无错就不占位（失败且有待考数据的走下面那一支）
    if (visible.isEmpty && error == null) {
      return const SizedBox.shrink();
    }

    final body = visible.isEmpty
        // 没有数据 + 失败：和「待办」「签到」一样交给 AsyncStateView
        ? Padding(
            padding: const EdgeInsets.only(
              left: AppSpace.lg,
              right: AppSpace.lg,
              bottom: AppSpace.lg,
            ),
            child: Center(
              child: AsyncStateView(
                compact: true,
                error: error,
                onRetry: onRetry,
              ),
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (error != null) ...<Widget>[
                Padding(
                  padding: const EdgeInsets.only(
                    left: AppSpace.lg,
                    right: AppSpace.lg,
                    bottom: AppSpace.sm,
                  ),
                  child: AppNoticeBlock(
                    tone: AppNoticeTone.warning,
                    dense: true,
                    margin: EdgeInsets.zero,
                    message: '$error（下面是上次的结果）',
                  ),
                ),
              ],
              const AppInsetDivider(
                indent: AppSpace.lg,
                endIndent: AppSpace.lg,
              ),
              for (var i = 0; i < visible.length; i++) ...<Widget>[
                if (i > 0)
                  const AppInsetDivider(
                    indent: AppSpace.lg,
                    endIndent: AppSpace.lg,
                  ),
                _examTile(context, visible[i], currentNow),
              ],
            ],
          );

    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppCardTitle(
            '考试安排',
            icon: PhosphorIconsRegular.exam,
            iconRole: AppAccentRole.exam,
            count: visible.isEmpty ? null : '${visible.length} 场',
            padding: EdgeInsets.only(
              left: AppSpace.lg,
              top: AppSpace.lg,
              right: AppSpace.lg,
              bottom: visible.isEmpty ? AppSpace.md : AppSpace.snug,
            ),
          ),
          // 错误 → 数据 的切换是淡入淡出，不是"啪"地换一块
          MotionSwitcher(
            child: KeyedSubtree(
              key: ValueKey<String>(
                visible.isEmpty ? 'error' : 'list:${visible.length}',
              ),
              child: body,
            ),
          ),
        ],
      ),
    );
  }

  Widget _examTile(BuildContext context, LmsExam exam, DateTime currentNow) {
    final p = context.palette;
    final role = context.skin.roleOf(AppAccentRole.exam);
    final countdown = examCountdownOf(exam, now: currentNow);
    final showCountdownTag = countdown.urgency != ExamUrgency.pending;
    final (tagColor, tagBg) = switch (countdown.urgency) {
      ExamUrgency.ongoing || ExamUrgency.today => (p.danger, p.dangerBg),
      ExamUrgency.tomorrow || ExamUrgency.soon => (p.warningText, p.warningBg),
      _ => (role?.fg ?? p.usstRedText, role?.bg ?? p.redTintBg),
    };

    // 第二行：哪一场 · 在哪（含座位号） · 找谁。教务没给考试名称时用学期兜底。
    final label = exam.examName.isNotEmpty ? exam.examName : exam.termLabel;
    final detail = <String>[
      if (label.isNotEmpty) label,
      if (exam.roomWithSeat.isNotEmpty) exam.roomWithSeat,
      if (exam.teacher.isNotEmpty) exam.teacher,
    ];

    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  exam.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Text(
                exam.timePending ? '时间待公布' : exam.timeText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.caption1,
                  fontWeight: FontWeight.w600,
                  color: exam.timePending ? p.warningText : p.textPrimary,
                ),
              ),
            ],
          ),
          if (showCountdownTag || detail.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xs),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                if (showCountdownTag) ...<Widget>[
                  AppTag(
                    countdown.label,
                    color: tagColor,
                    background: tagBg,
                    dense: true,
                  ),
                  if (detail.isNotEmpty) const SizedBox(width: AppSpace.sm),
                ],
                if (detail.isNotEmpty)
                  Expanded(
                    child: Text(
                      detail.join(' · '),
                      maxLines: 2,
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
        ],
      ),
    );

    final onTap = onTapExam;
    if (onTap == null) {
      return content;
    }
    return AppPressable(
      onTap: () => onTap(exam),
      builder: (context, pressed) =>
          PressScaleContent(pressed: pressed, child: content),
    );
  }
}
