import 'package:flutter/material.dart';

import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/date_format.dart';
import '../../../data/forum/forum_models.dart';

/// 相对时间：列表里「3 小时前」比「11-14 09:12」更好扫读。
String formatForumTime(DateTime at) {
  final diff = DateTime.now().difference(at);
  if (diff.inMinutes < 1) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return DateFmt.md(at);
}

/// 评分徽章：星星 + 分数。
///
/// 金色系走警告色家族（同一 App 不再有两套琥珀）。
class RatingBadge extends StatelessWidget {
  const RatingBadge({super.key, required this.rating});

  final double rating;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.xs,
        vertical: AppSpace.xxs,
      ),
      decoration: BoxDecoration(
        color: AppColors.warningBg,
        borderRadius: BorderRadius.circular(AppRadius.xs),
        border: Border.all(color: AppColors.warningBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(Icons.star_rounded, size: 13, color: AppColors.warning),
          const SizedBox(width: AppSpace.xxs),
          Text(
            rating.toStringAsFixed(1),
            style: const TextStyle(
              fontSize: AppType.caption1,
              fontWeight: FontWeight.w700,
              color: AppColors.warningText,
            ),
          ),
        ],
      ),
    );
  }
}

/// 标签 pill
class TagPill extends StatelessWidget {
  const TagPill({super.key, required this.label, this.highlighted = false});

  final String label;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.xs,
        vertical: AppSpace.xxs,
      ),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.redTint : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(AppRadius.micro),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: AppType.caption2,
          color: highlighted ? AppColors.usstRed : AppColors.textSecondary,
        ),
      ),
    );
  }
}

/// 帖子底部互动栏：点赞 / 评论数 / 收藏。
class PostActionBar extends StatelessWidget {
  const PostActionBar({
    super.key,
    required this.post,
    this.onLike,
    this.onComment,
    this.onFavorite,
  });

  final ForumPost post;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Text(
          '${post.author} · ${formatForumTime(post.createdAt)}',
          style: const TextStyle(
            fontSize: AppType.caption2,
            color: AppColors.textMuted,
          ),
        ),
        if (post.mine) ...<Widget>[
          const SizedBox(width: AppRadius.xs),
          const TagPill(label: '我发布的', highlighted: true),
        ],
        const Spacer(),
        _action(
          icon: post.liked
              ? Icons.favorite_rounded
              : Icons.favorite_border_rounded,
          label: '${post.likes}',
          active: post.liked,
          onTap: onLike,
        ),
        const SizedBox(width: AppSpace.md),
        _action(
          icon: Icons.mode_comment_outlined,
          label: '${post.comments.length}',
          active: false,
          onTap: onComment,
        ),
        const SizedBox(width: AppSpace.md),
        _action(
          icon: post.favorited
              ? Icons.bookmark_rounded
              : Icons.bookmark_border_rounded,
          label: '',
          active: post.favorited,
          onTap: onFavorite,
        ),
      ],
    );
  }

  Widget _action({
    required IconData icon,
    required String label,
    required bool active,
    VoidCallback? onTap,
  }) {
    final color = active ? AppColors.usstRed : AppColors.textMuted;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.xs),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.xs,
          vertical: AppSpace.xxs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 16, color: color),
            if (label.isNotEmpty) ...<Widget>[
              const SizedBox(width: AppSpace.xxs),
              Text(
                label,
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: color,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 选课评价卡片
class ReviewCard extends StatelessWidget {
  const ReviewCard({
    super.key,
    required this.post,
    this.onTap,
    this.onLike,
    this.onComment,
    this.onFavorite,
    this.onLongPress,
  });

  final ForumPost post;
  final VoidCallback? onTap;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onFavorite;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      post.courseName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.cardTitleStrong,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  RatingBadge(rating: post.rating),
                ],
              ),
              if (post.teacher.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.xxs),
                Text(
                  post.teacher,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
              if (post.tags.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.sm),
                Wrap(
                  spacing: AppRadius.xs,
                  runSpacing: AppRadius.xs,
                  children: <Widget>[
                    for (final t in post.tags) TagPill(label: t),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.sm),
              Text(
                post.body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppType.subhead,
                  color: AppColors.textPrimary,
                  height: AppType.lineNormal,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              PostActionBar(
                post: post,
                onLike: onLike,
                onComment: onComment,
                onFavorite: onFavorite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 找搭子卡片
class PartnerCard extends StatelessWidget {
  const PartnerCard({
    super.key,
    required this.post,
    this.onTap,
    this.onLike,
    this.onComment,
    this.onFavorite,
    this.onLongPress,
  });

  final ForumPost post;
  final VoidCallback? onTap;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onFavorite;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final full = !post.joinable;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.sm,
                        vertical: AppSpace.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: full
                            ? AppColors.surfaceMuted
                            : AppColors.redTint,
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                      ),
                      child: Text(
                        post.courseName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          fontWeight: FontWeight.w600,
                          color: full
                              ? AppColors.textSecondary
                              : AppColors.usstRed,
                        ),
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    full ? '已满员' : '还差 ${post.remaining} 人',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      fontWeight: full ? FontWeight.w400 : FontWeight.w600,
                      color: full
                          ? AppColors.textMuted
                          : AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.sm),
              Text(
                post.body,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                  color: full ? AppColors.textSecondary : AppColors.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              PostActionBar(
                post: post,
                onLike: onLike,
                onComment: onComment,
                onFavorite: onFavorite,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
