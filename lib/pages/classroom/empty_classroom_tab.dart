import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/async_controller.dart';
import '../../data/calendar/calendar_service.dart';
import '../../data/jwc/classroom_api.dart';
import '../../data/jwc/classroom_data.dart';
import '../../widgets/app_choice_chip.dart';
import '../../widgets/filter_panel.dart';
import '../../widgets/app_search_field.dart';
import '../../widgets/async_state.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_scroll_list.dart';
import 'widgets/classroom_card.dart';

/// 空教室检索 Tab 页面
class EmptyClassroomTab extends StatefulWidget {
  const EmptyClassroomTab({super.key, this.api});
  final ClassroomApi? api;

  @override
  State<EmptyClassroomTab> createState() => _EmptyClassroomTabState();
}

class _EmptyClassroomTabState extends State<EmptyClassroomTab> {
  String _selectedBuilding = '全部教学楼';
  int _selectedWeek = 1;
  int _selectedDay = 1; // 1-7
  int _selectedSectionIndex = defaultSectionOptions.length - 1; // 默认「全部节次」
  bool _onlyFree = true;

  /// 当前展开的下拉（'building' / 'section' / 'day' / 'week'）：箭头翻转用
  String? _openMenu;
  String _classroomKeyword = '';

  /// 教室数据（切筛选/切日期用 `preempt` 顶掉在途请求）
  final AsyncController<List<ClassroomInfo>> _rooms =
      AsyncController<List<ClassroomInfo>>(fallbackError: '教室数据加载失败');

  List<ClassroomInfo> get _allRooms => _rooms.data ?? const <ClassroomInfo>[];

  bool get _loading => _rooms.loading;

  String? get _error => _rooms.error;

  final TextEditingController _searchController = TextEditingController();
  var _authIdentity = JwglAuth.instance.client;

  /// 各筛选下拉的锚点（`showFilterPanel` 靠它算位置）
  final GlobalKey _buildingPillKey = GlobalKey();
  final GlobalKey _sectionPillKey = GlobalKey();
  final GlobalKey _dayPillKey = GlobalKey();
  final GlobalKey _weekPillKey = GlobalKey();

  /// 「全部节次」在 `defaultSectionOptions` 里的下标（默认就是它）
  static final int _allSectionsIndex = defaultSectionOptions.length - 1;

  /// 当前教学周（筛选是不是"偏离默认值"要拿它比）
  int get _currentWeek =>
      (CalendarService.instance.currentWeek ?? 1).clamp(1, 20);

  void _authChanged() {
    final client = JwglAuth.instance.client;
    if (identical(client, _authIdentity)) return;
    _authIdentity = client;
    if (mounted) _loadClassrooms();
  }

  static const List<({String name, int day})> _days =
      <({String name, int day})>[
        (name: '周一', day: 1),
        (name: '周二', day: 2),
        (name: '周三', day: 3),
        (name: '周四', day: 4),
        (name: '周五', day: 5),
        (name: '周六', day: 6),
        (name: '周日', day: 7),
      ];

  @override
  void initState() {
    super.initState();
    JwglAuth.instance.addListener(_authChanged);
    _initDefaults();
    _loadClassrooms();
  }

  @override
  void dispose() {
    JwglAuth.instance.removeListener(_authChanged);
    _searchController.dispose();
    _rooms.dispose();
    super.dispose();
  }

  void _initDefaults() {
    final now = DateTime.now();
    _selectedWeek = _currentWeek;
    _selectedDay = now.weekday;
    // 默认「全部节次」：按当前钟点猜一个节次看着聪明，实际经常猜错——
    // 用户要的是"现在/今天哪间教室空着"，先给全部再让他自己收窄。
    _selectedSectionIndex = _allSectionsIndex;
  }

