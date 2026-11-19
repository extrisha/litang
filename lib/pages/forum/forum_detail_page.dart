import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/app_exception.dart';
import '../../data/async_controller.dart';
import '../../data/forum/forum_form_helper.dart';
import '../../data/forum/forum_models.dart';
import '../../data/forum/forum_repository.dart';
import '../../widgets/app_detail_header.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/async_state.dart';
import 'widgets/compose_sheet.dart';
import 'widgets/forum_cards.dart';

/// 理评评价库详情页：聚合概览 + 历史已审核评价列表 + 补充评价引导。
class ForumDetailPage extends StatefulWidget {
  const ForumDetailPage({
    super.key,
    required this.repository,
    required this.subjectId,
    this.formConfig = ForumFormConfig.defaults,
    this.submitHistory,
    this.studentIdOverride,
    this.onOpenForm,
  });

  final ForumRepository repository;
  final String subjectId;
  final ForumFormConfig formConfig;
  final ForumSubmitHistory? submitHistory;
  final String? studentIdOverride;
  final ForumFormOpener? onOpenForm;

  @override
  State<ForumDetailPage> createState() => _ForumDetailPageState();
}

class _ForumDetailPageState extends State<ForumDetailPage> {
  final ScrollController _scroll = ScrollController();

  final AsyncController<ForumSubject> _detail = AsyncController<ForumSubject>(
    fallbackError: '读取失败，请重试',
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await _detail.run(() async {
      try {
        return await widget.repository.byId(widget.subjectId);
      } on ForumLoadException catch (e) {
        throw AppException(AppFailure.unknown, e.message);
      }
    });
  }

  Future<void> _toggleFavorite() async {
    final subject = _detail.data;
    if (subject == null) return;
    HapticFeedback.selectionClick();
    try {
      final next = await widget.repository.toggleFavorite(subject.id);
      if (!mounted) return;
      _detail.seed(next);
      AppToast.show(context, next.favorited ? '已收藏' : '已取消收藏');
    } on Object {
      AppToast.show(context, '操作失败，请重试');
    }
  }

  Future<void> _openFormGuide(ForumSubject subject) async {
    final res = await showAppSheet<ForumFormResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ComposeSheet(
        repository: widget.repository,
        category: subject.category,
        initialTarget: ForumFormTarget.fromSubject(subject),
        formConfig: widget.formConfig,
        submitHistory: widget.submitHistory,
        studentIdOverride: widget.studentIdOverride,
      ),
    );
    if (res == null || !mounted) return;
    final opener = widget.onOpenForm;
    if (opener != null) {
      await opener(res.target, res.uri);
    } else {
      await openForumFormWebView(context, res.target, res.uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _detail,
      builder: (context, _) {
        final p = context.palette;
        final subject = _detail.data;
        return Scaffold(
          backgroundColor: p.bg,
          appBar: AppBar(
            title: Text(
              subject == null
                  ? '理评'
                  : (subject.isCourse ? '课程评价' : '食堂窗口'),
            ),
            actions: <Widget>[
              if (subject != null)
                IconButton(
                  tooltip: subject.favorited ? '取消收藏' : '收藏',
                  onPressed: _toggleFavorite,
                  icon: Icon(
                    subject.favorited
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    color: subject.favorited ? p.usstRedText : null,
                  ),
                ),
            ],
          ),
          body: SafeArea(
            child: Column(
              children: <Widget>[
                Expanded(child: _body(subject)),
                if (subject != null) _bottomBar(subject),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _body(ForumSubject? subject) {
    final p = context.palette;
    if (_detail.loading) {
      return const AsyncStateView(loading: true);
    }
    if (_detail.error != null) {
      return AsyncStateView(error: _detail.error, onRetry: _load);
    }
    if (subject == null) {
      return const AsyncStateView(emptyText: '这条内容已经不在了');
    }

    return AppScrollList.children(
      controller: _scroll,
      padding: const EdgeInsets.all(AppSpace.lg),
      children: <Widget>[
        _overviewCard(subject),
        const SizedBox(height: AppSpace.xl),
        Row(
          children: <Widget>[
            Text(
              '已收录评价',
              style: TextStyle(
                fontSize: AppType.callout,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                height: AppType.lineSnug,
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Text(
              '${subject.reviews.length}',
              style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        if (subject.reviews.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xl),
            child: Center(
              child: Text(
                '暂无详细文字评价，欢迎补充第一条',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textMuted,
                ),
              ),
            ),
          )
        else
          for (final r in subject.reviews) ...<Widget>[
            ReviewItemCard(item: r),
            const SizedBox(height: AppSpace.sm),
          ],
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }

  Widget _overviewCard(ForumSubject subject) {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppDetailHeader(
            title: subject.title,
            subtitle: subject.subtitle.isEmpty ? null : subject.subtitle,
            trailing: RatingBadge(rating: subject.avgRating),
            tags: <Widget>[
              for (final t in subject.topTags) TagPill(label: t),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Row(
            children: <Widget>[
              if (subject.meta.isNotEmpty) ...<Widget>[
                Expanded(
                  child: Text(
                    subject.meta,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
              ] else
                const Spacer(),
              Text(
                '共 ${subject.reviewCount} 条评价 · 更新于 ${formatForumTime(subject.updatedAt)}',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _bottomBar(ForumSubject subject) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.divider)),
      ),
      child: Row(
        children: <Widget>[
          OutlinedButton.icon(
            onPressed: _toggleFavorite,
            icon: Icon(
              subject.favorited
                  ? Icons.bookmark_rounded
                  : Icons.bookmark_border_rounded,
              size: 18,
            ),
            label: Text(subject.favorited ? '已收藏' : '收藏'),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: FilledButton.icon(
              onPressed: () => _openFormGuide(subject),
              style: FilledButton.styleFrom(backgroundColor: p.usstRed),
              icon: const Icon(Icons.rate_review_outlined, size: 18),
              label: const Text('补充评价 / 纠错'),
            ),
          ),
        ],
      ),
    );
  }
}
