import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../widgets/app_alert.dart';
import '../../widgets/app_toast.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/forum/forum_models.dart';
import '../../data/forum/forum_repository.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/async_state.dart';
import 'widgets/forum_cards.dart';

/// 理评帖子详情：正文 + 互动 + 评论。
///
/// 数据一律经 [ForumRepository]（现在只有内存实现），页面不持有业务规则。
class ForumDetailPage extends StatefulWidget {
  const ForumDetailPage({
    super.key,
    required this.repository,
    required this.postId,
  });

  final ForumRepository repository;
  final String postId;

  @override
  State<ForumDetailPage> createState() => _ForumDetailPageState();
}

class _ForumDetailPageState extends State<ForumDetailPage> {
  final TextEditingController _comment = TextEditingController();
  final FocusNode _commentFocus = FocusNode();
  final ScrollController _scroll = ScrollController();

  ForumPost? _post;
  bool _loading = true;
  String? _error;
  bool _sending = false;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _comment.dispose();
    _commentFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final post = await widget.repository.byId(widget.postId);
      if (!mounted) return;
      setState(() {
        _post = post;
        _loading = false;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is ForumValidationException ? e.firstMessage : '读取失败，请重试';
        _loading = false;
      });
    }
  }

  void _apply(ForumPost post) {
    if (!mounted) return;
    setState(() {
      _post = post;
      _changed = true;
    });
  }

  Future<void> _toggleLike() async {
    final post = _post;
    if (post == null) return;
    HapticFeedback.selectionClick();
    try {
      _apply(await widget.repository.toggleLike(post.id));
    } on Object {
      _toast('操作失败，请重试');
    }
  }

  Future<void> _toggleFavorite() async {
    final post = _post;
    if (post == null) return;
    HapticFeedback.selectionClick();
    try {
      final next = await widget.repository.toggleFavorite(post.id);
      _apply(next);
      _toast(next.favorited ? '已收藏' : '已取消收藏');
    } on Object {
      _toast('操作失败，请重试');
    }
  }

  Future<void> _join() async {
    final post = _post;
    if (post == null) return;
    try {
      final next = await widget.repository.joinPartner(post.id);
      _apply(next);
      _toast(next.closed ? '已加入，队伍已满员' : '已加入，还差 ${next.remaining} 人');
    } on StateError catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _sendComment() async {
    final post = _post;
    if (post == null || _sending) return;
    final text = _comment.text.trim();
    if (text.isEmpty) return;

    setState(() => _sending = true);
    try {
      final next = await widget.repository.addComment(post.id, text);
      if (!mounted) return;
      _comment.clear();
      _apply(next);
      // 发完滚到最下面，能立刻看到自己那条
      await Future<void>.delayed(const Duration(milliseconds: 60));
      if (mounted && _scroll.hasClients) {
        await _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    } on ForumValidationException catch (e) {
      _toast(e.firstMessage);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _confirmDelete() async {
    final post = _post;
    if (post == null) return;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (_) => const AppAlertDialog<bool>(
        title: '删除这条内容？',
        message: '删除后无法恢复。',
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false),
          AppAlertAction<bool>(label: '删除', result: true, destructive: true),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.repository.remove(post.id);
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on StateError catch (e) {
      _toast(e.message);
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final post = _post;
    return PopScope(
      // 有互动就告诉列表页"要刷新"，避免返回后点赞数还是旧的
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop && _changed) {
          // 列表页靠返回值判断，见 forum_page 的 await push
        }
      },
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          title: Text(post == null ? '理评' : (post.isReview ? '课程评价' : '找搭子')),
          actions: <Widget>[
            if (post != null && post.mine)
              IconButton(
                tooltip: '删除',
                onPressed: _confirmDelete,
                icon: const Icon(Icons.delete_outline),
              ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: <Widget>[
              Expanded(child: _body(post)),
              if (post != null) _commentBar(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(ForumPost? post) {
    if (_loading) {
      return const AsyncStateView(loading: true);
    }
    if (_error != null) {
      return AsyncStateView(error: _error, onRetry: _load);
    }
    if (post == null) {
      return const AsyncStateView(emptyText: '这条内容已经不在了');
    }

    return ListView(
      controller: _scroll,
      padding: const EdgeInsets.all(AppSpace.lg),
      children: <Widget>[
        _mainCard(post),
        const SizedBox(height: AppSpace.xl),
        Row(
          children: <Widget>[
            const Text('评论', style: AppText.cardTitleStrong),
            const SizedBox(width: AppSpace.sm),
            Text(
              '${post.comments.length}',
              style: const TextStyle(
                fontSize: AppType.caption1,
                color: AppColors.textMuted,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        if (post.comments.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xl),
            child: Center(
              child: Text(
                post.isPartner ? '还没有人留言' : '还没有评论',
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          )
        else
          for (final c in post.comments) ...<Widget>[
            _commentTile(c),
            const SizedBox(height: AppSpace.sm),
          ],
        const SizedBox(height: AppSpace.xxl),
      ],
    );
  }

  Widget _mainCard(ForumPost post) {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  post.courseName,
                  style: AppText.navTitle,
                ),
              ),
              if (post.isReview) RatingBadge(rating: post.rating),
            ],
          ),
          if (post.teacher.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xs),
            Text(
              post.teacher,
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
          const SizedBox(height: AppSpace.md),
          Text(
            post.body,
            style: const TextStyle(
              fontSize: AppType.body,
              color: AppColors.textPrimary,
              height: AppType.lineLoose,
            ),
          ),
          if (post.isPartner) ...<Widget>[
            const SizedBox(height: AppSpace.lg),
            _partnerStatus(post),
          ],
          const SizedBox(height: AppSpace.lg),
          PostActionBar(
            post: post,
            onLike: _toggleLike,
            onComment: () => _commentFocus.requestFocus(),
            onFavorite: _toggleFavorite,
          ),
        ],
      ),
    );
  }

  Widget _partnerStatus(ForumPost post) {
    final full = !post.joinable;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '队伍 ${post.joined}/${post.slots} 人',
              style: const TextStyle(
                fontSize: AppType.caption1,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            Text(
              full ? '已满员' : '还差 ${post.remaining} 人',
              style: TextStyle(
                fontSize: AppType.caption1,
                fontWeight: FontWeight.w600,
                color: full ? AppColors.textMuted : AppColors.usstRed,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: post.mine || full ? null : _join,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.usstRed,
            ),
            child: Text(post.mine ? '这是你发布的' : (full ? '已满员' : '加入这队')),
          ),
        ),
      ],
    );
  }

  Widget _commentTile(ForumComment comment) {
    return Container(
      key: ValueKey<String>(comment.id),
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                comment.author,
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              Text(
                formatForumTime(comment.createdAt),
                style: const TextStyle(
                  fontSize: AppType.caption2,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          Text(
            comment.body,
            style: const TextStyle(
              fontSize: AppType.subhead,
              color: AppColors.textPrimary,
              height: AppType.lineNormal,
            ),
          ),
        ],
      ),
    );
  }

  Widget _commentBar() {
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return AnimatedPadding(
      duration: const Duration(milliseconds: 120),
      padding: EdgeInsets.only(bottom: insets),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.sm,
          AppSpace.lg,
          AppSpace.sm,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: AppColors.divider)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _comment,
                focusNode: _commentFocus,
                minLines: 1,
                maxLines: 3,
                maxLength: 200,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _sendComment(),
                style: const TextStyle(fontSize: AppType.body),
                decoration: InputDecoration(
                  isDense: true,
                  counterText: '',
                  hintText: '说点什么…',
                  hintStyle: const TextStyle(
                    fontSize: AppType.body,
                    color: AppColors.textMuted,
                  ),
                  filled: true,
                  fillColor: AppColors.surfaceSubtle,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.md,
                    vertical: AppSpace.sm,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            FilledButton(
              onPressed: _sending ? null : _sendComment,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.usstRed,
                minimumSize: const Size(0, 40),
                shape: const StadiumBorder(),
              ),
              child: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text('发送'),
            ),
          ],
        ),
      ),
    );
  }
}
