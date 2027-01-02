import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import 'dart:async';

import '../app_theme.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/jwgl_session_runner.dart';
import '../data/auth/cas_client.dart';
import '../data/date_format.dart';
import '../data/jwc/grade_api.dart';
import '../data/jwc/grade_repository.dart';
import '../widgets/app_chevron.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/async_state.dart';
import '../widgets/filter_panel.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_scroll_list.dart';

/// 成绩总览：按学期筛选、绩点配色、平时/期末分项。
class GradesPage extends StatefulWidget {
  const GradesPage({super.key, this.auth});

  final JwglAuth? auth;

  @override
  State<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends State<GradesPage> {
  JwglAuth get _auth => widget.auth ?? JwglAuth.instance;

  /// 数据 / loading / error + 去重 + 代次守卫；页面只管 `_term` 这种视图状态
  final AsyncController<GradeSnapshot> _grades = AsyncController<GradeSnapshot>(
    fallbackError: '成绩更新失败，请稍后重试',
  );

  /// null = 全部学期。
  String? _term;
  bool _termMenuOpen = false;

  final GlobalKey _termPillKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _grades.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final ok = await JwglSessionRunner.bootstrap(
      _grades,
      loadCache: GradeRepository.loadCache,
      fetch: GradeRepository.refresh,
      isMounted: () => mounted,
      auth: _auth,
      // 登录态决定空态文案（「登录后自动同步成绩」），不在 controller 里
      onAuthRestored: () => setState(() {}),
      expiredMessage: AuthGate.jwgl.expiredMessage,
    );
    if (!ok || !mounted) return;
    _onSnapshotLoaded();
  }

  Future<void> _refresh({bool silent = false}) async {
    final ok = await JwglSessionRunner.refresh(
      _grades,
      fetch: GradeRepository.refresh,
      silent: silent,
      auth: _auth,
      onUnauthenticated: _toast,
      // 静默刷新失败只落 error（界面不会显示成「还没有成绩数据」），不打扰用户
      onFailure: _toast,
      unauthenticatedMessage: AuthGate.jwgl.message,
      expiredMessage: AuthGate.jwgl.expiredMessage,
    );
    if (!ok || !mounted) return;
    _onSnapshotLoaded();
  }

  void _onSnapshotLoaded() {
    final snapshot = _grades.data;
    if (snapshot == null) return;
    // 换了一批数据后，之前选中的学期可能不存在了
    if (_term != null && !snapshot.terms.contains(_term)) {
      setState(() => _term = null);
    }
    final client = _auth.client;
    if (client != null) {
      unawaited(_loadDetails(client, snapshot));
    }
  }

