import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/async_controller.dart';
import '../data/forum/forum_form_helper.dart';
import '../data/forum/forum_models.dart';
import '../data/forum/forum_repository.dart';
import '../data/jwc/classroom_api.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/grade_api.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_toast.dart';
import '../widgets/async_state.dart';
import '../widgets/filter_panel.dart';
import 'forum/forum_detail_page.dart';
import 'forum/widgets/compose_sheet.dart';
import 'forum/widgets/forum_cards.dart';
import 'forum/widgets/forum_filter_bar.dart';

/// 理评：校园静态聚合评价库（课程点评库 · 食堂窗口指南）。
class ForumPage extends StatefulWidget {
  const ForumPage({
    super.key,
    this.repository,
    this.formConfig = ForumFormConfig.defaults,
    this.submitHistory,
    this.schoolCoursesOverride,
    this.enrolledCoursesOverride,
    this.gradesOverride,
    this.studentIdOverride,
    this.onOpenForm,
  });

  /// 测试注入用；不传就走默认单例。
  final ForumRepository? repository;
  final ForumFormConfig formConfig;
  final ForumSubmitHistory? submitHistory;
  final List<SchoolCourse>? schoolCoursesOverride;
  final CourseSnapshot? enrolledCoursesOverride;
  final GradeSnapshot? gradesOverride;
  final String? studentIdOverride;
  final ForumFormOpener? onOpenForm;

  @override
  State<ForumPage> createState() => _ForumPageState();
}

class _ForumPageState extends State<ForumPage> {
  late final ForumRepository _repo = widget.repository ?? ForumStore.instance;
  final TextEditingController _search = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _keyHandlerAttached = false;
  final GlobalKey _sortPillKey = GlobalKey();
  final GlobalKey _canteenPillKey = GlobalKey();

  ForumCategory _category = ForumCategory.course;
  ForumSort _sort = ForumSort.rating;
  String _query = '';
  String _canteenFilter = '';
  bool _highRatedOnly = false;
  bool _favoritesOnly = false;
  String? _openMenu;

  final AsyncController<({List<ForumSubject> items, bool hasMore})> _list =
      AsyncController<({List<ForumSubject> items, bool hasMore})>(
        fallbackError: '理评数据读取失败，请稍后重试',
      );

  List<ForumSubject> get _items => _list.data?.items ?? const <ForumSubject>[];

  bool get _hasMore => _list.data?.hasMore ?? false;

  bool get _loading => _list.loading;

  String? get _error => _list.error;

  bool get _hasActiveFilters =>
      _highRatedOnly ||
      _favoritesOnly ||
      _canteenFilter.isNotEmpty ||
      _sort != ForumSort.rating;

  int _page = 0;
  int _queryEpoch = 0;
  bool _loadingMore = false;

