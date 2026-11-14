import 'package:flutter/material.dart';

import 'dart:async';

import '../widgets/app_pressable.dart';
import '../widgets/app_toast.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/filter_panel.dart';
import '../data/models.dart';
import '../data/notice_prefs.dart';
import '../data/notice_rank.dart';
import '../data/notice_source.dart';
import 'simple_web.dart';
import '../widgets/app_spinner.dart';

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
  NoticeFeed? _feed;
  Object? _error;
  bool _loading = true;
  int _generation = 0;

  @override
  void dispose() {
    // 页面销毁时如果面板还开着，overlay 会泄漏。
    // 面板自己关闭时已经 remove 过，这里必须先看 mounted，否则二次 remove 会断言
    final panel = _panelEntry;
    if (panel != null && panel.mounted) panel.remove();
    _panelEntry = null;
    _generation++;
    _searchController.dispose();
    super.dispose();
  }

  List<Notice> _ranked = const <Notice>[];
  List<String> _kinds = const <String>[];

  /// 用户选的筛选学院（null = 全部学院）
  String? _selectedCollege;

  /// 教务里识别到的学院：只用来排序加分、以及在选择框里置顶
  String? _detectedCollege;

  String _kind = '全部';

  /// 页面内的实时搜索词（不再跳转到单独的搜索页）
  String _query = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final generation = ++_generation;
    if (!force) setState(() => _loading = true);
    try {
      final source = widget.source;
      final updates = source is NoticeUpdates
          ? (source as NoticeUpdates).fetchUpdates(force: force)
          : Stream.fromFuture(source.fetch(force: force));
      await for (final feed in updates) {
        if (!mounted || generation != _generation) return;
        setState(() {
          _feed = feed;
          _error = null;
          _kinds = NoticeRanker.kindsIn(feed.notices);
          _loading = false;
          _recompute();
        });
        unawaited(_loadPreferences(feed, generation));
      }
    } catch (e) {
      if (!mounted || generation != _generation) return;
      debugPrint('[home] 通知加载失败: $e');
      setState(() {
        _error = e;
        _loading = false;
      });
      // 已经有数据时不要整页换成错误页：保留列表，只用一条提示说明这次刷新没成
      if (_feed != null) {
        AppToast.show(context, '刷新失败，当前显示的是上次加载的数据');
      }
    }
  }

  Future<void> _loadPreferences(NoticeFeed feed, int generation) async {
    try {
      final depts = <String>{for (final n in feed.notices) n.dept};
      final detected = await NoticePrefs.detected(depts);
      final selected = await NoticePrefs.selected();
      if (!mounted || generation != _generation || !identical(_feed, feed)) {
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
    final ranked = NoticeRanker.rank(
      feed.notices,
      college: _detectedCollege,
      filterCollege: _selectedCollege,
      kind: _kind,
    );
    // 关键词和「学院 / 类型」筛选叠加生效
    _ranked = _query.isEmpty
        ? ranked
        : ranked
              .where(
                (n) =>
                    n.title.toLowerCase().contains(_query.toLowerCase()) ||
                    n.dept.toLowerCase().contains(_query.toLowerCase()) ||
                    n.kind.toLowerCase().contains(_query.toLowerCase()),
              )
              .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: SafeArea(
        child: Column(
          children: [
            _searchBar(context),
            if (_feed?.isOffline ?? false) _offlineBanner(),
            // 筛选条只要拿到数据就一直显示：之前它跟着列表一起消失，
            // 筛出空结果就再也点不回来了
            if (_feed != null) _filterBar(context),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: AppSpinner(radius: 8));
    }
    if (_feed == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              '通知加载失败',
              style: TextStyle(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              onPressed: () => _load(force: true),
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('重试'),
            ),
            if (_error != null)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  '请检查网络后重试',
                  maxLines: 3,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
          ],
        ),
      );
    }
    if (_ranked.isEmpty) {
      final hasFilter = _kind != '全部' || _selectedCollege != null;
      final message = _query.isNotEmpty
          ? '没有找到「$_query」相关的通知'
          : (_selectedCollege != null
                ? '$_selectedCollege 暂时没有「$_kind」'
                : '暂时没有「$_kind」的通知');
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              style: const TextStyle(color: AppColors.textSecondary),
            ),
            if (hasFilter || _query.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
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
                icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                label: const Text('清除搜索与筛选'),
              ),
            ],
          ],
        ),
      );
    }
    return AppRefreshView(
      onRefresh: () => _load(force: true),
      child: ListView.builder(
        physics: kAppListPhysics,
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: _ranked.length,
        itemBuilder: (context, i) => _noticeRow(_ranked[i]),
      ),
    );
  }

  // ---------------------------------------------------------------- 顶部

  Widget _searchBar(BuildContext context) {
    // 就地搜索：输入即过滤，不再跳转搜索页
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.md,
        AppSpace.md,
        AppSpace.sm,
      ),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        decoration: BoxDecoration(
          color: AppColors.fill.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: Row(
          children: <Widget>[
            const Icon(Icons.search, size: 17, color: AppColors.iconMuted),
            const SizedBox(width: AppRadius.xs),
            Expanded(
              child: TextField(
                controller: _searchController,
                style: const TextStyle(fontSize: AppType.callout),
                cursorColor: AppColors.usstRed,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.symmetric(vertical: AppSpace.sm),
                  hintStyle: TextStyle(
                    fontSize: AppType.body,
                    color: AppColors.iconMuted,
                  ),
                ),
                onChanged: (value) {
                  setState(() {
                    _query = value.trim();
                    _recompute();
                  });
                },
              ),
            ),
            if (_query.isNotEmpty)
              GestureDetector(
                onTap: () {
                  _searchController.clear();
                  setState(() {
                    _query = '';
                    _recompute();
                  });
                },
                child: const Icon(
                  Icons.cancel,
                  size: 16,
                  color: AppColors.iconMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _offlineBanner() {
    final feed = _feed!;
    final at = feed.fetchedAt;
    final when = at == null ? '' : '（数据 ${at.month}-${at.day}）';
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(
        AppSpace.pageH,
        0,
        AppSpace.pageH,
        AppSpace.sm,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        // 离线提示走警告色家族，不再自带一套琥珀
        color: AppColors.warningFaint,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Text(
        '离线数据$when',
        style: const TextStyle(
          fontSize: AppType.caption1,
          color: AppColors.warningText,
        ),
      ),
    );
  }

  OverlayEntry? _panelEntry;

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
  Widget _filterBar(BuildContext context) {
    final collegeLabel = _selectedCollege ?? '学院';
    final collegeActive = _selectedCollege != null;
    final kindActive = _kind != '全部';

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.md,
        AppSpace.xxs,
        AppSpace.md,
        AppSpace.sm,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            flex: 3,
            child: _filterChip(
              anchorKey: _collegePillKey,
              label: collegeLabel,
              active: collegeActive,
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
    required VoidCallback onTap,
  }) {
    final color = active ? AppColors.usstRed : AppColors.label;
    return AppPressable(
      key: anchorKey,
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: AnimatedContainer(
        duration: AppMotion.of(context, AppMotion.quick),
        curve: AppMotion.standard,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
        decoration: BoxDecoration(
          // 未选也是白底 + 细边，不再是"灰底无框"那种半透明感
          color: active ? AppColors.redTint : Colors.white,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(
            color: active
                ? AppColors.usstRed.withValues(alpha: 0.24)
                : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: AppMotion.of(context, AppMotion.quick),
                curve: AppMotion.standard,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                  color: color,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            // 有下箭头才看得出"点一下会弹面板"；
            // 「本院」这类标记放在面板的选项里（星标），不在按钮上打点
            Icon(
              Icons.keyboard_arrow_down,
              size: 16,
              color: active ? AppColors.usstRed : AppColors.textMuted,
            ),
          ],
        ),
      ),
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
      onEntryCreated: (entry) => _panelEntry = entry,
    );
  }

  Future<void> _openKindMenu() async {
    final options = <String>['全部', ..._kinds];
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
  }

  /// 学院面板：全部学院 + 搜索框，教务识别到的置顶并打星。
  Future<void> _openCollegeMenu() async {
    final feed = _feed;
    if (feed == null) return;
    final depts = <String>{
      for (final n in feed.notices)
        if (n.kind != '新闻' && n.kind != '党群') n.dept,
    }.toList()..sort();
    final detected = _detectedCollege;
    if (detected != null && depts.remove(detected)) {
      depts.insert(0, detected);
    }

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
  }

  // ---------------------------------------------------------------- 列表项

  static const Map<String, Color> _kindColors = <String, Color>{
    '竞赛': Color(0xFFE53935),
    '教学': Color(0xFF1E88E5),
    '通知': Color(0xFFF29D38),
    '讲座': Color(0xFF7E57C2),
    '学工': Color(0xFF26A69A),
    '就业': Color(0xFF43A047),
    '科研': Color(0xFF3949AB),
    '招生': Color(0xFF00ACC1),
    '新闻': AppColors.textSecondary,
    '党群': AppColors.textMuted,
  };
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

  Widget _noticeRow(Notice n) {
    final color = _kindColors[n.kind] ?? AppColors.textMuted;
    // 用 Material 承载白底：原来白底画在 Container 上，会把 InkWell 的水波纹
    // 盖住，点击毫无反馈
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openNotice(n),
          // 左侧色条改成卡片自身的左边框：跟着内容长高，
          // 标题占两行时也不会缺一截（以前写死 height: 32）。
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 3)),
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpace.sm,
              AppSpace.md,
              AppSpace.sm,
              AppSpace.md,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpace.xs,
                              vertical: AppSpace.xxs,
                            ),
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(
                                AppRadius.micro,
                              ),
                            ),
                            child: Text(
                              n.kind,
                              style: TextStyle(
                                fontSize: AppType.caption2,
                                color: color,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          const SizedBox(width: AppRadius.xs),
                          Flexible(
                            child: Text(
                              n.dept,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppType.caption2,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        n.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppType.subhead,
                          height: AppType.lineSnug,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Column(
                  children: <Widget>[
                    Text(
                      n.timeLabel,
                      style: const TextStyle(
                        fontSize: AppType.caption2,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    const Icon(
                      Icons.chevron_right,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
