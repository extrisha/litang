import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/forum/forum_form_helper.dart';
import '../data/forum/forum_models.dart';
import '../data/forum/forum_repository.dart';
import '../data/jwc/classroom_api.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_search_field.dart';
import '../widgets/app_segmented_control.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_toast.dart';
import '../widgets/async_state.dart';
import 'forum/forum_detail_page.dart';
import 'forum/widgets/compose_sheet.dart';
import 'forum/widgets/forum_cards.dart';

/// 理评：校园静态聚合评价库（课程点评库 · 食堂窗口指南）。
class ForumPage extends StatefulWidget {
  const ForumPage({
    super.key,
    this.repository,
    this.formConfig = ForumFormConfig.defaults,
    this.submitHistory,
    this.schoolCoursesOverride,
    this.studentIdOverride,
    this.onOpenForm,
  });

  /// 测试注入用；不传就走默认单例。
  final ForumRepository? repository;
  final ForumFormConfig formConfig;
  final ForumSubmitHistory? submitHistory;
  final List<SchoolCourse>? schoolCoursesOverride;
  final String? studentIdOverride;
  final ForumFormOpener? onOpenForm;

  @override
  State<ForumPage> createState() => _ForumPageState();
}

class _ForumPageState extends State<ForumPage> {
  late final ForumRepository _repo = widget.repository ?? ForumStore.instance;
  final ScrollController _scroll = ScrollController();
  final TextEditingController _search = TextEditingController();

  ForumCategory _category = ForumCategory.course;
  ForumSort _sort = ForumSort.rating;
  String _query = '';
  String _canteenFilter = '';
  bool _highRatedOnly = false;
  bool _favoritesOnly = false;

  final AsyncController<({List<ForumSubject> items, bool hasMore})> _list =
      AsyncController<({List<ForumSubject> items, bool hasMore})>(
        fallbackError: '理评数据读取失败，请稍后重试',
      );

