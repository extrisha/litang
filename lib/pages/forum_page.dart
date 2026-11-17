import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/app_choice_chip.dart';
import '../widgets/app_pressable.dart';
import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/forum/forum_models.dart';
import '../data/forum/forum_repository.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../widgets/async_state.dart';
import 'forum/forum_detail_page.dart';
import 'forum/widgets/compose_sheet.dart';
import 'forum/widgets/forum_cards.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_scroll_list.dart';

/// 理评：校园课程评价、避坑指南与搭子广场。
///
/// 目前没有接入内容源，数据来自 [ForumStore]（内存 + 种子）。页面的交互逻辑
/// 已经完整：刷新、分页、排序、筛选、点赞、收藏、发布、详情、评论、删除。
class ForumPage extends StatefulWidget {
  const ForumPage({super.key, this.repository});

  /// 测试注入用；不传就走默认单例。
  final ForumRepository? repository;

  @override
  State<ForumPage> createState() => _ForumPageState();
}

class _ForumPageState extends State<ForumPage> {
  late final ForumRepository _repo = widget.repository ?? ForumStore.instance;
  final ScrollController _scroll = ScrollController();

  ForumKind _kind = ForumKind.review;
  ForumSort _sort = ForumSort.latest;
  bool _highRatedOnly = false;
  bool _favoritesOnly = false;

  /// 已加载的条目 + 是否还有下一页。分页元数据（`_page`）留在页面：
  /// 它只和"下一次取第几页"有关，不是三态的一部分。
  final AsyncController<({List<ForumPost> items, bool hasMore})> _list =
      AsyncController<({List<ForumPost> items, bool hasMore})>(
        fallbackError: '理评数据读取失败，请稍后重试',
      );

  List<ForumPost> get _items => _list.data?.items ?? const <ForumPost>[];

  bool get _hasMore => _list.data?.hasMore ?? false;

  bool get _loading => _list.loading;

  String? get _error => _list.error;

  int _page = 0;
  bool _loadingMore = false;

  static const int _pageSize = 8;

  @override
  void initState() {
    super.initState();
    _repo.addListener(_onRepositoryChanged);
    _scroll.addListener(_onScroll);
    _refresh();
  }

