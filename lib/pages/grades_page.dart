import 'package:flutter/material.dart';

import 'dart:async';

import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/cas_client.dart';
import '../data/date_format.dart';
import '../data/jwc/grade_api.dart';
import '../data/jwc/grade_repository.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_toast.dart';
import '../widgets/async_state.dart';
import '../widgets/filter_panel.dart';

/// 成绩总览：按学期筛选、绩点配色、平时/期末分项。
class GradesPage extends StatefulWidget {
  const GradesPage({super.key});

  @override
  State<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends State<GradesPage> {
  GradeSnapshot? _snapshot;
  bool _loading = false;
  int _generation = 0;

  /// 失败原因。之前没有这个字段，请求失败会和「还没有成绩数据」长得一模一样。
  String? _error;

  /// null = 全部学期。
  String? _term;

  /// 学期面板打开时的 overlay 条目（页面销毁要清掉，否则会残留）
  OverlayEntry? _panelEntry;
  final GlobalKey _termPillKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    final panel = _panelEntry;
    if (panel != null && panel.mounted) panel.remove();
    _panelEntry = null;
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final cached = await GradeRepository.loadCache();
    if (!mounted) {
      return;
    }
    setState(() => _snapshot = cached);

    final auth = JwglAuth.instance;
    if (!auth.isLoggedIn) {
      await auth.restore();
      if (!mounted) {
        return;
      }
      setState(() {});
    }
    if (auth.isLoggedIn) {
      await _refresh(silent: true);
    }
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) {
      return;
    }
    final auth = JwglAuth.instance;
    final generation = ++_generation;
    final username = auth.studentId;
    bool current() =>
        mounted && generation == _generation && auth.studentId == username;
    if (!auth.isLoggedIn) {
      if (!silent) {
        _toast('请先登录教务系统');
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ok = await auth.ensureSession();
      if (!current()) return;
      if (!ok) {
        if (mounted) {
          const message = '登录已过期，请回「我的」重新登录';
          setState(() => _error = message);
          if (!silent) {
            _toast(message);
          }
        }
        return;
      }
      final client = auth.client!;
      final snapshot = await GradeRepository.refresh(client);
      if (!current()) {
        return;
      }
      setState(() {
        _snapshot = snapshot;
        _error = null;
        if (_term != null && !snapshot.terms.contains(_term)) {
          _term = null;
        }
      });
      unawaited(_loadDetails(client, snapshot, generation));
    } catch (_) {
      if (current()) {
        // 静默刷新失败也要留下错误状态，否则界面会显示成「还没有成绩数据」
        const message = '成绩更新失败，请稍后重试';
        setState(() => _error = message);
        if (!silent) {
          _toast(message);
        }
      }
    } finally {
      if (current()) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _loadDetails(
    CasClient client,
    GradeSnapshot snapshot,
    int generation,
  ) async {
    try {
      final enriched = await GradeRepository.enrich(client, snapshot);
      if (mounted &&
          generation == _generation &&
          identical(JwglAuth.instance.client, client) &&
          identical(_snapshot, snapshot)) {
        setState(() => _snapshot = enriched);
      }
    } catch (e) {
      debugPrint('[grades] 分项稍后加载，总评仍可用: $e');
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('成绩总览')),
      body: snapshot == null ? _empty() : _content(snapshot),
    );
  }

  Widget _content(GradeSnapshot snapshot) {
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
      child: ListView(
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
            '更新于 ${_formatTime(snapshot.updatedAt)}',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppType.caption1,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// 学期选择条：和首页的筛选条同一套锚点面板，不再是 Material 的
  /// `DropdownButton`（那个会整行变色、弹出的是系统菜单，跟其它页面不是一个语言）。
  Widget _termSelector(GradeSnapshot snapshot) {
    final selected = _term;
    final label = selected ?? '全部学期';
    final active = selected != null;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: _termPillKey,
        onTap: () => _openTermMenu(snapshot),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.md,
          ),
          child: Row(
            children: <Widget>[
              const Icon(
                Icons.filter_list,
                size: 18,
                color: AppColors.textSecondary,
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
                    color: active
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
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
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              const Icon(
                Icons.keyboard_arrow_down,
                size: 20,
                color: AppColors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openTermMenu(GradeSnapshot snapshot) async {
    final picked = await showFilterPanel(
      context: context,
      anchorKey: _termPillKey,
      // 一屏只看四行：全部学期 + 最近三个学期，再多就滚动（右侧常显滑条）
      maxRows: 4,
      items: <FilterOption>[
        FilterOption(value: '', label: '全部学期（总绩点）', selected: _term == null),
        for (final term in snapshot.terms)
          FilterOption(value: term, label: term, selected: _term == term),
      ],
      onEntryCreated: (entry) => _panelEntry = entry,
    );
    if (picked == null || !mounted) return;
    setState(() => _term = picked.isEmpty ? null : picked);
  }

  Widget _summaryCard(GradeSummary summary, {required String label}) {
    final gpa = summary.weightedGpa;
    final tier = AppGrade.tier(gpa);
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        AppSpace.lg,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                label,
                style: const TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              const Spacer(),
              Text(
                '${summary.courseCount} 门课 · ${summary.totalCredits.toStringAsFixed(1)} 学分',
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  color: AppColors.textSecondary,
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
                            height: 1,
                            fontWeight: FontWeight.w700,
                            color: tier.color,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.xs),
                    const Text(
                      '加权绩点',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: AppColors.textSecondary,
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
                    style: const TextStyle(
                      fontSize: AppType.title2,
                      height: 1,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  const Text(
                    '加权平均分',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: AppColors.textSecondary,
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
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
        AppSpace.sm,
      ),
      child: Row(
        children: <Widget>[
          Text(term, style: AppText.cardTitleStrong),
          const SizedBox(width: AppSpace.sm),
          Text(
            '$count 门',
            style: const TextStyle(
              fontSize: AppType.caption1,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _gradeCard(Grade grade) {
    final gpa = grade.gradePoint;
    final tier = AppGrade.tier(gpa);
    final breakdown = <Widget>[
      for (final detail in grade.details.take(3))
        if (detail.name != '总评' && detail.score.isNotEmpty)
          _chip(
            '${detail.name} ${detail.score}'
            '${detail.ratio.isEmpty ? '' : '（${detail.ratio}）'}',
            AppColors.textSecondary,
          ),
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(grade.name, style: AppText.itemTitle),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '${grade.credit == null ? '' : '${grade.credit} 学分'}'
                  '${grade.courseKind.isEmpty ? '' : ' · ${grade.courseKind}'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.textSecondary,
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
                style: const TextStyle(
                  fontSize: AppType.title3,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpace.xxs),
              // 不再挂档位标签，只留「绩点数字 + 档位色」
              Text(
                gpa == null ? '绩点 --' : '绩点 ${gpa.toStringAsFixed(2)}',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  fontWeight: FontWeight.w700,
                  color: tier.color,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _chip(String text, Color color) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.sm,
      vertical: AppSpace.xxs,
    ),
    decoration: BoxDecoration(
      color: AppColors.surfaceMuted,
      borderRadius: BorderRadius.circular(AppRadius.xs),
    ),
    child: Text(
      text,
      style: TextStyle(fontSize: AppType.caption2, color: color),
    ),
  );

  Widget _empty() => AppRefreshView(
    onRefresh: () => _refresh(),
    child: ListView(
      physics: kAppListPhysics,
      children: <Widget>[
        SizedBox(height: MediaQuery.sizeOf(context).height * 0.18),
        AsyncStateView(
          loading: _loading,
          error: _error,
          emptyText: JwglAuth.instance.isLoggedIn
              ? '还没有成绩数据，下拉刷新试试'
              : '登录后自动同步成绩',
          onRetry: () => _refresh(),
        ),
      ],
    ),
  );

  String _formatTime(DateTime time) => DateFmt.mdHm(time);
}
