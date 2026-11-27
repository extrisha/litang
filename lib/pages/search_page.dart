import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../widgets/app_choice_chip.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_search_field.dart';
import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/date_format.dart';
import '../data/models.dart';
import '../data/notice_search.dart';
import '../data/notice_source.dart';
import 'simple_web.dart';
import '../widgets/app_spinner.dart';
import '../widgets/async_state.dart';
import '../data/app_exception.dart';
import '../data/request_guard.dart';
import '../widgets/app_scroll_list.dart';

/// 通知搜索页。
///
/// 只搜“已经抓下来的通知”，不做功能页跳转：
/// 用户输入关键词，下面直接给匹配的通知列表。
class SearchPage extends StatefulWidget {
  const SearchPage({
    super.key,
    required this.source,
    this.initialNotices,
    this.initialFetchedAt,
    this.detectedCollege,
  });

  /// 首页已经拉过数据时直接传进来，没传就自己拉一次（会命中缓存）。
  final NoticeSource source;
  final List<Notice>? initialNotices;

  /// 这份数据是什么时候生成的（来自 notices.json 的 updatedAt）。
  final DateTime? initialFetchedAt;
  final String? detectedCollege;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const List<String> _hotSearches = <String>[
    '寒假',
    '选课',
    '四六级',
    '奖学金',
    '补考',
    '校历',
    '转专业',
    '推免',
    '期末考试',
    '讲座',
  ];

  static final List<String> _recentSearches = <String>[];

  static const List<String> _kindOrder = <String>[
    '竞赛',
    '教学',
    '通知',
    '讲座',
    '学工',
    '就业',
    '科研',
    '招生',
    '新闻',
  ];

  /// 通知类型标签色表已上收到 [AppColors.noticeKind]（和首页共用一份）

  final TextEditingController _controller = TextEditingController();
  final RequestGuard _guard = RequestGuard();
  StreamSubscription<NoticeFeed>? _sub;
  Timer? _debounce;