  Future<void> _loadClassrooms({bool forceRefresh = false}) async {
    final client = JwglAuth.instance.client;
    await _rooms.run(
      () async {
        if (client == null && widget.api == null) {
          // 没登录、也没注入 api：用本地教室表占位（离线也能看楼层房号）
          return _localRooms();
        }
        final api = widget.api ?? ClassroomApi(client!);
        final opt = defaultSectionOptions[_selectedSectionIndex];
        final termId = CalendarService.instance.termId;
        var xn = '';
        var xq = '';
        if (termId.contains('-')) {
          final lastIdx = termId.lastIndexOf('-');
          xn = termId.substring(0, lastIdx);
          xq = termId.substring(lastIdx + 1);
        }
        return api.queryClassrooms(
          building: _selectedBuilding,
          week: _selectedWeek,
          dayOfWeek: _selectedDay,
          sectionRange: opt.range,
          queryJc: opt.queryJc,
          xn: xn,
          xq: xq,
          forceRefresh: forceRefresh,
        );
      },
      // 切楼栋/节次/星期/周次都是"用户改了参数"：后来的请求必须顶掉在途的那个，
      // 否则第二次点击会被 loading 吃掉、界面停在上一个筛选的结果上
      preempt: true,
      // 换了账号，旧账号的教室数据不能落进来
      stillValid: () => identical(client, JwglAuth.instance.client),
    );
  }

  List<ClassroomInfo> _localRooms() {
    final rooms = <ClassroomInfo>[];
    final targetBuildings = _selectedBuilding == '全部教学楼'
        ? knownClassroomsByBuilding.keys
        : <String>[_selectedBuilding];
    for (final b in targetBuildings) {
      for (final r in knownClassroomsByBuilding[b] ?? const <String>[]) {
        rooms.add(ClassroomInfo(name: r, building: b, isFree: null));
      }
    }
    return rooms;
  }

  List<ClassroomInfo> get _filteredClassrooms {
    return _allRooms.where((room) {
      if (_onlyFree && room.isKnown && !room.isFree) return false;
      if (_classroomKeyword.isNotEmpty) {
        final kw = _classroomKeyword.toLowerCase();
        final matchName = room.name.toLowerCase().contains(kw);
        final matchCourse = room.occupiedCourse.toLowerCase().contains(kw);
        final matchTeacher = room.occupiedTeacher.toLowerCase().contains(kw);
        if (!matchName && !matchCourse && !matchTeacher) return false;
      }
      return true;
    }).toList();
  }

  String get _displayBuilding {
    if (_selectedBuilding == '全部教学楼') return '全部楼栋';
    return _selectedBuilding
        .replaceAll('第一教学楼', '一教')
        .replaceAll('第三教学楼', '三教')
        .replaceAll('第四教学楼', '四教');
  }

  String get _displaySection {
    final opt = defaultSectionOptions[_selectedSectionIndex];
    return opt.label;
  }

  /// 卡片上「{时段}空闲」里的那个时段名：
  /// 全部节次 → 「全天」，其余 → 「第1-2节」（取选项标签的第一段）。
  String get _slotLabel {
    final opt = defaultSectionOptions[_selectedSectionIndex];
    if (_selectedSectionIndex == _allSectionsIndex) return '全天';
    return '第${opt.label.split(' ').first}';
  }

  bool get _isDateFiltered {
    final now = DateTime.now();
    final currentWeek = CalendarService.instance.currentWeek ?? 1;
    return _selectedWeek != currentWeek || _selectedDay != now.weekday;
  }

  /// 是否有任意一个筛选偏离默认值（决定要不要显示"已选条件 + 重置"）
  bool get _hasActiveFilters =>
      _selectedBuilding != '全部教学楼' ||
      _selectedSectionIndex != _allSectionsIndex ||
      _isDateFiltered;

