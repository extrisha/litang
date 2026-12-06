import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

/// 考试安排卡片（教务处：期中 / 期末这类排考）。
///
/// 一学期就那么几场，直接铺开（以前是固定 `height: 150` 的内嵌 `ListView`：
/// 文字放大就裁，还在整页滚动里再套一层滚动）。
///
/// 显示规则：
///   * **有考试才出现**——没考试就整块不占位（排考通常学期后半才录入，
///     学期初挂一张空卡只是噪音）；
///   * 拉取失败**而且**没有旧数据 → 卡片出现并给重试（「取不到」不能装成
///     「没有」，否则用户以为这学期不考试）；
///   * 有旧数据时刷新失败 → 照常显示，上面补一条「下面是上次的结果」。
///
/// 动效走全站同一套：状态切换用 [MotionSwitcher] 交叉淡化（和
/// `AsyncStateView` 一样），时长/曲线都来自 [AppMotion]，系统开了「移除动画」
/// 时自动退化成硬切。
class LifeExamCard extends StatelessWidget {
  const LifeExamCard({
    super.key,
    required this.exams,
    this.error,
    this.onRetry,
  });

  final List<LmsExam> exams;

  /// 最近一次拉取失败的原因（有旧数据时也会传）
  final String? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    // 没考试就不占位（失败且有旧数据的走下面那一支）
    if (exams.isEmpty && error == null) {
      return const SizedBox.shrink();
    }
    // 按考试时间升序，时间没公布的排在最后（它们没法比较先后）
    final sorted = <LmsExam>[...exams]
      ..sort((a, b) {
        final sa = a.startAt;
        final sb = b.startAt;
        if (sa == null && sb == null) return 0;
        if (sa == null) return 1;
        if (sb == null) return -1;
        return sa.compareTo(sb);
      });

    final body = exams.isEmpty
        // 没有数据 + 失败：和「待办」「签到」一样交给 AsyncStateView
        ? Center(
            child: AsyncStateView(
              compact: true,
              error: error,
              onRetry: onRetry,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              if (error != null) ...<Widget>[
                const SizedBox(height: AppSpace.sm),
                AppNoticeBlock(
                  tone: AppNoticeTone.warning,
                  dense: true,
                  margin: EdgeInsets.zero,
                  message: '$error（下面是上次的结果）',
                ),
              ],
              const SizedBox(height: AppSpace.snug),
              for (var i = 0; i < sorted.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: AppSpace.sm),
                _examTile(context, sorted[i]),
              ],
            ],
          );

    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.md,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCardTitle(
            '考试安排',
            icon: Icons.event_note_outlined,
            iconRole: AppAccentRole.exam,
            count: exams.isEmpty ? null : '${exams.length} 场',
          ),
          // 错误 → 数据 的切换是淡入淡出，不是"啪"地换一块
          MotionSwitcher(
            child: KeyedSubtree(
              key: ValueKey<String>(
                exams.isEmpty ? 'error' : 'list:${exams.length}',
              ),
              child: body,
            ),
          ),
        ],
      ),
    );
  }

  /// 一条考试：课程名 + 右侧考试时间；下面一行是「考试名称 · 考场 · 老师」。
  ///
  /// 之前 `examName`（ksmc，例如「2025-2026-2学期期末考试」）和 `teacher`
  /// （jsxx）解析了却**从来没显示**，用户只能看到课程名和时间——不知道是哪一场、
  /// 也不知道找谁。时间移到右侧：它是这张卡里最该被一眼看到的东西。
  Widget _examTile(BuildContext context, LmsExam exam) {
    final p = context.palette;
    // 第二行：哪一场 · 在哪 · 找谁。教务没给考试名称时用学期兜底，
    // 免得这一行只剩「一教 302 · 张老师」看不出这是哪场考试。
    final label = exam.examName.isNotEmpty ? exam.examName : exam.termLabel;
    final detail = <String>[
      if (label.isNotEmpty) label,
      if (exam.location.isNotEmpty) exam.room,
      if (exam.teacher.isNotEmpty) exam.teacher,
    ];
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        // 和「待办」「签到」的行一样：浅灰底 + 中圆角
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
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
          if (detail.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xs),
            Text(
              detail.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
