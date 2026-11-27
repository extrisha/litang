import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/date_format.dart';
import '../../../data/forum/forum_models.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';

/// 相对时间：列表与评价卡片里更好扫读。
String formatForumTime(DateTime at) {
  if (at.millisecondsSinceEpoch <= 0) return '未知时间';
  final diff = DateTime.now().difference(at);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return DateFmt.md(at);
}

/// 评分徽章：星星 + 分数。
class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppTag(
      rating.toStringAsFixed(1),
      leading: Icons.star_rounded,
      color: p.warningText,
      background: p.warningBg,
      borderColor: p.warningBorder,
      dense: true,
      emphasis: true,
    );
  }
}

/// 标签 pill
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppTag(label, color: p.textSecondary, dense: true);
  }
}

/// 聚合评价库卡片（课程或食堂窗口）。
class SubjectCard extends StatelessWidget {
  const SubjectCard({
    super.key,
    required this.subject,
    this.onTap,
    this.onFavorite,
  });

  final ForumSubject subject;
  final VoidCallback? onTap;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return AppCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  subject.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              RatingBadge(rating: subject.avgRating),
            ],
          ),
          if (subject.subtitle.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xxs),
            Text(
              subject.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          ],
          if (subject.topTags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.xs,
              runSpacing: AppSpace.xs,
              children: <Widget>[
                for (final t in subject.topTags.take(5)) TagPill(label: t),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.md),
          Row(
            children: <Widget>[
              if (subject.meta.isNotEmpty)
                Flexible(
                  child: Text(
                    subject.meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.textMuted,
                    ),
                  ),
                ),
              if (subject.meta.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
                  child: Text(
                    '·',
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.textMuted,
                    ),
                  ),
                ),
              Text(
                '${subject.reviewCount} 条评价',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              AppPressable(
                tooltip: subject.favorited ? '取消收藏' : '收藏',
                borderRadius: BorderRadius.circular(AppRadius.xs),
                onTap: onFavorite,
                builder: (context, pressed) => PressScaleContent(
                  pressed: pressed,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: Center(
                      child: AnimatedSwitcher(
                        duration: AppMotion.of(context, AppMotion.quick),
                        switchInCurve: AppMotion.standard,
                        switchOutCurve: AppMotion.exit,
                        child: Icon(
                          subject.favorited
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          key: ValueKey<bool>(subject.favorited),
                          size: 18,
                          color: subject.favorited
                              ? p.usstRedText
                              : p.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 详情页中的单条历史评价卡片。
class ReviewItemCard extends StatelessWidget {
  const ReviewItemCard({super.key, required this.item});

  final ForumReviewItem item;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              RatingBadge(rating: item.rating),
              if (item.term.isNotEmpty) ...<Widget>[
                const SizedBox(width: AppSpace.sm),
                Text(
                  item.term,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ],
              const Spacer(),
              Text(
                formatForumTime(item.createdAt),
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
          if (item.tags.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.xs,
              runSpacing: AppSpace.xs,
              children: <Widget>[for (final t in item.tags) TagPill(label: t)],
            ),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            item.body,
            style: TextStyle(
              fontSize: AppType.subhead,
              color: p.textPrimary,
              height: AppType.lineNormal,
            ),
          ),
        ],
      ),
    );
  }
}