  /// 总评先出来，分项（平时/期末）随后补上。
  Future<void> _loadDetails(CasClient client, GradeSnapshot snapshot) async {
    try {
      final enriched = await GradeRepository.enrich(client, snapshot);
      if (!mounted || !identical(_auth.client, client)) return;
      // 只在这个 snapshot 还是当前数据时替换：中途可能已经刷新过一轮
      _grades.update(
        (current) => identical(current, snapshot) ? enriched : current,
      );
    } catch (e) {
      debugPrint('[grades] 分项稍后加载，总评仍可用: $e');
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('成绩总览')),
      body: ListenableBuilder(
        listenable: _grades,
        builder: (context, _) {
          final snapshot = _grades.data;
          return snapshot == null ? _empty() : _content(snapshot);
        },
      ),
    );
  }

  Widget _content(GradeSnapshot snapshot) {
    final p = context.palette;
    final summary = snapshot.summaryForTerm(_term);
    final grades = _term == null
        ? snapshot.grades
        : snapshot.gradesInTerm(_term!);
    final grouped = <String, List<Grade>>{};
    for (final g in grades) {
      final key = g.termLabel.isEmpty ? '未知学期' : g.termLabel;
      grouped.putIfAbsent(key, () => <Grade>[]).add(g);
    }
    final terms = grouped.keys.toList()..sort((a, b) => b.compareTo(a));

    return AppRefreshView(
      onRefresh: () => _refresh(),
      child: AppScrollList.children(
        maxContentWidth: AppContentWidth.standard,
        scrollToTop: true,
        physics: kAppListPhysics,
        padding: const EdgeInsets.fromLTRB(
          AppSpace.pageH,
          AppSpace.md,
          AppSpace.pageH,
          AppSpace.xxl,
        ),
        children: <Widget>[
          _termSelector(snapshot),
          const SizedBox(height: AppSpace.md),
          _summaryCard(summary, label: _term ?? '全部学期'),
          const SizedBox(height: AppSpace.sm),
          for (final term in terms) ...<Widget>[
            _sectionHeader(term, grouped[term]!.length),
            for (final grade in grouped[term]!) _gradeCard(grade),
            const SizedBox(height: AppSpace.xs),
          ],
          const SizedBox(height: AppSpace.sm),
          Text(
            '更新于 ${DateFmt.mdHm(snapshot.updatedAt)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// 学期选择条：和首页的筛选条同一套锚点面板，不再是 Material 的
  /// `DropdownButton`（那个会整行变色、弹出的是系统菜单，跟其它页面不是一个语言）。
  Widget _termSelector(GradeSnapshot snapshot) {
    final p = context.palette;
    final selected = _term;
    final label = selected ?? '全部学期';
    final active = selected != null;
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(AppRadius.card),
      clipBehavior: Clip.antiAlias,
      child: AppPressable(
        key: _termPillKey,
        onTap: () => _openTermMenu(snapshot),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: <Widget>[
              Icon(
                PhosphorIconsRegular.funnel,
                size: 18,
                color: p.textSecondary,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                    color: active ? p.textPrimary : p.textSecondary,
                  ),
                ),
              ),
              if (active)
                Padding(
                  padding: const EdgeInsets.only(right: AppSpace.sm),
                  child: Text(
                    '总计',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ),
              AppChevronFlip(
                open: _termMenuOpen,
                size: 20,
                color: p.textSecondary,
                icon: PhosphorIconsRegular.caretDown,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTermMenu(GradeSnapshot snapshot) async {
    if (_termMenuOpen) return;
    setState(() => _termMenuOpen = true);
    try {
      final picked = await showFilterPanel(
        context: context,
        anchorKey: _termPillKey,
        // 一屏只看四行：全部学期 + 最近三个学期，再多就滚动（右侧常显滑条）
        items: <FilterOption>[
          FilterOption(value: '', label: '全部学期（总绩点）', selected: _term == null),
          for (final term in snapshot.terms)
            FilterOption(value: term, label: term, selected: _term == term),
        ],
      );
      if (picked == null || !mounted) return;
      setState(() => _term = picked.isEmpty ? null : picked);
    } finally {
      if (mounted) setState(() => _termMenuOpen = false);
    }
  }

  Widget _summaryCard(GradeSummary summary, {required String label}) {
    final p = context.palette;
    final brightness = Theme.of(context).brightness;
    final gpa = summary.weightedGpa;
    final tier = AppGrade.tier(gpa);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        AppSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${summary.courseCount} 门课 · ${summary.totalCredits.toStringAsFixed(1)} 学分',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              // 主指标：加权绩点。数字直接吃档位色，旁边挂一个档位 pill，
              // 不用去猜 3.42 到底是好还是一般。
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text(
                          gpa?.toStringAsFixed(2) ?? '--',
                          style: TextStyle(
                            fontSize: AppType.title1,
                            height: AppType.lineSingle,
                            fontWeight: FontWeight.w700,
                            fontFeatures: AppType.numeric,
                            color: tier.colorFor(brightness),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      '加权绩点',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              // 次指标：平均分。字号低一级、颜色中性，不再和绩点抢焦点
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    summary.weightedAverage?.toStringAsFixed(1) ?? '--',
                    style: TextStyle(
                      fontSize: AppType.title2,
                      height: AppType.lineSingle,
                      fontWeight: FontWeight.w600,
                      fontFeatures: AppType.numeric,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '加权平均分',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String term, int count) {
    final p = context.palette;
    return AppSectionTitle(
      term,
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
        AppSpace.sm,
      ),
      trailing: Text(
        '$count 门',
        style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
      ),
    );
  }

  Widget _gradeCard(Grade grade) {
    final p = context.palette;
    final brightness = Theme.of(context).brightness;
    final gpa = grade.gradePoint;
    final tier = AppGrade.tier(gpa);
    final breakdown = <Widget>[
      for (final detail in grade.details.take(3))
        if (detail.name != '总评' && detail.score.isNotEmpty)
          AppTag(
            '${detail.name} ${detail.score}'
            '${detail.ratio.isEmpty ? '' : '（${detail.ratio}）'}',
            color: p.textSecondary,
          ),
    ];

    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  grade.name,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '${grade.credit == null ? '' : '${grade.credit} 学分'}'
                  '${grade.courseKind.isEmpty ? '' : ' · ${grade.courseKind}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
                if (breakdown.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpace.sm),
                  Wrap(
                    spacing: AppRadius.xs,
                    runSpacing: AppSpace.xs,
                    children: breakdown,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                grade.scoreText.isEmpty ? '--' : grade.scoreText,
                style: TextStyle(
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppType.numeric,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              // 不再挂档位标签，只留「绩点数字 + 档位色」
              Text(
                gpa == null ? '绩点 --' : '绩点 ${gpa.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppType.numeric,
                  color: tier.colorFor(brightness),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _empty() => AppRefreshView(
    onRefresh: () => _refresh(),
    child: AppScrollList.children(
      maxContentWidth: AppContentWidth.standard,
      physics: kAppListPhysics,
      // 空态原来没有内边距（整页居中），套壳只为滑条，别给它加内缩
      padding: EdgeInsets.zero,
      children: <Widget>[
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
        AsyncStateView(
          loading: _grades.loading,
          error: _grades.error,
          emptyText: _auth.isLoggedIn ? '还没有成绩数据，下拉刷新试试' : '登录后自动同步成绩',
          onRetry: () => _refresh(),
        ),
      ],
    ),
  );
}