  List<ForumSubject> get _items => _list.data?.items ?? const <ForumSubject>[];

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
    _search.dispose();
    _list.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.extentAfter < 320) {
      _loadMore();
    }
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    _reloadLoadedPages();
  }

  Future<void> _refresh({bool forceRemote = false}) async {
    final category = _category;
    final sort = _sort;
    final query = _query;
    final canteen = _canteenFilter;
    final high = _highRatedOnly;
    final fav = _favoritesOnly;

    final ok = await _list.run(() async {
      try {
        if (forceRemote) {
          await _repo.refresh(forceRemote: true);
        }
        final page = await _repo.load(
          category: category,
          sort: sort,
          query: query,
          canteenFilter: canteen,
          page: 0,
          pageSize: _pageSize,
          highRatedOnly: high,
          favoritesOnly: fav,
        );
        return (items: page.items, hasMore: page.hasMore);
      } on ForumLoadException catch (e) {
        throw AppException(AppFailure.unknown, e.message);
      }
    }, preempt: true);

    if (!ok || !mounted) return;
    setState(() => _page = 0);
  }

  Future<void> _reloadLoadedPages() async {
    try {
      final page = await _repo.load(
        category: _category,
        sort: _sort,
        query: _query,
        canteenFilter: _canteenFilter,
        page: 0,
        pageSize: _pageSize * (_page + 1),
        highRatedOnly: _highRatedOnly,
        favoritesOnly: _favoritesOnly,
      );
      if (!mounted) return;
      _list.seed((items: page.items, hasMore: page.hasMore));
    } on Object {
      // 后台重取失败保持现状
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _list.loading || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.load(
        category: _category,
        sort: _sort,
        query: _query,
        canteenFilter: _canteenFilter,
        page: _page + 1,
        pageSize: _pageSize,
        highRatedOnly: _highRatedOnly,
        favoritesOnly: _favoritesOnly,
      );
      if (!mounted) return;
      _list.update(
        (current) => (
          items: <ForumSubject>[...current.items, ...page.items],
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

  void _switchCategory(ForumCategory category) {
    if (_category == category) return;
    setState(() {
      _category = category;
      _canteenFilter = '';
      _page = 0;
    });
    _list.clear();
    _refresh();
  }

  void _cycleSort() {
    final next = switch (_sort) {
      ForumSort.rating => ForumSort.count,
      ForumSort.count => ForumSort.latest,
      ForumSort.latest => ForumSort.rating,
    };
    setState(() => _sort = next);
    _refresh();
  }

  Future<void> _openFilter() async {
    final canteens = _category == ForumCategory.canteen
        ? await _repo.listCanteens()
        : const <String>[];
    if (!mounted) return;
    final result =
        await showAppSheet<({bool high, bool fav, String canteen})>(
          context: context,
          isScrollControlled: false,
          builder: (_) => _FilterSheet(
            highRated: _highRatedOnly,
            favoritesOnly: _favoritesOnly,
            canteenFilter: _canteenFilter,
            canteens: canteens,
          ),
        );
    if (result == null || !mounted) return;
    setState(() {
      _highRatedOnly = result.high;
      _favoritesOnly = result.fav;
      _canteenFilter = result.canteen;
    });
    _refresh();
  }

  Future<void> _openDetail(ForumSubject subject) async {
    await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => ForumDetailPage(
          repository: _repo,
          subjectId: subject.id,
          formConfig: widget.formConfig,
          submitHistory: widget.submitHistory,
          studentIdOverride: widget.studentIdOverride,
          onOpenForm: widget.onOpenForm,
        ),
      ),
    );
    if (!mounted) return;
    _reloadLoadedPages();
  }

  Future<void> _openCompose() async {
    final res = await showAppSheet<ForumFormResult>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ComposeSheet(
        repository: _repo,
        category: _category,
        formConfig: widget.formConfig,
        submitHistory: widget.submitHistory,
        schoolCoursesOverride: widget.schoolCoursesOverride,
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

  Future<void> _toggleFavorite(ForumSubject subject) async {
    HapticFeedback.selectionClick();
    try {
      final next = await _repo.toggleFavorite(subject.id);
      _toast(next.favorited ? '已收藏' : '已取消收藏');
    } on Object {
      _toast('操作失败，请重试');
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final filtering =
        _highRatedOnly || _favoritesOnly || _canteenFilter.isNotEmpty;

    return Scaffold(
      backgroundColor: p.bg,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openCompose,
        backgroundColor: p.usstRed,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.rate_review_outlined, size: 19),
        label: Text(_category == ForumCategory.course ? '写课程点评' : '评价食堂窗口'),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _header(),
            _toolbar(filtering: filtering),
            _searchBar(),
            Expanded(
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
              '课程评价库 · 食堂窗口指南',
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
          AppSegmentedControl<ForumCategory>(
            segments: const <({ForumCategory value, String label})>[
              (value: ForumCategory.course, label: '课程点评'),
              (value: ForumCategory.canteen, label: '食堂窗口'),
            ],
            selected: _category,
            onChanged: _switchCategory,
          ),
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

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        0,
        AppSpace.pageH,
        AppSpace.sm,
      ),
      child: AppSearchField(
        controller: _search,
        hintText: _category == ForumCategory.course
            ? '搜索课程名、教师或标签…'
            : '搜索食堂、窗口名或菜品标签…',
        onChanged: (value) {
          setState(() => _query = value);
          _refresh();
        },
      ),
    );
  }

  Widget _sortPill() {
    final p = context.palette;
    final (icon, label) = switch (_sort) {
      ForumSort.rating => (Icons.star_outline_rounded, '评分'),
      ForumSort.count => (Icons.forum_outlined, '评价数'),
      ForumSort.latest => (Icons.schedule, '更新'),
    };
    return AppPressable(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: _cycleSort,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm,
          vertical: AppSpace.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 15, color: p.textSecondary),
            const SizedBox(width: AppSpace.tight),
            Text(
              label,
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
      return AsyncStateView(
        error: _error,
        onRetry: () => _refresh(forceRemote: true),
      );
    }
    if (_items.isEmpty) {
      return AppRefreshView(
        onRefresh: () => _refresh(forceRemote: true),
        child: AppScrollList.children(
          physics: kAppListPhysics,
          padding: EdgeInsets.zero,
          children: <Widget>[
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.12),
            AsyncStateView(
              emptyText: _query.trim().isNotEmpty
                  ? '没有找到匹配的评价对象'
                  : (_category == ForumCategory.course
                        ? '还没有收录课程评价'
                        : '还没有收录食堂窗口'),
            ),
          ],
        ),
      );
    }

    return AppRefreshView(
      onRefresh: () => _refresh(forceRemote: true),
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
          final subject = _items[index];
          return SubjectCard(
            subject: subject,
            onTap: () => _openDetail(subject),
            onFavorite: () => _toggleFavorite(subject),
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

/// 筛选面板：高分、收藏、食堂筛选。
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.highRated,
    required this.favoritesOnly,
    required this.canteenFilter,
    required this.canteens,
  });

  final bool highRated;
  final bool favoritesOnly;
  final String canteenFilter;
  final List<String> canteens;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late bool _high = widget.highRated;
  late bool _fav = widget.favoritesOnly;
  late String _canteen = widget.canteenFilter;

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
          if (widget.canteens.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Text(
              '按食堂筛选',
              style: TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: AppSpace.xs,
              runSpacing: AppSpace.xs,
              children: <Widget>[
                AppChoiceChip(
                  label: '全部食堂',
                  selected: _canteen.isEmpty,
                  dense: true,
                  pill: true,
                  onTap: () => setState(() => _canteen = ''),
                ),
                for (final c in widget.canteens)
                  AppChoiceChip(
                    label: c,
                    selected: _canteen == c,
                    dense: true,
                    pill: true,
                    onTap: () => setState(() => _canteen = c),
                  ),
              ],
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).pop((high: false, fav: false, canteen: '')),
                  child: const Text('重置'),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: () => Navigator.of(
                    context,
                  ).pop((high: _high, fav: _fav, canteen: _canteen)),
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
