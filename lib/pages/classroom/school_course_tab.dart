import 'package:flutter/material.dart';

import '../../widgets/app_toast.dart';
import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../widgets/auth_gate.dart';
import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/async_controller.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/jwc/classroom_api.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/async_state.dart';
import '../../widgets/app_surfaces.dart';
import 'widgets/school_course_card.dart';
import '../../widgets/filter_panel.dart';

/// 全校课表检索 Tab 页面
class SchoolCourseTab extends StatefulWidget {
  const SchoolCourseTab({super.key, this.api});
  final ClassroomApi? api;

  @override
  State<SchoolCourseTab> createState() => _SchoolCourseTabState();
}

class _SchoolCourseTabState extends State<SchoolCourseTab> {
  final TextEditingController _searchController = TextEditingController();

  /// 排课结果：切筛选/重搜用 `preempt` 顶掉在途请求
  final AsyncController<List<SchoolCourse>> _courses =
      AsyncController<List<SchoolCourse>>(fallbackError: '全校排课查询失败');

  List<SchoolCourse> get _schoolCourses =>
      _courses.data ?? const <SchoolCourse>[];

  bool get _loading => _courses.loading;

  String? get _error => _courses.error;

  /// 是否查过（切换 Tab 回来时自动重搜：`_searched` 是视图状态，不下沉）
  bool _searched = false;

  /// 当前展开的下拉（箭头翻转用）
  String? _openMenu;

  /// 四个筛选下拉的锚点（showFilterPanel 靠它算位置）
  final GlobalKey _collegePillKey = GlobalKey();
  final GlobalKey _levelPillKey = GlobalKey();
  final GlobalKey _dayPillKey = GlobalKey();
  final GlobalKey _weekPillKey = GlobalKey();
  List<String> _colleges = ClassroomApi.defaultColleges;

