import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_search_field.dart';
import '../widgets/filter_panel.dart';
import '../data/async_controller.dart';
import '../data/ext/ext_models.dart';
import '../data/models.dart';
import '../data/notice_prefs.dart';
import '../data/notice_rank.dart';
import '../data/notice_source.dart';
import '../services/ext/ext_host.dart';
import 'ext/ext_native_view.dart';
import 'home/widgets/notice_row.dart';
import 'simple_web.dart';
import '../widgets/app_spinner.dart';
import '../widgets/async_state.dart';
import '../widgets/app_scroll_list.dart';

/// 首页：AI 搜索框（搜索中心）+ 通知聚合流。数据来自可注入的 [NoticeSource]。
///
/// 通知不再按部门分块（那样 50 多个学院就是 50 个嵌套滚动区），
/// 改成一条按"分类权重 + 新鲜度 + 本院"排好序的扁平列表，顶部用筛选条收窄。
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.source = const DemoNoticeSource()});

  /// 通知数据源：默认演示数据，正式运行时由底部导航注入远端数据源。
  final NoticeSource source;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  /// 通知流：`NoticeUpdates` 会推多份，`runStream` 每份替换、首份即结束 loading
  final AsyncController<NoticeFeed> _feedCtl = AsyncController<NoticeFeed>(
    fallbackError: '通知加载失败，请检查网络后重试',
  );

  NoticeFeed? get _feed => _feedCtl.data;

  bool get _loading => _feedCtl.loading;

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    _feedCtl.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<Notice> _ranked = const <Notice>[];
  List<String> _kinds = const <String>[];

  /// `NoticeRanker.rank` 的结果缓存。
  ///
  /// 排序只跟「识别到的学院 / 选中的学院 / 类型」有关，跟搜索词无关。而搜索框
  /// 是**边打边筛**的（每敲一个字都 `_recompute`），7000+ 条重排一次约 1.6ms
  /// （`notice_parse_bench_test` 实测），逐字符输入就是每键排一遍。
  /// 这里按「feed 实例 + 三个筛选条件」缓存，打字时只剩一次线性过滤。
  List<Notice>? _rankedSource;
  List<({String title, String dept, String kind})>? _rankedSearchKeys;
  NoticeFeed? _rankedFeed;
  String _rankedKey = '';

  /// 用户选的筛选学院（null = 全部学院）
  String? _selectedCollege;

  /// 教务里识别到的学院：只用来排序加分、以及在选择框里置顶
  String? _detectedCollege;

  String _kind = '全部';
  String? _openMenu;

  /// 页面内的实时搜索词（不再跳转到单独的搜索页）
  String _query = '';
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _keyHandlerAttached = false;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
    _load();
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

  Future<void> _load({bool force = false}) async {
    final source = widget.source;
    final updates = source is NoticeUpdates
        ? (source as NoticeUpdates).fetchUpdates(force: force)
        : Stream<NoticeFeed>.fromFuture(source.fetch(force: force));

    await _feedCtl.runStream(
      () => updates,
      // 派生状态（类型表、排序结果）跟着每一份 feed 重算；这是页面自己的逻辑，
      // controller 不碰
      onData: (feed) {
        if (!mounted) return;
        setState(() {
          _kinds = NoticeRanker.kindsIn(feed.notices);
          _recompute();
        });
        unawaited(_loadPreferences(feed));
      },
      onFailure: (_) {
        if (!mounted) return;
        // 已经有数据时不要整页换成错误页：保留列表，只用一条提示说明这次刷新没成
        if (_feedCtl.hasData) {
          AppToast.show(context, '刷新失败，当前显示的是上次加载的数据');
        }
      },
      stillValid: () => identical(source, widget.source),
    );
  }

  Future<void> _loadPreferences(NoticeFeed feed) async {
    try {
      final depts = <String>{for (final n in feed.notices) n.dept};
      final detected = await NoticePrefs.detected(depts);
      final selected = await NoticePrefs.selected();
      // 期间又收到了新的 feed：这份偏好已经过期，不要盖回去
      if (!mounted || !identical(_feedCtl.data, feed)) {
        return;
      }
      if (detected == _detectedCollege && selected == _selectedCollege) return;
      setState(() {
        _detectedCollege = detected;
        _selectedCollege = selected;
        _recompute();
      });
    } catch (e) {
      debugPrint('[home] 学院偏好读取失败: $e');
    }
  }

  /// 重新算排序结果。
  ///
  /// **必须在 setState 内调用**——它直接改 `_ranked`，在外面调等于改了状态却不重建。
  void _recompute() {
    final feed = _feed;
    if (feed == null) return;
    final key = '${_detectedCollege ?? ''}|${_selectedCollege ?? ''}|$_kind';
    if (_rankedSource == null ||
        !identical(feed, _rankedFeed) ||
        key != _rankedKey) {
      _rankedSource = NoticeRanker.rank(
        feed.notices,
        college: _detectedCollege,
        filterCollege: _selectedCollege,
        kind: _kind,
      );
      _rankedSearchKeys = null;
      _rankedFeed = feed;
      _rankedKey = key;
    }
    final ranked = _rankedSource!;
    // 关键词和「学院 / 类型」筛选叠加生效：为当前 ranked 结果懒构建一次小写索引，
    // 后续逐字符打字零 String 分配。
    final query = _query.toLowerCase();
    if (query.isEmpty) {
      _ranked = ranked;
      return;
    }
    final searchKeys = _rankedSearchKeys ??=
        <({String title, String dept, String kind})>[
          for (final n in ranked)
            (
              title: n.title.toLowerCase(),
              dept: n.dept.toLowerCase(),
              kind: n.kind.toLowerCase(),
            ),
        ];
    final filtered = <Notice>[];
    for (var i = 0; i < ranked.length; i++) {
      final entry = searchKeys[i];
      if (entry.title.contains(query) ||
          entry.dept.contains(query) ||
          entry.kind.contains(query)) {
        filtered.add(ranked[i]);
      }
    }
    _ranked = filtered;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = AppLayout.horizontalInset(
              constraints.maxWidth,
              maxContentWidth: AppContentWidth.wide,
              minHorizontal: AppSpace.md,
            );
            return ListenableBuilder(
              listenable: _feedCtl,
              builder: (context, _) => Column(
                children: [
                  _searchBar(context, hPad: hPad),
                  if (_feed?.isOffline ?? false) _offlineBanner(hPad: hPad),
                  // 筛选条只要拿到数据就一直显示：之前它跟着列表一起消失，
                  // 筛出空结果就再也点不回来了
                  if (_feed != null) _filterBar(context, hPad: hPad),
                  Expanded(child: _body(hPad: hPad)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _body({required double hPad}) {
    final p = context.palette;
    if (_loading && _feed == null) {
      return const Center(child: AppSpinner());
    }
    if (_feed == null) {
      // 三态统一走 AsyncStateView：原来是手拼「灰字 + TextButton.icon +
      // 一行小字提示」，同一个 App 里对"取不到"有两种脸。
      // 失败原因优先用数据层写好的那句（AppException），别一律说"检查网络"。
      return AsyncStateView(
        error: _feedCtl.error ?? '通知加载失败，请检查网络后重试',
        onRetry: () => _load(force: true),
      );
    }
    return AppRefreshView(
      onRefresh: () => Future.wait(<Future<void>>[
        _load(force: true),
        ExtHost.instance.notifySlotRefresh(kExtCardSlotHome),
      ]),
      child: _ranked.isEmpty
          ? AppScrollView(
              physics: kAppListPhysics,
              slivers: <Widget>[
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: hPad),
                  sliver: const SliverToBoxAdapter(
                    child: ExtSlotCards(
                      slot: kExtCardSlotHome,
                      topSpacing: AppSpace.xs,
                    ),
                  ),
                ),
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: _emptyFilterBody(p),
                ),
              ],
            )
          : AppScrollList(
              physics: kAppListPhysics,
              scrollToTop: true,
              padding: EdgeInsets.fromLTRB(
                hPad,
                AppSpace.xs,
                hPad,
                AppSpace.xxl,
              ),
              // 原来是 ListView.builder（行与行之间没有间隔，间距由通知卡自己的
              // 外边距给），换成 AppScrollList 时不能吃进默认的 10px 空行
              separator: const SizedBox.shrink(),
              itemCount: _ranked.length + 1,
              itemBuilder: (context, i) => i == 0
                  ? const ExtSlotCards(slot: kExtCardSlotHome, topSpacing: 0)
                  : _noticeRow(_ranked[i - 1]),
            ),
    );
  }

  Widget _emptyFilterBody(AppPalette p) {
    final hasFilter = _kind != '全部' || _selectedCollege != null;
    final message = _query.isNotEmpty
        ? '没有找到「$_query」相关的通知'
        : (_selectedCollege != null
              ? '$_selectedCollege 暂时没有「$_kind」'
              : '暂时没有「$_kind」的通知');
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(message, style: TextStyle(color: p.textSecondary)),
          if (hasFilter || _query.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            TextButton.icon(
              onPressed: () {
                setState(() {
                  _kind = '全部';
                  _selectedCollege = null;
                  _query = '';
                  _searchController.clear();
                  _recompute();
                });
              },
              icon: const Icon(PhosphorIconsRegular.funnelX, size: 18),
              label: const Text('清除搜索与筛选'),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------- 顶部

  Widget _searchBar(BuildContext context, {required double hPad}) {
    // 就地搜索：输入即过滤，不再跳转搜索页
    return Padding(
      padding: EdgeInsets.only(
        left: hPad,
        top: AppSpace.md,
        right: hPad,
        bottom: AppSpace.sm,
      ),
      child: AppSearchField(
        controller: _searchController,
        focusNode: _searchFocus,
        hintText: '搜索',
        onChanged: (value) {
          setState(() {
            _query = value.trim();
            _recompute();
          });
        },
      ),
    );
  }

  Widget _offlineBanner({required double hPad}) {
    final feed = _feed!;
    final at = feed.fetchedAt;
    final when = at == null ? '' : '（数据 ${at.month}-${at.day}）';
    return AppNoticeBlock(
      margin: EdgeInsets.fromLTRB(hPad, 0, hPad, AppSpace.sm),
      tone: AppNoticeTone.warning,
      icon: PhosphorIconsRegular.cloudSlash,
      dense: true,
      message: '离线数据$when',
    );
  }

  final GlobalKey _collegePillKey = GlobalKey();
  final GlobalKey _kindPillKey = GlobalKey();

  /// 筛选栏：两个**互相独立**的筛选项（学院 / 类型），不是互斥的分段控件。
  ///
  /// 之前把它做成了 iOS 分段控件（一块白色滑块在两格之间平移），语义是错的：
  /// 分段控件表示"二选一"，而学院和类型是可以叠加的——选了「计算机学院」之后
  /// 还能再选「通知」，两块应该同时是选中态。滑块动画天然表达不了"两个都亮"。
  ///
  /// 现在改成两个独立的筛选胶囊（iOS filter chip 的观感）：
  ///   未选：浅灰底 + 次要文字 + 下箭头
  ///   已选：主色淡底 + 主色文字（粗细加一档），两个可以同时亮
  /// 3:1 的分宽保留——学院名动辄 8~13 个字，类型名固定 2 个字。
  Widget _filterBar(BuildContext context, {required double hPad}) {
    final collegeLabel = _selectedCollege ?? '学院';
    final collegeActive = _selectedCollege != null;
    final kindActive = _kind != '全部';

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, AppSpace.xxs, hPad, AppSpace.sm),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: _filterChip(
              anchorKey: _collegePillKey,
              label: collegeLabel,
              active: collegeActive,
              open: _openMenu == 'college',
              onTap: _openCollegeMenu,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            flex: 1,
            child: _filterChip(
              anchorKey: _kindPillKey,
              label: _kind,
              active: kindActive,
              open: _openMenu == 'kind',
              onTap: _openKindMenu,
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip({
    required GlobalKey anchorKey,
    required String label,
    required bool active,
    required bool open,
    required VoidCallback onTap,
  }) {
    // 锚点 key 必须挂在控件本身上：`showFilterPanel` 靠它的 context 算位置
    return AppChoiceChip(
      key: anchorKey,
      label: label,
      selected: active,
      open: open,
      dense: false,
      muted: true,
      centered: true,
      minHeight: 34,
      trailingIcon: PhosphorIconsRegular.caretDown,
      padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
      onTap: onTap,
    );
  }

  /// 锚在分段控件下方、**固定高度**的下拉面板（不翻转、常显滚动条）。
  ///
  /// Material 的 showMenu 会按剩余空间自动向上翻，且 50 多个学院时压成惯性
  /// 滚动、没有滚动条，所以这里自己画。
  Future<String?> _showPanel({
    required GlobalKey anchorKey,
    required List<FilterOption> items,
    bool searchable = false,
  }) {
    return showFilterPanel(
      context: context,
      anchorKey: anchorKey,
      items: items,
      searchable: searchable,
      searchHint: '搜索学院',
      emptyText: '没有匹配的学院',
    );
  }

  Future<void> _openKindMenu() async {
    if (_openMenu != null) return;
    setState(() => _openMenu = 'kind');
    final options = <String>['全部', ..._kinds];
    try {
      final picked = await _showPanel(
        anchorKey: _kindPillKey,
        items: <FilterOption>[
          for (final k in options)
            FilterOption(value: k, label: k, selected: _kind == k),
        ],
      );
      if (picked == null || !mounted) return;
      setState(() {
        _kind = picked;
        _recompute();
      });
    } finally {
      if (mounted) setState(() => _openMenu = null);
    }
  }

  /// 学院面板：全部学院 + 搜索框，教务识别到的置顶并打星。
  Future<void> _openCollegeMenu() async {
    if (_openMenu != null) return;
    final feed = _feed;
    if (feed == null) return;
    setState(() => _openMenu = 'college');
    final depts = <String>{
      for (final n in feed.notices)
        if (n.kind != '新闻' && n.kind != '党群') n.dept,
    }.toList()..sort();
    final detected = _detectedCollege;
    if (detected != null && depts.remove(detected)) {
      depts.insert(0, detected);
    }

    try {
      final picked = await _showPanel(
        anchorKey: _collegePillKey,
        searchable: true,
        items: <FilterOption>[
          FilterOption(
            value: '',
            label: '全部学院',
            selected: _selectedCollege == null,
          ),
          for (final d in depts)
            FilterOption(
              value: d,
              label: d,
              selected: _selectedCollege == d,
              starred: d == detected,
            ),
        ],
      );
      if (picked == null || !mounted) return;
      setState(() {
        _selectedCollege = picked.isEmpty ? null : picked;
        _recompute();
        unawaited(NoticePrefs.setSelected(_selectedCollege));
      });
    } finally {
      if (mounted) setState(() => _openMenu = null);
    }
  }

  // ---------------------------------------------------------------- 列表项

  Future<void> _openNotice(Notice notice) async {
    final raw = notice.url;
    if (raw == null || raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
      // 通知来自全校 63 个二级站点，相对路径没有可靠的基准域名。
      // 以前统一拼到 jwc.usst.edu.cn，会把图书馆/学院的通知打开成教务处的
      // 404 页面——宁可明确告诉用户打不开，也不要静默跳到错的站点。
      if (!mounted) return;
      AppToast.show(context, '该通知链接不完整，无法在应用内打开');
      return;
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(title: notice.title, url: uri.toString()),
      ),
    );
  }

  Future<void> _showNoticeContextMenu(Notice notice, Offset globalPos) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) return;
    final localPos = overlay.globalToLocal(globalPos);
    final rawUrl = notice.url?.trim() ?? '';
    final uri = rawUrl.isEmpty ? null : Uri.tryParse(rawUrl);
    final hasValidUrl = uri != null && uri.hasScheme && uri.host.isNotEmpty;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(localPos.dx, localPos.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        const PopupMenuItem<String>(value: 'open', child: Text('打开原文')),
        const PopupMenuItem<String>(value: 'copy_title', child: Text('复制标题')),
        if (hasValidUrl) ...<PopupMenuEntry<String>>[
          const PopupMenuItem<String>(value: 'copy_url', child: Text('复制链接')),
          const PopupMenuItem<String>(
            value: 'open_external',
            child: Text('在浏览器打开'),
          ),
        ],
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'open':
        await _openNotice(notice);
      case 'copy_title':
        await Clipboard.setData(ClipboardData(text: notice.title));
        if (mounted) AppToast.show(context, '已复制标题');
      case 'copy_url':
        await Clipboard.setData(ClipboardData(text: rawUrl));
        if (mounted) AppToast.show(context, '已复制链接');
      case 'open_external':
        if (uri == null) return;
        try {
          final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
          if (!ok && mounted) AppToast.show(context, '未能打开系统浏览器');
        } catch (_) {
          if (mounted) AppToast.show(context, '打开系统浏览器失败');
        }
    }
  }

  Widget _noticeRow(Notice n) => NoticeRow(
    notice: n,
    onTap: () => _openNotice(n),
    onSecondaryTapPosition: (pos) => _showNoticeContextMenu(n, pos),
  );
}