  void _resetFilters() {
    final now = DateTime.now();
    setState(() {
      _selectedBuilding = '全部教学楼';
      _selectedSectionIndex = _allSectionsIndex;
      _selectedWeek = (CalendarService.instance.currentWeek ?? 1).clamp(1, 20);
      _selectedDay = now.weekday;
    });
    _loadClassrooms();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _rooms,
      builder: (context, _) {
        final filtered = _filteredClassrooms;
        final total = _allRooms.length;
        final freeCount = _allRooms.where((r) => r.isFree).length;

        return AppRefreshView(
          onRefresh: () => _loadClassrooms(forceRefresh: true),
          // 全站那一个滚动壳的 sliver 版：手机端也有滑条，皮肤走 AppScrollbar
          child: AppScrollView(
            slivers: <Widget>[
              SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _buildFilterHeader(),
                    _buildSummary(total, freeCount),
                  ],
                ),
              ),
              if (_loading)
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: AsyncStateView(loading: true)),
                )
              else if (_error != null)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AsyncStateView(
                      error: _error,
                      onRetry: () => _loadClassrooms(forceRefresh: true),
                    ),
                  ),
                )
              else if (filtered.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: AsyncStateView(
                      emptyText: '没有找到匹配的教室',
                      emptyIcon: Icons.inbox_outlined,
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
                      (ctx, i) => ClassroomCard(
                        room: filtered[i],
                        slotLabel: _slotLabel,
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

  /// 筛选头：搜索 + 隐藏占用 + **2×2 下拉**（楼栋 / 节次 / 星期 / 周次）。
  ///
  /// 和「全校课表」同构：一行两个，每个半屏宽，长楼栋名也放得下。
  /// 这里不再有"已选条件 + 重置"那一整行——下拉里就写着当前值，重置放在
  /// 下面「检索统计」那一行的右端，有筛选时才出现。
  Widget _buildFilterHeader() {
    return Padding(
      // 不再用通栏白底：和空间预约页一样铺在页面底色上，
      // 搜索框/筛选 chip 自己带白底 + 细边。
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: AppSearchField(
                  controller: _searchController,
                  hintText: '搜索教室名或占用课程',
                  onChanged: (value) =>
                      setState(() => _classroomKeyword = value.trim()),
                ),
              ),
              const SizedBox(width: AppSpace.snug),
              // 开关型 chip：打开就是"绿灯"，所以走 success 语气
              AppChoiceChip(
                label: '隐藏占用',
                icon: _onlyFree
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked,
                selected: _onlyFree,
                tone: AppChoiceTone.success,
                radius: AppRadius.md,
                minHeight: 40,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.snug),
                onTap: () => setState(() => _onlyFree = !_onlyFree),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.snug),
          Row(
            children: <Widget>[
              AppFilterPill(
                key: _buildingPillKey,
                icon: Icons.apartment_outlined,
                label: _displayBuilding,
                isFiltered: _selectedBuilding != '全部教学楼',
                open: _openMenu == 'building',
                onTap: _openBuildingMenu,
              ),
              const SizedBox(width: AppSpace.sm),
              AppFilterPill(
                key: _sectionPillKey,
                icon: Icons.access_time_outlined,
                label: _displaySection,
                isFiltered: _selectedSectionIndex != _allSectionsIndex,
                open: _openMenu == 'section',
                onTap: _openSectionMenu,
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          Row(
            children: <Widget>[
              AppFilterPill(
                key: _dayPillKey,
                icon: Icons.calendar_today_outlined,
                label: _days[_selectedDay - 1].name,
                isFiltered: _selectedDay != DateTime.now().weekday,
                open: _openMenu == 'day',
                onTap: _openDayMenu,
              ),
              const SizedBox(width: AppSpace.sm),
              AppFilterPill(
                key: _weekPillKey,
                icon: Icons.date_range_outlined,
                label: '第$_selectedWeek周',
                isFiltered: _selectedWeek != _currentWeek,
                open: _openMenu == 'week',
                onTap: _openWeekMenu,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------ 下拉面板
  //
  // 全部走 `showFilterPanel`（首页「学院/类型」、空间预约同一套锚点面板），
  // 不再自绘 `showAppSheet` + 标题 + 关闭按钮那种旧弹层。

  Future<void> _openBuildingMenu() async {
    setState(() => _openMenu = 'building');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _buildingPillKey,
      items: <FilterOption>[
        for (final b in <String>['全部教学楼', ...knownClassroomsByBuilding.keys])
          FilterOption(
            value: b,
            // 只写楼名：间数挂在后面会让「第一教学楼」这类名字被截掉，
            // 而选楼这一步本来也不靠间数做决定
            label: b,
            selected: b == _selectedBuilding,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedBuilding = picked);
    _loadClassrooms();
  }

  Future<void> _openSectionMenu() async {
    setState(() => _openMenu = 'section');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _sectionPillKey,
      minWidth: 200,
      items: <FilterOption>[
        for (var i = 0; i < defaultSectionOptions.length; i++)
          FilterOption(
            value: '$i',
            // 「1-2节 (08:00-09:25)」一行塞不下，末尾会被省略号吃掉；
            // 拆成主标题 + 小字副标题，时间单独缩小显示
            label: _sectionTitle(i),
            secondary: _sectionTime(i),
            selected: i == _selectedSectionIndex,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedSectionIndex = int.parse(picked));
    _loadClassrooms();
  }

  /// 节次主标题：「第1-2节」/「全部节次」
  static String _sectionTitle(int index) {
    if (index == _allSectionsIndex) return '全部节次';
    final label = defaultSectionOptions[index].label; // 1-2节 (08:00-09:25)
    return '第${label.split(' ').first}';
  }

  /// 节次时间副标题：「08:00-09:25」；全部节次没有
  static String? _sectionTime(int index) {
    if (index == _allSectionsIndex) return null;
    final label = defaultSectionOptions[index].label;
    final start = label.indexOf('(');
    final end = label.indexOf(')');
    if (start < 0 || end <= start) return null;
    return label.substring(start + 1, end);
  }

  Future<void> _openDayMenu() async {
    setState(() => _openMenu = 'day');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _dayPillKey,
      items: <FilterOption>[
        for (final d in _days)
          FilterOption(
            value: '${d.day}',
            label: d.name,
            selected: d.day == _selectedDay,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedDay = int.parse(picked));
    _loadClassrooms();
  }

  Future<void> _openWeekMenu() async {
    setState(() => _openMenu = 'week');
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _weekPillKey,
      items: <FilterOption>[
        for (var w = 1; w <= 20; w++)
          FilterOption(
            value: '$w',
            label: w == _currentWeek ? '第$w周（本周）' : '第$w周',
            selected: w == _selectedWeek,
          ),
      ],
    );
    if (!mounted) return;
    setState(() => _openMenu = null);
    if (picked == null) return;
    setState(() => _selectedWeek = int.parse(picked));
    _loadClassrooms();
  }

  /// 检索统计 + （有筛选时）行尾的「重置筛选」。
  ///
  /// 重置原来自己占一整行（左边一排可删标签、右边按钮），把列表往下顶；
  /// 现在挂在统计行右端，只在真的有筛选时出现。
  Widget _buildSummary(int total, int freeCount) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 12, 4),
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
                  const TextSpan(text: '检索统计：'),
                  TextSpan(
                    text: '$freeCount ',
                    style: TextStyle(
                      color: p.successText,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const TextSpan(text: '间空闲 / 共 '),
                  TextSpan(
                    text: '$total ',
                    style: TextStyle(
                      color: p.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const TextSpan(text: '间教室'),
                ],
              ),
            ),
          ),
          if (_hasActiveFilters)
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.tight),
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: p.usstRedText,
              ),
              onPressed: _resetFilters,
              child: const Text(
                '重置筛选',
                style: TextStyle(fontSize: AppType.footnote),
              ),
            ),
        ],
      ),
    );
  }
}