  @override
  void dispose() {
    _repo.removeListener(_onRepositoryChanged);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 320) {
      _loadMore();
    }
  }

  /// 点赞、评论、收藏都会走到这里：只重取"已加载的那几页"，滚动位置不动。
  void _onRepositoryChanged() {
    if (!mounted) return;
    _reloadLoadedPages();
  }

  Future<void> _refresh() async {
    // 把当前筛选条件快照进闭包：请求途中用户又切了类型，旧结果不能写回
    final kind = _kind;
    final sort = _sort;
    final high = _highRatedOnly;
    final fav = _favoritesOnly;
    final ok = await _list.run(
      () async {
        try {
          final page = await _repo.load(
            kind: kind,
            sort: sort,
            page: 0,
            pageSize: _pageSize,
            highRatedOnly: high,
            favoritesOnly: fav,
          );
          return (items: page.items, hasMore: page.hasMore);
        } on ForumValidationException catch (e) {
          // 校验失败带的是给用户看的一句话
          throw AppException(AppFailure.unknown, e.firstMessage);
        }
      },
      // 切类型/排序/筛选都是"用户改了条件"：后来的必须顶掉在途的
      preempt: true,
    );
    if (!ok || !mounted) return;
    setState(() => _page = 0);
  }

  Future<void> _reloadLoadedPages() async {
    try {
      final page = await _repo.load(
        kind: _kind,
        sort: _sort,
        page: 0,
        pageSize: _pageSize * (_page + 1),
        highRatedOnly: _highRatedOnly,
        favoritesOnly: _favoritesOnly,
      );
      if (!mounted) return;
      _list.seed((items: page.items, hasMore: page.hasMore));
    } on Object {
      // 后台重取失败就保持现状，不打断用户
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _list.loading || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.load(
        kind: _kind,
        sort: _sort,
        page: _page + 1,
        pageSize: _pageSize,
        highRatedOnly: _highRatedOnly,
        favoritesOnly: _favoritesOnly,
      );
      if (!mounted) return;
      // 追加而不是覆盖：`update` 只在已有数据时生效，正好是分页的语义
      _list.update(
        (current) => (
          items: <ForumPost>[...current.items, ...page.items],
          hasMore: page.hasMore,
        ),
      );
      setState(() {
        _page += 1;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _toast('加载更多失败，请重试');
    }
  }

  void _switchKind(ForumKind kind) {
    if (_kind == kind) return;
    setState(() {
      _kind = kind;
      _page = 0;
    });
    // 先清空再取：不能把上一种类型的条目留在新类型的页面上
    _list.clear();
    _refresh();
  }

  void _switchSort(ForumSort sort) {
    if (_sort == sort) return;
    setState(() => _sort = sort);
    _refresh();
  }

  Future<void> _openFilter() async {
    final result = await showAppSheet<({bool high, bool fav})>(
      context: context,
      isScrollControlled: false,
      builder: (sheetContext) => _FilterSheet(
        highRated: _highRatedOnly,
        favoritesOnly: _favoritesOnly,
        showRating: _kind == ForumKind.review,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _highRatedOnly = result.high;
      _favoritesOnly = result.fav;
    });
    _refresh();
  }

  Future<void> _openDetail(ForumPost post) async {
    await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => ForumDetailPage(repository: _repo, postId: post.id),
      ),
    );
    if (!mounted) return;
    _reloadLoadedPages();
  }

  Future<void> _compose() async {
    final created = await showAppSheet<ForumPost>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ComposeSheet(repository: _repo, kind: _kind),
    );
    if (created == null || !mounted) return;
    if (created.kind != _kind) {
      setState(() => _kind = created.kind);
    }
    // 发布后回到"最新"排序，否则新帖可能被挤在列表深处看不见
    setState(() => _sort = ForumSort.latest);
    await _refresh();
    if (!mounted) return;
    _toast(created.isReview ? '点评已发布，感谢分享' : '已发布，等待同学加入');
  }

  Future<void> _toggleLike(ForumPost post) async {
    HapticFeedback.selectionClick();
    try {
      await _repo.toggleLike(post.id);
    } on Object {
      _toast('操作失败，请重试');
    }
  }

  Future<void> _toggleFavorite(ForumPost post) async {
    HapticFeedback.selectionClick();
    try {
      final next = await _repo.toggleFavorite(post.id);
      _toast(next.favorited ? '已收藏' : '已取消收藏');
    } on Object {
      _toast('操作失败，请重试');
    }
  }

  Future<void> _confirmDelete(ForumPost post) async {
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
      await _repo.remove(post.id);
      if (!mounted) return;
      _toast('已删除');
    } on StateError catch (e) {
      _toast(e.message);
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final filtering = _highRatedOnly || _favoritesOnly;
    return Scaffold(
      backgroundColor: p.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _compose,
        backgroundColor: p.usstRed,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.rate_review_outlined, size: 19),
        label: Text(_kind == ForumKind.review ? '写课程点评' : '发布找搭子'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _header(),
            _toolbar(filtering: filtering),
            Expanded(
              // 列表/分页/错误都在 controller 里，这一层只负责跟着重建
              child: ListenableBuilder(
                listenable: _list,
                builder: (context, _) => _content(),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.sm,
      ),
      child: Row(
        children: <Widget>[
          Text(
            '理评',
            style: TextStyle(
              fontSize: AppType.title2,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
              height: AppType.lineSnug,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              '选课避坑 · 校园参考',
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
    );
  }

  Widget _toolbar({required bool filtering}) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        0,
        AppSpace.sm,
        AppSpace.sm,
      ),
      child: Row(
        children: <Widget>[
          _tabSwitcher(),
          const Spacer(),
          _sortPill(),
          IconButton(
            tooltip: '筛选',
            onPressed: _openFilter,
            visualDensity: VisualDensity.compact,
            icon: Icon(
              filtering ? Icons.filter_alt : Icons.filter_alt_outlined,
              size: 18,
              color: filtering ? p.usstRedText : p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// 课程点评 / 找搭子 分段
  Widget _tabSwitcher() {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.all(AppSpace.xxs),
      decoration: BoxDecoration(
        color: p.fill.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _tabChip('课程点评', ForumKind.review),
          _tabChip('找搭子', ForumKind.partner),
        ],
      ),
    );
  }

  Widget _tabChip(String title, ForumKind kind) {
    // 分段控件：选中 = 白色滑块 + 投影（`segmentSelected` 深色下也能和轨道分开）
    return AppChoiceChip(
      label: title,
      selected: _kind == kind,
      tone: AppChoiceTone.segment,
      dense: true,
      radius: AppRadius.sm,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.xs,
      ),
      onTap: () => _switchKind(kind),
    );
  }

  Widget _sortPill() {
    final p = context.palette;
    return AppPressable(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: () => _switchSort(
        _sort == ForumSort.latest ? ForumSort.hottest : ForumSort.latest,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              _sort == ForumSort.latest
                  ? Icons.schedule
                  : Icons.local_fire_department_outlined,
              size: 15,
              color: p.textSecondary,
            ),
            const SizedBox(width: AppSpace.tight),
            Text(
              _sort == ForumSort.latest ? '最新' : '最热',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content() {
    if (_loading) {
      return const AsyncStateView(loading: true);
    }
    if (_error != null) {
      return AsyncStateView(error: _error, onRetry: _refresh);
    }
    if (_items.isEmpty) {
      return AppRefreshView(
        onRefresh: _refresh,
        child: AppScrollList.children(
          physics: kAppListPhysics,
          // 空态原来是一整页 ListView（没有内边距），这里保持原样：
          // 套上滚动壳是为了滑条，不该顺手给空态加 16 的内缩
          padding: EdgeInsets.zero,
          children: <Widget>[
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
            AsyncStateView(
              emptyText: _kind == ForumKind.review ? '还没有人写评价' : '还没有人找搭子',
            ),
          ],
        ),
      );
    }

    return AppRefreshView(
      onRefresh: _refresh,
      child: AppScrollList(
        controller: _scroll,
        physics: kAppListPhysics,
        padding: const EdgeInsets.fromLTRB(
          AppSpace.pageH,
          AppSpace.sm,
          AppSpace.pageH,
          96,
        ),
        itemCount: _items.length + 1,
        separator: const SizedBox(height: AppSpace.md),
        itemBuilder: (context, index) {
          if (index == _items.length) {
            return _footer();
          }
          final post = _items[index];
          void onLongPress() {
            if (post.mine) _confirmDelete(post);
          }

          void onLike() => _toggleLike(post);
          void onFavorite() => _toggleFavorite(post);
          void onTap() => _openDetail(post);
          return post.isReview
              ? ReviewCard(
                  post: post,
                  onTap: onTap,
                  onLike: onLike,
                  onComment: onTap,
                  onFavorite: onFavorite,
                  onLongPress: post.mine ? onLongPress : null,
                )
              : PartnerCard(
                  post: post,
                  onTap: onTap,
                  onLike: onLike,
                  onComment: onTap,
                  onFavorite: onFavorite,
                  onLongPress: post.mine ? onLongPress : null,
                );
        },
      ),
    );
  }

  Widget _footer() {
    final p = context.palette;
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
        child: Center(child: AppSpinner()),
      );
    }
    if (_hasMore) {
      return const SizedBox(height: AppSpace.lg);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
      child: Center(
        child: Text(
          '没有更多了',
          style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
        ),
      ),
    );
  }
}

/// 筛选面板：只看高分 / 只看收藏。
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.highRated,
    required this.favoritesOnly,
    required this.showRating,
  });

  final bool highRated;
  final bool favoritesOnly;
  final bool showRating;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late bool _high = widget.highRated;
  late bool _fav = widget.favoritesOnly;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xl,
        AppSpace.md,
        AppSpace.xl,
        AppSpace.xl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '筛选',
            style: TextStyle(
              fontSize: AppType.title2,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
              height: AppType.lineSnug,
            ),
          ),
          const SizedBox(height: AppSpace.md),
          if (widget.showRating)
            SwitchListTile(
              value: _high,
              onChanged: (v) => setState(() => _high = v),
              contentPadding: EdgeInsets.zero,
              title: Text(
                '只看 4 分以上',
                style: TextStyle(
                  fontSize: AppType.body,
                  color: p.textPrimary,
                  height: AppType.lineNormal,
                ),
              ),
            ),
          SwitchListTile(
            value: _fav,
            onChanged: (v) => setState(() => _fav = v),
            contentPadding: EdgeInsets.zero,
            title: Text(
              '只看我的收藏',
              style: TextStyle(
                fontSize: AppType.body,
                color: p.textPrimary,
                height: AppType.lineNormal,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.of(context).pop((high: false, fav: false)),
                  child: const Text('重置'),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () =>
                      Navigator.of(context).pop((high: _high, fav: _fav)),
                  style: FilledButton.styleFrom(backgroundColor: p.usstRed),
                  child: const Text('应用'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
