import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/jwc/classroom_api.dart';
import '../../data/jwc/school_schedule_store.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/async_state.dart';
import '../../widgets/auth_gate.dart';
import '../../widgets/filter_panel.dart';
import 'widgets/school_course_card.dart';

/// 全校课表检索 Tab 页面（基于整学期本地排课快照即时检索）
class SchoolCourseTab extends StatefulWidget {
  const SchoolCourseTab({super.key, this.api, this.repository});
  final ClassroomApi? api;
  final SchoolScheduleRepository? repository;

  @override
  State<SchoolCourseTab> createState() => _SchoolCourseTabState();
}

class _SchoolCourseTabState extends State<SchoolCourseTab>
    with AutomaticKeepAliveClientMixin {
  final TextEditingController _searchController = TextEditingController();

  late final SchoolScheduleRepository? _ownedRepo = widget.api != null
      ? SchoolScheduleRepository(apiFactory: () => widget.api!, persist: false)
      : null;

  SchoolScheduleRepository get _repo =>
      widget.repository ?? _ownedRepo ?? SchoolScheduleRepository.instance;

  /// 当前展开的下拉（箭头翻转用）
  String? _openMenu;

  /// 四个筛选下拉的锚点（showFilterPanel 靠它算位置）
  final GlobalKey _collegePillKey = GlobalKey();
  final GlobalKey _levelPillKey = GlobalKey();
  final GlobalKey _dayPillKey = GlobalKey();
  final GlobalKey _weekPillKey = GlobalKey();

  String _selectedCollege = '全部学院';
  String _selectedLevel = 'ALL'; // 'ALL', 'UNDERGRADUATE', 'GRADUATE'
  int _selectedCourseDay = -1; // -1: 全部, 1-7
  int _selectedCourseWeek = -1; // -1: 全部, 0: 当前周, 1-20
  var _authIdentity = JwglAuth.instance.client;

  @override
  bool get wantKeepAlive => true;

  bool get _onlyThisWeek => _selectedCourseWeek == 0;

  bool get _hasActiveFilters =>
      _selectedCollege != '全部学院' ||
      _selectedLevel != 'ALL' ||
      _selectedCourseDay != -1 ||
      _selectedCourseWeek != -1;

  bool get _hasQueryOrFilter =>
      _searchController.text.trim().isNotEmpty || _hasActiveFilters;

  void _authChanged() {
    final client = JwglAuth.instance.client;
    if (identical(client, _authIdentity)) return;
    _authIdentity = client;
    if (!mounted) return;
    if (client != null &&
        (!_repo.hasData || _repo.failure == AppFailure.auth)) {
      _repo.ensureLoaded();
    } else {
      setState(() {});
    }
  }

  @override
  void initState() {
    super.initState();
    JwglAuth.instance.addListener(_authChanged);
    _repo.ensureLoaded();
  }

  @override
  void didUpdateWidget(covariant SchoolCourseTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _repo.ensureLoaded();
    }
  }

  @override
  void dispose() {
    JwglAuth.instance.removeListener(_authChanged);
    _searchController.dispose();
    _ownedRepo?.dispose();
    super.dispose();
  }

  Future<void> _refresh({bool forceRefresh = false}) async {
    final err = await _repo.ensureLoaded(forceRefresh: forceRefresh);
    if (err != null && mounted) {
      AppToast.show(context, err);
    }
  }

  String get _displayLevel {
    switch (_selectedLevel) {
      case 'UNDERGRADUATE':
        return '仅本科';
      case 'GRADUATE':
        return '仅研究生';
      default:
        return '本研不限';
    }
  }

  String _displayCourseWeek(int currentWeek) {
    if (_selectedCourseWeek == 0) return '本周（第$currentWeek周）';
    if (_selectedCourseWeek > 0) return '第$_selectedCourseWeek周';
    return '全部周次';
  }

  void _resetFilters() {
    setState(() {
      _selectedCollege = '全部学院';
      _selectedLevel = 'ALL';
      _selectedCourseDay = -1;
      _selectedCourseWeek = -1;
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return ListenableBuilder(
      listenable: _repo,
      builder: (context, _) {
        final currentWeek = (CalendarService.instance.currentWeek ?? 1).clamp(
          1,
          20,
        );
        final hasData = _repo.hasData;
        final loading = _repo.loading && !hasData;
        final error = !hasData ? _repo.error : null;
        final unauthenticated =
            !hasData &&
            !loading &&
            error == null &&
            JwglAuth.instance.client == null &&
            widget.api == null &&
            widget.repository == null;

        final filtered = hasData && _hasQueryOrFilter
            ? ClassroomApi.filterSchoolCourses(
                _repo.courses,
                keyword: _searchController.text,
                college: _selectedCollege,
                level: _selectedLevel,
                dayOfWeek: _selectedCourseDay,
                week: _selectedCourseWeek,
                currentWeek: currentWeek,
              )
            : const <SchoolCourse>[];

        return AppRefreshView(
          onRefresh: () => _refresh(forceRefresh: true),
          child: AppScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildSearchBar(),
                    _buildFiltersRow(currentWeek),
                    if (unauthenticated)
                      LoginRequiredNotice(
                        gate: AuthGate.jwgl,
                        action: '首次同步本学期全校排课（之后本地秒查）',
                        dense: true,
                        margin: const EdgeInsets.fromLTRB(
                          AppSpace.lg,
                          AppSpace.xs,
                          AppSpace.lg,
                          AppSpace.xs,
                        ),
                        onLogin: () => openAuthLogin(context, AuthGate.jwgl),
                      ),
                    if (hasData &&
                        _hasQueryOrFilter &&
                        !loading &&
                        error == null)
                      _buildSearchSummary(filtered.length),
                  ],
                ),
              ),
              if (loading)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AsyncStateView(
                      loading: true,
                      loadingText: SchoolScheduleRepository.formatSyncProgress(
                        _repo.progress,
                      ),
                    ),
                  ),
                )
              else if (error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AuthAwareErrorState(
                      message: error,
                      gate: _repo.failure == AppFailure.auth
                          ? AuthGate.jwgl
                          : null,
                      onRetry: () => _refresh(forceRefresh: true),
                    ),
                  ),
                )
              else if (!hasData || !_hasQueryOrFilter)
                SliverToBoxAdapter(child: _buildInitialGuide(hasData: hasData))
              else if (filtered.isEmpty)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AsyncStateView(
                      emptyText: '未找到符合条件的课程排课\n换个关键词，或放宽学院/星期/周次筛选',
                      emptyIcon: Icons.search_off_outlined,
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.lg,
                    vertical: AppSpace.sm,
                  ),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (ctx, i) => SchoolCourseCard(
                        course: filtered[i],
                        currentWeek: currentWeek,
                      ),
                      childCount: filtered.length,
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: AppSpace.xxxl)),
            ],
          ),
        );
      },
    );
  }

  /// 搜索框 + 右侧「仅看本周」开关（与「空教室」顶部行结构完全对称）
  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: AppSearchField(
              controller: _searchController,
              hintText: '搜索课程名、教师或8位课程代码',
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
            ),
          ),
          const SizedBox(width: AppSpace.snug),
          AppChoiceChip(
            label: '仅看本周',
            icon: _onlyThisWeek
                ? Icons.check_circle_rounded
                : Icons.radio_button_unchecked,
            selected: _onlyThisWeek,
            tone: AppChoiceTone.success,
            radius: AppRadius.md,
            minHeight: 40,
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.snug),
            onTap: () => setState(() {
              _selectedCourseWeek = _onlyThisWeek ? -1 : 0;
            }),
          ),
        ],
      ),
    );
  }

  /// 筛选：**两行 × 两个下拉**，四个都走 `showFilterPanel`，与「空教室」完全对齐。
  Widget _buildFiltersRow(int currentWeek) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.xs,
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              AppFilterPill(
                key: _collegePillKey,
                icon: Icons.apartment_outlined,
                label: _selectedCollege == '全部学院' ? '全部学院' : _selectedCollege,
                isFiltered: _selectedCollege != '全部学院',
                open: _openMenu == 'college',
                onTap: _openCollegeMenu,
              ),
              const SizedBox(width: AppSpace.sm),
              AppFilterPill(
                key: _levelPillKey,
                icon: Icons.school_outlined,
                label: _displayLevel,
                isFiltered: _selectedLevel != 'ALL',
                open: _openMenu == 'level',
                onTap: _openLevelMenu,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: <Widget>[
              AppFilterPill(
                key: _dayPillKey,
                icon: Icons.calendar_today_outlined,
                label: _selectedCourseDay == -1
                    ? '全部星期'
                    : kCourseDays[_selectedCourseDay - 1].name,
                isFiltered: _selectedCourseDay != -1,
                open: _openMenu == 'day',
                onTap: _openDayMenu,
              ),
              const SizedBox(width: AppSpace.sm),
              AppFilterPill(
                key: _weekPillKey,
                icon: Icons.date_range_outlined,
                label: _displayCourseWeek(currentWeek),
                isFiltered: _selectedCourseWeek != -1,
                open: _openMenu == 'week',
                onTap: () => _openWeekMenu(currentWeek),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ 下拉面板

  Future<void> _openCollegeMenu() async {
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'college');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _collegePillKey,
      minWidth: 220,
      items: <FilterOption>[
        for (final c in <String>['全部学院', ..._repo.colleges])
          FilterOption(value: c, label: c, selected: c == _selectedCollege),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedCollege = picked);
  }

  Future<void> _openLevelMenu() async {
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'level');
    const options = <({String value, String label})>[
      (value: 'ALL', label: '本研不限'),
      (value: 'UNDERGRADUATE', label: '仅本科'),
      (value: 'GRADUATE', label: '仅研究生'),
    ];
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _levelPillKey,
      items: <FilterOption>[
        for (final o in options)
          FilterOption(
            value: o.value,
            label: o.label,
            selected: o.value == _selectedLevel,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedLevel = picked);
  }

  Future<void> _openDayMenu() async {
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'day');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _dayPillKey,
      items: <FilterOption>[
        FilterOption(
          value: '-1',
          label: '全部星期',
          selected: _selectedCourseDay == -1,
        ),
        for (final d in kCourseDays)
          FilterOption(
            value: '${d.day}',
            label: d.name,
            selected: d.day == _selectedCourseDay,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedCourseDay = int.parse(picked));
  }

  Future<void> _openWeekMenu(int currentWeek) async {
    FocusScope.of(context).unfocus();
    setState(() => _openMenu = 'week');
    const allWeeks = 20;
    final selectedIndex = _selectedCourseWeek == -1
        ? 0
        : _selectedCourseWeek == 0
        ? 1
        : _selectedCourseWeek + 1;
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 3.0);
    final initialOffset = ((selectedIndex - 1) * 44.0 * scale).clamp(
      0.0,
      double.infinity,
    );
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _weekPillKey,
      minWidth: 180,
      initialScrollOffset: initialOffset,
      items: <FilterOption>[
        FilterOption(
          value: '-1',
          label: '全部周次',
          selected: _selectedCourseWeek == -1,
        ),
        FilterOption(
          value: '0',
          label: '本周（第$currentWeek周）',
          selected: _selectedCourseWeek == 0,
        ),
        for (var w = 1; w <= allWeeks; w++)
          FilterOption(
            value: '$w',
            label: '第$w周',
            selected: _selectedCourseWeek == w,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedCourseWeek = int.parse(picked));
  }

  Widget _resetButton() {
    final p = context.palette;
    return TextButton(
      style: TextButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.tight),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: p.usstRedText,
      ),
      onPressed: _resetFilters,
      child: const Text('重置筛选', style: TextStyle(fontSize: AppType.footnote)),
    );
  }

  /// 检索结果一行：和「空教室」的检索统计同一个版式
  Widget _buildSearchSummary(int count) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.md,
        AppSpace.xs,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: RichText(
              text: TextSpan(
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textSecondary,
                ),
                children: <TextSpan>[
                  const TextSpan(text: '检索结果：共找到 '),
                  TextSpan(
                    text: '$count ',
                    style: TextStyle(
                      color: p.usstRedText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const TextSpan(text: '个教学班排课'),
                ],
              ),
            ),
          ),
          if (_hasActiveFilters)
            _resetButton()
          else if (_repo.savedAt != null)
            Text(
              SchoolScheduleRepository.formatSyncTime(_repo.savedAt!),
              style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
            ),
        ],
      ),
    );
  }

  Widget _buildInitialGuide({required bool hasData}) {
    final p = context.palette;
    final tags = <String>[
      '高等数学',
      '大学物理',
      '线性代数',
      '微积分',
      '程序设计',
      '大学英语',
      '管理学院',
      '机械工程学院',
      '光电信息与计算机工程学院',
      '体育教学部',
    ];

    final statusSummary = hasData
        ? '已缓存本学期 ${_repo.courses.length} 个教学班排课'
              '${_repo.savedAt != null ? '（${SchoolScheduleRepository.formatSyncTime(_repo.savedAt!)}）' : ''}，输入即出结果，下拉可刷新。'
        : '首次同步后将整学期排课缓存在本地，后续离线也能即时检索。';

    return Padding(
      padding: const EdgeInsets.all(AppSpace.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCard(
            bordered: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(
                      Icons.tips_and_updates_outlined,
                      color: p.usstRedText,
                      size: 20,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      '全校课表搜索说明',
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.snug),
                Text(
                  '• 支持按课程名称模糊检索（如“高等数学”）、任课老师姓名（如“张老师”）或 8 位教务课程代码。\n'
                  '• 支持按开课学院、本科生/研究生层级、星期几与教学周即时筛选。\n'
                  '• $statusSummary',
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    height: AppType.lineLoose,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  '快捷热门检索',
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
              if (_hasActiveFilters) _resetButton(),
            ],
          ),
          const SizedBox(height: AppSpace.snug),
          Wrap(
            spacing: AppSpace.sm,
            runSpacing: AppSpace.sm,
            children: tags.map((t) {
              return AppChoiceChip(
                label: t,
                selected: false,
                dense: true,
                pill: true,
                onTap: () {
                  FocusScope.of(context).unfocus();
                  if (!hasData &&
                      JwglAuth.instance.client == null &&
                      widget.api == null &&
                      widget.repository == null) {
                    openAuthLogin(context, AuthGate.jwgl);
                    return;
                  }
                  if (t.contains('学院') || t.contains('部')) {
                    setState(() => _selectedCollege = t);
                    _searchController.clear();
                  } else {
                    _searchController.text = t;
                  }
                  setState(() {});
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