  String _selectedCollege = '全部学院';
  String _selectedLevel = 'ALL'; // 'ALL', 'UNDERGRADUATE', 'GRADUATE'
  int _selectedCourseDay = -1; // -1: 全部, 1-7
  int _selectedCourseWeek = -1; // -1: 全部, 0: 当前周, 1-20

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _courses.dispose();
    super.dispose();
  }

  Future<void> _loadColleges() async {
    final client = JwglAuth.instance.client;
    if (client == null) return;
    final api = ClassroomApi(client);
    final res = await api.fetchColleges();
    if (mounted && res.isNotEmpty) {
      setState(() {
        _colleges = res;
      });
    }
  }

  Future<void> _searchSchoolCourses({bool forceRefresh = false}) async {
    final client = JwglAuth.instance.client;
    final keyword = _searchController.text.trim();
    if (keyword.isEmpty && _selectedCollege == '全部学院') {
      AppToast.show(context, '请输入课程名、老师姓名、课程代码，或选择一个开课学院');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _searched = true);

    await _courses.run(
      () async {
        if (client == null && widget.api == null) {
          throw AppException(
            AppFailure.auth,
            AuthGate.jwgl.messageFor('查询全校排课'),
          );
        }
        final api = widget.api ?? ClassroomApi(client!);
        final termId = CalendarService.instance.termId;
        var xn = '';
        var xq = '';
        if (termId.contains('-')) {
          final lastIdx = termId.lastIndexOf('-');
          xn = termId.substring(0, lastIdx);
          xq = termId.substring(lastIdx + 1);
        }
        final collegeArg = _selectedCollege == '全部学院' ? '' : _selectedCollege;

        return api.queryCourses(
          keyword: keyword,
          college: collegeArg,
          xn: xn,
          xq: xq,
          forceRefresh: forceRefresh,
        );
      },
      // 改筛选/改星期后重搜：后来的请求要顶掉在途的那个
      preempt: true,
      stillValid: () => identical(client, JwglAuth.instance.client),
    );
  }

  List<SchoolCourse> get _filteredCourses {
    final currentWeek = CalendarService.instance.currentWeek ?? 1;

    return _schoolCourses.where((c) {
      // 1. 本研筛选
      if (_selectedLevel == 'UNDERGRADUATE' && !c.isUndergraduate) return false;
      if (_selectedLevel == 'GRADUATE' && !c.isGraduate) return false;

      // 2. 学院筛选
      if (_selectedCollege != '全部学院' && c.college != _selectedCollege) {
        return false;
      }

      // 3. 星期筛选
      if (_selectedCourseDay > 0) {
        final hasDay = c.slots.any((s) => s.dayOfWeek == _selectedCourseDay);
        if (!hasDay) return false;
      }

      // 4. 周次筛选
      if (_selectedCourseWeek == 0) {
        final hasWeek = c.slots.any((s) => s.isActiveInWeek(currentWeek));
        if (!hasWeek) return false;
      } else if (_selectedCourseWeek > 0) {
        final hasWeek = c.slots.any(
          (s) => s.isActiveInWeek(_selectedCourseWeek),
        );
        if (!hasWeek) return false;
      }

      return true;
    }).toList();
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
    if (_selectedCourseWeek == 0) return '本周(第$currentWeek周)';
    if (_selectedCourseWeek > 0) return '第$_selectedCourseWeek周';
    return '全部周次';
  }

  bool get _hasActiveFilters =>
      _selectedCollege != '全部学院' ||
      _selectedLevel != 'ALL' ||
      _selectedCourseDay != -1 ||
      _selectedCourseWeek != -1;

  void _resetFilters() {
    setState(() {
      _selectedCollege = '全部学院';
      _selectedLevel = 'ALL';
      _selectedCourseDay = -1;
      _selectedCourseWeek = -1;
    });
    if (_searched) {
      _searchSchoolCourses();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _courses,
      builder: (context, _) {
        final filtered = _filteredCourses;
        final currentWeek = CalendarService.instance.currentWeek ?? 1;

        return AppScrollView(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildSearchBar(),
                  _buildFiltersRow(currentWeek),
                  if (_searched) _buildSearchSummary(filtered.length),
                ],
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: AsyncStateView(
                    loading: true,
                    loadingText: '正在查询全校排课库…',
                  ),
                ),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: AsyncStateView(
                    error: _error,
                    onRetry: () => _searchSchoolCourses(forceRefresh: true),
                  ),
                ),
              )
            else if (!_searched)
              SliverToBoxAdapter(child: _buildInitialGuide())
            else if (filtered.isEmpty)
              SliverFillRemaining(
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
        );
      },
    );
  }

  Widget _buildSearchBar() {
    final p = context.palette;
    return Padding(
      // 和「空教室」一样铺在页面底色上，不再是一条通栏白带
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Row(
        children: <Widget>[
          Expanded(
            child: AppSearchField(
              controller: _searchController,
              hintText: '搜索课程名、教师或8位课程代码',
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _searchSchoolCourses(),
            ),
          ),
          const SizedBox(width: AppSpace.snug),
          // 高度交给按钮自己的内边距：固定 42 在大字号下会把「查询」裁掉
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: p.usstRed,
              foregroundColor: Colors.white,
              elevation: 0,
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
            ),
            onPressed: () => _searchSchoolCourses(),
            child: const Text(
              '查询',
              style: TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 筛选：**两行 × 两个下拉**，四个都走 `showFilterPanel`（和首页「学院/类型」、
  /// 空教室、空间预约同一套锚点面板；不再自绘 `showAppSheet` 那种旧弹层）。
  ///
  /// 之前是四个等宽的 chip 挤在一行里：「全部学院」「本研不限」「全部星期」
  /// 「本周(第9周)」每个只有 ~85dp，学院名一长就被截成「光电信…」，看不出选的是啥。
  /// 现在一行两个，每个拿到半屏宽，长名字也放得下；已选条件不再另起一行标签
  /// （下拉里就写着当前值），只留一个「重置」。
  Widget _buildFiltersRow(int currentWeek) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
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
              if (_hasActiveFilters) ...<Widget>[
                const SizedBox(width: AppSpace.xs),
                AppPressable(
                  tooltip: '重置筛选',
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  onTap: _resetFilters,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpace.xs),
                    child: Icon(
                      Icons.restart_alt_rounded,
                      size: 20,
                      color: context.palette.textSecondary,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ 下拉面板

  Future<void> _openCollegeMenu() async {
    setState(() => _openMenu = 'college');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _collegePillKey,
      items: <FilterOption>[
        for (final c in <String>['全部学院', ..._colleges])
          FilterOption(value: c, label: c, selected: c == _selectedCollege),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedCollege = picked);
    if (_searched) _searchSchoolCourses();
  }

  Future<void> _openLevelMenu() async {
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
    setState(() => _openMenu = 'week');
    const allWeeks = 20;
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _weekPillKey,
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

  /// 检索结果一行：和「空教室」的检索统计同一个版式
  Widget _buildSearchSummary(int count) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: RichText(
        text: TextSpan(
          style: TextStyle(fontSize: AppType.footnote, color: p.textSecondary),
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
    );
  }

  Widget _buildInitialGuide() {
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
                  '• 数据实时同步自上海理工大学轻应用排课库。',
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
          Text(
            '快捷热门检索',
            style: TextStyle(
              fontSize: AppType.body,
              fontWeight: FontWeight.bold,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpace.snug),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: tags.map((t) {
              // 快捷检索：外观走 AppChoiceChip（未选中态），和全站 chip 一致
              return AppChoiceChip(
                label: t,
                selected: false,
                dense: true,
                pill: true,
                onTap: () {
                  if (t.contains('学院') || t.contains('部')) {
                    setState(() => _selectedCollege = t);
                    _searchController.clear();
                  } else {
                    _searchController.text = t;
                  }
                  _searchSchoolCourses();
                },
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}