  NoticeSearchIndex? _index;
  List<Notice> _notices = const <Notice>[];
  List<String> _availableKinds = const <String>[];
  List<SearchHit> _hits = const <SearchHit>[];
  String _query = '';
  String _kind = '全部';
  bool _loading = true;
  String? _error;
  DateTime? _fetchedAt;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _guard.invalidate();
    unawaited(_sub?.cancel());
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final initial = widget.initialNotices;
    if (initial != null && initial.isNotEmpty) {
      // 先让搜索页把骨架画出来，再建索引，避免首帧卡一下。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _buildIndex(initial, widget.initialFetchedAt);
        }
      });
      return;
    }
    unawaited(_sub?.cancel());
    final token = _guard.begin();
    try {
      final source = widget.source;
      final updates = source is NoticeUpdates
          ? (source as NoticeUpdates).fetchUpdates()
          : Stream.fromFuture(source.fetch());
      _sub = updates.listen(
        (feed) {
          if (!mounted || !_guard.isCurrent(token)) return;
          _buildIndex(feed.notices, feed.fetchedAt);
        },
        onError: (Object e) {
          if (!mounted || !_guard.isCurrent(token)) return;
          final msg = e is AppException ? e.message : '通知加载失败，请检查网络后重试';
          if (_notices.isNotEmpty) {
            setState(() => _loading = false);
            AppToast.show(context, msg);
          } else {
            setState(() {
              _loading = false;
              _error = msg;
            });
          }
        },
        onDone: () {
          if (!mounted || !_guard.isCurrent(token)) return;
          if (_loading) {
            setState(() => _loading = false);
          }
        },
        cancelOnError: true,
      );
    } catch (e) {
      if (!mounted || !_guard.isCurrent(token)) return;
      final msg = e is AppException ? e.message : '通知加载失败，请检查网络后重试';
      if (_notices.isNotEmpty) {
        setState(() => _loading = false);
        AppToast.show(context, msg);
      } else {
        setState(() {
          _loading = false;
          _error = msg;
        });
      }
    }
  }

  static List<String> _computeKinds(List<Notice> notices) {
    final present = <String>{for (final notice in notices) notice.kind};
    return <String>[
      for (final kind in _kindOrder)
        if (present.contains(kind)) kind,
      for (final kind in present)
        if (!_kindOrder.contains(kind)) kind,
    ];
  }

  void _buildIndex(List<Notice> notices, DateTime? fetchedAt) {
    // forNotices 会复用上一次的索引：同一份通知列表重复打开搜索页不再重建
    final index = NoticeSearchIndex.forNotices(notices);
    final kinds = _computeKinds(notices);
    if (!mounted) {
      return;
    }
    setState(() {
      _notices = notices;
      _availableKinds = kinds;
      _index = index;
      _fetchedAt = fetchedAt;
      _loading = false;
      _error = null;
    });
    if (_query.trim().isNotEmpty) {
      _runSearch(_query);
    }
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      if (_query.isNotEmpty || _hits.isNotEmpty) {
        setState(() {
          _query = '';
          _hits = const <SearchHit>[];
        });
      }
      return;
    }
    _query = value;
    _debounce = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) {
        return;
      }
      _runSearch(value);
    });
  }

  void _submit(String value) {
    _debounce?.cancel();
    _runSearch(value, remember: true);
  }

  void _runSearch(String value, {bool remember = false}) {
    final index = _index;
    final query = value.trim();
    if (index == null) {
      return;
    }
    if (query.isEmpty) {
      setState(() {
        _hits = const <SearchHit>[];
      });
      return;
    }
    final hits = index.search(
      query,
      filter: SearchFilter(kind: _kind == '全部' ? null : _kind),
      college: widget.detectedCollege,
      limit: 60,
    );
    if (remember) {
      _remember(query);
    }
    setState(() {
      _hits = hits;
      _query = value;
    });
  }

  void _searchFor(String query) {
    _controller.text = query;
    _controller.selection = TextSelection.collapsed(offset: query.length);
    _debounce?.cancel();
    _runSearch(query, remember: true);
  }

  void _remember(String query) {
    if (query.isEmpty) {
      return;
    }
    _recentSearches.remove(query);
    _recentSearches.insert(0, query);
    if (_recentSearches.length > 8) {
      _recentSearches.removeLast();
    }
  }

  String _urlFor(Notice notice) {
    final raw = notice.url?.trim();
    if (raw == null || raw.isEmpty) {
      return '';
    }
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      return '';
    }
    return uri.toString();
  }

  Future<void> _openNotice(Notice notice) async {
    final url = _urlFor(notice);
    if (url.isEmpty) {
      final hasRaw = (notice.url?.trim() ?? '').isNotEmpty;
      AppToast.show(context, hasRaw ? '该通知链接不完整，无法在应用内打开' : '这条通知没有原文链接');
      return;
    }
    _remember(_query);
    await Navigator.of(
      context,
    ).push(appRoute<void>((_) => SimpleWebPage(title: notice.title, url: url)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _searchBar(),
            if (!_loading && _error == null && _index != null) _filterBar(),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.sm,
        AppSpace.snug,
        AppSpace.lg,
        AppSpace.snug,
      ),
      child: Row(
        children: <Widget>[
          IconButton(
            tooltip: '返回',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back, size: 22),
          ),
          Expanded(
            // 搜索框走 AppSearchField（和「教室与排课」两个 tab 同一份实现）。
            // 这里原本是一段手写复制：白底 + 投影 + 胶囊圆角(xxl) + 图标 19 +
            // 字号 body，而组件是白底 + 0.8 细边 + AppRadius.md + 图标 17，
            // 于是"搜索框"在三个页面是三种脸。手写版还有个副作用：清空键靠
            // `if (_query.isNotEmpty)` 判断，每敲一个字都要重建整行（含
            // TextField）；组件里用 ValueListenableBuilder 只重建那颗按钮。
            child: AppSearchField(
              controller: _controller,
              hintText: '搜索',
              autofocus: true,
              onChanged: _onChanged,
              onSubmitted: _submit,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterBar() {
    final kinds = _availableKinds;
    final chipTextHeight =
        MediaQuery.textScalerOf(context).scale(AppType.footnote) *
        AppType.lineNormal;
    final barHeight = math.max(
      38.0,
      (chipTextHeight + AppSpace.lg).ceilToDouble(),
    );
    return SizedBox(
      // 横向 ListView 的视口高度必须是有界值，不能换成 minHeight 约束；
      // 按实际字号缩放，chip 才不会在非线性大字号下被视口切掉
      height: barHeight,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        children: <Widget>[
          _kindChip('全部'),
          for (final kind in kinds) ...<Widget>[
            const SizedBox(width: AppSpace.tight),
            _kindChip(kind),
          ],
        ],
      ),
    );
  }

  Widget _kindChip(String label) {
    // 横向滚动的类型条：不做等分、不缩放，其余几何跟全站筛选胶囊一致
    return AppChoiceChip.filter(
      label: label,
      selected: _kind == label,
      centered: false,
      fitLabel: false,
      onTap: () {
        if (_kind == label) {
          return;
        }
        setState(() => _kind = label);
        _runSearch(_query);
      },
    );
  }

  Widget _body() {
    final p = context.palette;
    if (_loading) {
      return const Center(child: AppSpinner());
    }
    if (_error != null) {
      // 三态统一走 AsyncStateView：原来这里是手拼「一行灰字 + TextButton.icon」，
      // 和别处的「图标 + 文案 + 描边按钮」不是一张脸。
      return AsyncStateView(
        error: _error,
        onRetry: () {
          setState(() {
            _loading = true;
            _error = null;
          });
          _load();
        },
      );
    }
    if (_query.trim().isEmpty) {
      return _discover();
    }
    if (_hits.isEmpty) {
      return _emptyResult();
    }
    return AppScrollList(
      scrollToTop: true,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xs,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      // 原来是 ListView.builder（无间隔），别吃进 AppScrollList 默认的 10px
      separator: const SizedBox.shrink(),
      itemCount: _hits.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpace.xxs,
              AppSpace.xxs,
              AppSpace.xxs,
              AppSpace.sm,
            ),
            child: Text(
              '找到 ${_hits.length} 条通知',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          );
        }
        return _hitTile(_hits[index - 1]);
      },
    );
  }

  Widget _discover() {
    final p = context.palette;
    final at = _fetchedAt;
    final dataLabel = at == null ? '' : '（数据 ${DateFmt.md(at)}）';
    return AppScrollList.children(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      children: <Widget>[
        const AppSectionTitle(
          '热门搜索',
          padding: EdgeInsets.only(bottom: AppSpace.sm),
        ),
        const SizedBox(height: AppSpace.snug),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[for (final word in _hotSearches) _wordChip(word)],
        ),
        if (_recentSearches.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.xxl),
          const AppSectionTitle(
            '最近搜索',
            padding: EdgeInsets.only(bottom: AppSpace.sm),
          ),
          const SizedBox(height: AppSpace.snug),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (final word in _recentSearches) _wordChip(word),
            ],
          ),
        ],
        const SizedBox(height: 28),
        Text(
          '共 ${_notices.length} 条通知$dataLabel',
          style: TextStyle(
            fontSize: AppType.footnote,
            color: p.textSecondary,
            height: AppType.lineLoose,
          ),
        ),
      ],
    );
  }

  Widget _emptyResult() {
    final p = context.palette;
    return AppScrollList.children(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.xxxl,
        AppSpace.lg,
        AppSpace.xxl,
      ),
      children: <Widget>[
        Icon(Icons.search_off, size: 48, color: p.textSecondary),
        const SizedBox(height: AppSpace.md),
        const Text(
          '没有找到相关通知',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: AppType.callout,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: AppSpace.tight),
        Text(
          '换个关键词试试',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.footnote, color: p.textSecondary),
        ),
        const SizedBox(height: AppSpace.xxl),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final word in _hotSearches.take(6)) _wordChip(word),
          ],
        ),
      ],
    );
  }

  Widget _wordChip(String text) {
    // 热门搜索词也是"可点选的胶囊"：原来手拼 AppPressable + Container +
    // 白底 + 描边 + 圆角 xl，和 AppChoiceChip 的未选中态是同一个东西。
    return AppChoiceChip(
      label: text,
      selected: false,
      dense: true,
      radius: AppRadius.xl,
      minHeight: 32,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.tight,
      ),
      onTap: () => _searchFor(text),
    );
  }

  Widget _hitTile(SearchHit hit) {
    final p = context.palette;
    final notice = hit.notice;
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.all(AppSpace.md),
      onTap: () => _openNotice(notice),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _highlightedTitle(hit),
          const SizedBox(height: 7),
          Row(
            children: <Widget>[
              AppTag(
                notice.kind,
                color: p.noticeKind[notice.kind] ?? p.textSecondary,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  '${notice.dept} · ${notice.timeLabel}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: p.textSecondary),
            ],
          ),
        ],
      ),
    );
  }

  Widget _highlightedTitle(SearchHit hit) {
    final p = context.palette;
    final title = hit.notice.title;
    final terms = hit.terms.where((term) => term.length >= 2).toList();
    if (terms.isEmpty) {
      return Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: AppType.body,
          fontWeight: FontWeight.w600,
          height: AppType.lineNormal,
        ),
      );
    }

    final pattern = RegExp(
      terms.map(RegExp.escape).join('|'),
      caseSensitive: false,
    );
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in pattern.allMatches(title)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: title.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: title.substring(match.start, match.end),
          style: TextStyle(color: p.usstRedText, fontWeight: FontWeight.w700),
        ),
      );
      cursor = match.end;
    }
    if (cursor < title.length) {
      spans.add(TextSpan(text: title.substring(cursor)));
    }
    if (spans.isEmpty) {
      return Text(
        title,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: AppType.body,
          fontWeight: FontWeight.w600,
          height: AppType.lineNormal,
        ),
      );
    }

    return Text.rich(
      TextSpan(
        style: TextStyle(
          fontSize: AppType.body,
          fontWeight: FontWeight.w600,
          height: AppType.lineNormal,
          color: p.textPrimary,
        ),
        children: spans,
      ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
