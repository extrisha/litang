import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_surfaces.dart';

/// 课程详情里的一条「作业 / 考试 / 内容」卡。
///
/// 之前学习通和一网畅学各自的作业卡、考试卡是四份实现：学习通作业是
/// 「标题 + 状态·分数 | 截止」，学习通考试是「图标块 + 标题 + 剩余 | 状态·分数」，
/// 一网畅学作业是「图标 + 标题 + 描述 + 截止」，一网畅学考试又是另一个组合。
/// 同一件事（一门课里的一条待办事项）在四个地方四种长相，还各挂一个用不上的图标。
///
/// 现在只有这一份，字段按"这条东西是什么、什么时候、什么状态"三段：
///
/// ```
/// 标题                                   →
/// 副标题（描述 / 附件名，最多两行）
/// 左下状态（未交 / 已完成 · 85 分）        右下时间（截止 / 考试时段）
/// ```
///
/// 图标一律不要：一排卡里每张都挂同一个教务/文件图标，等于没有信息量，
/// 反而把标题挤窄。状态用文字表达，颜色只用在"状态"那一段上。
class AppCourseItemCard extends StatelessWidget {
  const AppCourseItemCard({
    super.key,
    required this.title,
    this.subtitle,
    this.status,
    this.statusColor,
    this.time,
    this.chevron = false,
    this.onTap,
  });

  final String title;

  /// 副标题：描述优先，没有描述时用附件名（最多两行）
  final String? subtitle;

  /// 左下角状态（「未交」「已完成 · 85 分」「进行中」）
  final String? status;

  /// 状态文字的颜色，默认次要色。不交/逾期用红、有分数用绿，由调用方决定。
  final Color? statusColor;

  /// 右下角时间（「截止 …」「2026-01-05 09:00 ~ 11:00」）
  final String? time;

  /// 右侧箭头：能进去看详情的那类（考试、讨论）才给
  final bool chevron;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final subtitle = this.subtitle;
    final status = this.status;
    final time = this.time;
    final hasStatus = status != null && status.isNotEmpty;
    final hasTime = time != null && time.isNotEmpty;

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    height: AppType.lineSnug,
                  ),
                ),
              ),
              if (chevron)
                Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: p.textSecondary,
                ),
            ],
          ),
          if (subtitle != null && subtitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            Text(
              subtitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.footnote,
                height: AppType.lineNormal,
                color: p.textSecondary,
              ),
            ),
          ],
          if (hasStatus || hasTime) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            // 时间那一段给个上限（60% 宽）：考试时段这种长文案会先把状态挤没，
            // 再整行溢出——上限一卡，长的那边自己省略号，状态至少留得住。
            LayoutBuilder(
              builder: (context, constraints) {
                final gap = hasStatus && hasTime ? AppSpace.sm : 0.0;
                final maxTimeWidth = math.max(
                  0.0,
                  (constraints.maxWidth - gap) * 0.6,
                );
                return Row(
                  children: <Widget>[
                    if (hasStatus)
                      Expanded(
                        child: Text(
                          status,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption2,
                            fontWeight: FontWeight.w600,
                            color: statusColor ?? p.textSecondary,
                          ),
                        ),
                      )
                    else
                      const Spacer(),
                    if (hasStatus && hasTime)
                      const SizedBox(width: AppSpace.sm),
                    if (hasTime)
                      ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: maxTimeWidth),
                        child: Text(
                          time,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption2,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