  static const int _pageSize = 8;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
    _repo.addListener(_onRepositoryChanged);
    _refresh();
  }

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    _repo.removeListener(_onRepositoryChanged);
    _search.dispose();
    _searchFocus.dispose();
    _list.dispose();
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    final hw = HardwareKeyboard.instance;
    final isCtrlF =
        event.logicalKey == LogicalKeyboardKey.keyF &&
        hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed;
    if (!isCtrlF) return false;
    if (!isPageRouteTopmost(context) || !TickerMode.valuesOf(context).enabled) {
      return false;
    }
    _searchFocus.requestFocus();
    return true;
  }

  void _onRepositoryChanged() {
    if (!mounted) return;
    _reloadLoadedPages();
  }

  Future<void> _refresh({bool forceRemote = false}) async {
    final epoch = ++_queryEpoch;
    final hadItems = _items.isNotEmpty;
    if (_loadingMore) {
      setState(() => _loadingMore = false);
    }
    final category = _category;
    final sort = _sort;
    final query = _query;
    final canteen = _canteenFilter;
    final high = _highRatedOnly;
    final fav = _favoritesOnly;

    final ok = await _list.run(
      () async {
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
      },
      onFailure: hadItems ? _toast : null,
      stillValid: () => mounted && epoch == _queryEpoch,
      preempt: true,
    );

    if (!ok || !mounted || epoch != _queryEpoch) return;
    setState(() => _page = 0);
  }

  Future<void> _reloadLoadedPages() async {
    if (_list.loading) return;
    final epoch = _queryEpoch;
    final category = _category;
    final sort = _sort;
    final query = _query;
    final canteen = _canteenFilter;
    final high = _highRatedOnly;
    final fav = _favoritesOnly;
    final currentPage = _page;
    try {
      final page = await _repo.load(
        category: category,
        sort: sort,
        query: query,
        canteenFilter: canteen,
        page: 0,
        pageSize: _pageSize * (currentPage + 1),
        highRatedOnly: high,
        favoritesOnly: fav,
      );
      if (!mounted || epoch != _queryEpoch || _list.loading) return;
      _list.seed((items: page.items, hasMore: page.hasMore));
    } on Object {
      // 后台重取失败保持现状
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || _list.loading || !_hasMore) return;
    final epoch = _queryEpoch;
    final nextPage = _page + 1;
    final category = _category;
    final sort = _sort;
    final query = _query;
    final canteen = _canteenFilter;
    final high = _highRatedOnly;
    final fav = _favoritesOnly;
    setState(() => _loadingMore = true);
    try {
      final page = await _repo.load(
        category: category,
        sort: sort,
        query: query,
        canteenFilter: canteen,
        page: nextPage,
        pageSize: _pageSize,
        highRatedOnly: high,
        favoritesOnly: fav,
      );
      if (!mounted || epoch != _queryEpoch) return;
      _list.update(
        (current) => (
          items: <ForumSubject>[...current.items, ...page.items],
          hasMore: page.hasMore,
        ),
      );
      setState(() {
        _page = nextPage;
        _loadingMore = false;
      });
    } on Object {
      if (!mounted || epoch != _queryEpoch) return;
      setState(() => _loadingMore = false);
      _toast('加载更多失败，请重试');
    }
  }

  void _switchCategory(ForumCategory category) {
    if (_category == category) return;
    setState(() {
      _category = category;
      _canteenFilter = '';
      _openMenu = null;
      _page = 0;
      _loadingMore = false;
    });
    _list.clear();
    _refresh();
  }

  void _toggleHighRated() {
    HapticFeedback.selectionClick();
    setState(() => _highRatedOnly = !_highRatedOnly);
    _refresh();
  }

  void _toggleFavorites() {
    HapticFeedback.selectionClick();
    setState(() => _favoritesOnly = !_favoritesOnly);
    _refresh();
  }

  void _resetFilters({bool clearSearch = false}) {
    HapticFeedback.selectionClick();
    setState(() {
      _highRatedOnly = false;
      _favoritesOnly = false;
      _canteenFilter = '';
      _sort = ForumSort.rating;
      if (clearSearch) {
        _search.clear();
        _query = '';
      }
    });
    _refresh();
  }

  Future<void> _openSortMenu() async {
    if (_openMenu != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'sort');
    final String? picked;
    try {
      picked = await showFilterPanel(
        context: context,
        anchorKey: _sortPillKey,
        minWidth: 180,
        dense: true,
        items: <FilterOption>[
          FilterOption(
            value: 'rating',
            label: '按评分',
            secondary: '综合评分从高到低',
            selected: _sort == ForumSort.rating,
          ),
          FilterOption(
            value: 'count',
            label: '按评价数',
            secondary: '已收录评价数最多',
            selected: _sort == ForumSort.count,
          ),
          FilterOption(
            value: 'latest',
            label: '最近更新',
            secondary: '最新收录优先',
            selected: _sort == ForumSort.latest,
          ),
        ],
      );
    } finally {
      if (mounted) setState(() => _openMenu = null);
    }
    if (!mounted || picked == null) return;
    final nextSort = switch (picked) {
      'count' => ForumSort.count,
      'latest' => ForumSort.latest,
      _ => ForumSort.rating,
    };
    if (nextSort == _sort) return;
    setState(() => _sort = nextSort);
    _refresh();
  }

  Future<void> _openCanteenMenu() async {
    if (_openMenu != null) return;
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'canteen');
    final String? picked;
    try {
      final canteens = <String>{
        ...ForumCanteenOptions.allCanteens,
        ...await _repo.listCanteens(),
      }.toList();
      if (!mounted) return;
      final campusByCanteen = <String, String>{};
      for (final entry in ForumCanteenOptions.canteensByCampus.entries) {
        for (final canteen in entry.value) {
          campusByCanteen[canteen] = entry.key;
        }
      }
      picked = await showFilterPanel(
        context: context,
        anchorKey: _canteenPillKey,
        minWidth: 220,
        dense: true,
        items: <FilterOption>[
          FilterOption(
            value: '',
            label: '全部食堂',
            selected: _canteenFilter.isEmpty,
          ),
          for (final c in canteens)
            FilterOption(
              value: c,
              label: c,
              secondary: campusByCanteen[c],
              selected: _canteenFilter == c,
            ),
        ],
      );
    } finally {
      if (mounted) setState(() => _openMenu = null);
    }
    if (!mounted) return;
    final canteen = picked;
    if (canteen == null || canteen == _canteenFilter) return;
    setState(() => _canteenFilter = canteen);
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
        enrolledCoursesOverride: widget.enrolledCoursesOverride,
        gradesOverride: widget.gradesOverride,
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

  void _toast(String message) {
    if (mounted) AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;

    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = desktopHorizontalInset(
              constraints.maxWidth,
              maxContentWidth: 880,
              minHorizontal: AppSpace.pageH,
            );
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _header(hPad: hPad),
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: (hPad - AppSpace.pageH).clamp(
                      0.0,
                      double.infinity,
                    ),
                  ),
                  child: ForumFilterBar(
                    category: _category,
                    sort: _sort,
                    highRatedOnly: _highRatedOnly,
                    favoritesOnly: _favoritesOnly,
                    canteenFilter: _canteenFilter,
                    hasActiveFilters: _hasActiveFilters,
                    openMenu: _openMenu,
                    sortAnchorKey: _sortPillKey,
                    canteenAnchorKey: _canteenPillKey,
                    searchController: _search,
                    searchFocusNode: _searchFocus,
                    onCategoryChanged: _switchCategory,
                    onQueryChanged: (value) {
                      setState(() => _query = value);
                      _refresh();
                    },
                    onOpenSortMenu: _openSortMenu,
                    onToggleHighRated: _toggleHighRated,
                    onToggleFavorites: _toggleFavorites,
                    onOpenCanteenMenu: _openCanteenMenu,
                    onResetFilters: _resetFilters,
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _list,
                    builder: (context, _) => _content(hPad: hPad),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header({required double hPad}) {
    final p = context.palette;
    return Padding(
      padding: EdgeInsets.only(
        left: hPad,
        top: AppSpace.lg,
        right: hPad,
        bottom: AppSpace.sm,
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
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
          const SizedBox(width: AppSpace.md),
          Flexible(child: _composeButton()),
        ],
      ),
    );
  }

  Widget _composeButton() {
    final p = context.palette;
    const fg = Colors.white;
    final label = _category == ForumCategory.course ? '写课程点评' : '评价食堂窗口';
    return AppPressable(
      borderRadius: BorderRadius.circular(AppRadius.pill),
      onTap: _openCompose,
      builder: (context, pressed) => Container(
        constraints: const BoxConstraints(minHeight: 34),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.xs,
        ),
        decoration: BoxDecoration(
          color: p.usstRed,
          borderRadius: BorderRadius.circular(AppRadius.pill),
        ),
        child: PressScaleContent(
          pressed: pressed,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.rate_review_outlined, size: 15, color: fg),
              const SizedBox(width: AppSpace.xs),
              Flexible(
                child: AnimatedSwitcher(
                  duration: AppMotion.of(context, AppMotion.quick),
                  switchInCurve: AppMotion.standard,
                  switchOutCurve: AppMotion.exit,
                  child: Text(
                    label,
                    key: ValueKey<ForumCategory>(_category),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.footnote,
                      fontWeight: FontWeight.w600,
                      color: fg,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _content({required double hPad}) {
    if (_loading && _items.isEmpty) {
      return const MotionSwitcher(
        child: AsyncStateView(key: ValueKey<String>('loading'), loading: true),
      );
    }
    if (_error != null && _items.isEmpty) {
      return MotionSwitcher(
        child: AsyncStateView(
          key: ValueKey<String>('error:$_error'),
          error: _error,
          onRetry: () => _refresh(forceRemote: true),
        ),
      );
    }
    if (_items.isEmpty) {
      final filtering =
          _highRatedOnly || _favoritesOnly || _canteenFilter.isNotEmpty;
      final hasQuery = _query.trim().isNotEmpty;
      final emptyText = hasQuery
          ? '没有找到匹配的评价对象'
          : (filtering
                ? '没有符合筛选条件的评价对象'
                : (_category == ForumCategory.course
                      ? '还没有收录课程评价'
                      : '还没有收录食堂窗口'));
      final canReset = hasQuery || filtering;
      return MotionSwitcher(
        child: AppRefreshView(
          key: ValueKey<String>('empty:${_category.name}:$canReset'),
          onRefresh: () => _refresh(forceRemote: true),
          child: AppScrollView(
            physics: kAppListPhysics,
            slivers: <Widget>[
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: AsyncStateView(
                    emptyText: emptyText,
                    secondaryLabel: canReset ? '重置筛选' : null,
                    onSecondary: canReset
                        ? () => _resetFilters(clearSearch: true)
                        : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return MotionSwitcher(
      child: AppRefreshView(
        key: ValueKey<String>('list:${_category.name}'),
        onRefresh: () => _refresh(forceRemote: true),
        child: NotificationListener<ScrollUpdateNotification>(
          onNotification: (notification) {
            if (notification.depth == 0 &&
                notification.metrics.axis == Axis.vertical &&
                notification.metrics.extentAfter < 320) {
              _loadMore();
            }
            return false;
          },
          child: AppScrollList(
            scrollToTop: true,
            physics: kAppListPhysics,
            padding: EdgeInsets.fromLTRB(hPad, AppSpace.sm, hPad, AppSpace.xxl),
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
        ),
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
