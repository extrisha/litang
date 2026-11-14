import 'package:flutter/material.dart';

import '../widgets/app_motion.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_spinner.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/date_format.dart';
import '../data/jwc/academic_api.dart';
import '../data/jwc/academic_repository.dart';
import '../data/jwc/course_repository.dart';
import '../widgets/async_state.dart';
import 'training_plan_page.dart';

/// 学业情况：专业培养计划与学分要求完成情况。
class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key});

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> {
  AcademicProgress? _progress;
  bool _loading = false;

  /// 失败原因。之前没有这个字段，请求失败会和「还没有数据」长得一模一样。
  String? _error;
  final Map<String, List<AcademicCourse>> _courses =
      <String, List<AcademicCourse>>{};
  final Set<String> _expanded = <String>{};
  final Set<String> _courseLoading = <String>{};
  final Set<String> _courseError = <String>{};

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final cached = await AcademicRepository.loadCache();
    if (!mounted) {
      return;
    }
    setState(() => _progress = cached);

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
      final progress = await AcademicRepository.refresh(auth.client!);
      if (!mounted) {
        return;
      }
      setState(() {
        _progress = progress;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        // 静默刷新失败也要留下错误状态，否则界面会显示成「还没有数据」
        const message = '学业情况更新失败，请稍后重试';
        setState(() => _error = message);
        if (!silent) {
          _toast(message);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    return Scaffold(
      backgroundColor: AppColors.bg,
      // 刷新统一走页面下拉：AppBar 上不再挂刷新按钮和它旁边那个转圈
      appBar: AppBar(title: const Text('学业情况')),
      body: AppRefreshView(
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
            _planCard(),
            const SizedBox(height: AppSpace.md),
            if (progress == null)
              _error != null || _loading
                  ? AsyncStateView(
                      loading: _loading,
                      error: _error,
                      onRetry: () => _refresh(),
                      compact: true,
                    )
                  : _hintCard(
                      JwglAuth.instance.isLoggedIn
                          ? '还没有数据，下拉刷新试试'
                          : '登录后自动同步学业情况',
                    )
            else ...<Widget>[
              _overallCard(progress),
              const SizedBox(height: AppSpace.md),
              const Padding(
                padding: EdgeInsets.only(
                  left: AppSpace.xs,
                  bottom: AppSpace.sm,
                ),
                child: Text('按培养方案分类', style: AppText.cardTitleStrong),
              ),
              for (final category in progress.categories)
                _categoryCard(category),
              const SizedBox(height: AppSpace.sm),
              Text(
                '更新于 ${_formatTime(progress.updatedAt)}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _planCard() {
    return Container(
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Row(
        children: <Widget>[
          const CircleAvatar(
            radius: 22,
            backgroundColor: AppColors.redTint,
            child: Icon(Icons.description_outlined, color: AppColors.usstRed),
          ),
          const SizedBox(width: AppSpace.lg),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('查看培养计划', style: AppText.cardTitleStrong),
              ],
            ),
          ),
          TextButton(onPressed: _openPlan, child: const Text('查看')),
        ],
      ),
    );
  }

  Future<void> _openPlan() async {
    final snapshot = await CourseRepository.loadCache();
    if (!mounted) return;
    final major = snapshot?.majorName.trim() ?? '';
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => TrainingPlanPage(
          major: major.isNotEmpty ? major : _progress?.majorName ?? '',
        ),
      ),
    );
  }

  Widget _overallCard(AcademicProgress progress) {
    final percent = (progress.progress * 100).toStringAsFixed(1);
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
              Expanded(
                child: Text(
                  progress.majorName.isEmpty ? '培养方案' : progress.majorName,
                  style: AppText.cardTitleStrong,
                ),
              ),
              Text(
                '$percent%',
                style: const TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w700,
                  color: AppColors.usstRed,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.micro),
            child: LinearProgressIndicator(
              value: progress.progress,
              minHeight: 8,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: AlwaysStoppedAnimation<Color>(
                progress.allSatisfied ? AppColors.success : AppColors.usstRed,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.md),
          Row(
            children: <Widget>[
              _stat('已修学分', progress.earned.toStringAsFixed(1)),
              _stat('要求学分', progress.required.toStringAsFixed(1)),
              // 学分比例之外再给一个"分类达标"，否则会出现
              // 「100% 但培养方案没完成」的误读
              _stat(
                '分类达标',
                '${progress.satisfiedCategories} / ${progress.categories.length}',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          value,
          style: const TextStyle(
            fontSize: AppType.title3,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSpace.xxs),
        Text(
          label,
          style: const TextStyle(
            fontSize: AppType.caption1,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    ),
  );

  Future<void> _toggleCategory(CreditCategory category) async {
    if (category.id.isEmpty) {
      return;
    }
    if (_expanded.contains(category.id)) {
      setState(() => _expanded.remove(category.id));
      return;
    }
    setState(() => _expanded.add(category.id));
    if (_courses.containsKey(category.id) ||
        _courseLoading.contains(category.id)) {
      return;
    }
    final auth = JwglAuth.instance;
    final client = auth.client;
    final xh = auth.studentId ?? '';
    if (client == null || xh.isEmpty) {
      setState(() => _courseError.add(category.id));
      return;
    }
    setState(() {
      _courseLoading.add(category.id);
      _courseError.remove(category.id);
    });
    try {
      final list = await AcademicApi(client).fetchCourses(category.id, xh);
      if (!mounted) {
        return;
      }
      setState(() => _courses[category.id] = list);
    } catch (_) {
      if (mounted) {
        setState(() => _courseError.add(category.id));
      }
    } finally {
      if (mounted) {
        setState(() => _courseLoading.remove(category.id));
      }
    }
  }

  Widget _courseRow(AcademicCourse course, {required int depth}) {
    final color = switch (course.status) {
      'passed' => AppColors.success,
      'inProgress' => AppColors.usstRed,
      'failed' => AppColors.danger,
      _ => AppColors.textSecondary,
    };
    final detail = <String>[
      if (course.term.isNotEmpty) course.term,
      if (course.score.isNotEmpty) '成绩 ${course.score}',
    ].join(' · ');
    return Padding(
      padding: EdgeInsets.fromLTRB(
        _textIndent(depth),
        AppSpace.xs,
        AppSpace.md,
        AppSpace.xs,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  course.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppType.footnote),
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: const TextStyle(
                      fontSize: AppType.caption2,
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            '${course.credits.toStringAsFixed(1)} 学分',
            style: const TextStyle(
              fontSize: AppType.caption2,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xs,
              vertical: AppSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(AppRadius.micro),
            ),
            child: Text(
              course.statusLabel,
              style: TextStyle(fontSize: AppType.caption2, color: color),
            ),
          ),
        ],
      ),
    );
  }

  /// 展开状态用「稳定 key」记录：有的分类没有接口 id，直接用 id 会让多个
  /// 空 id 的节点连在一起展开/收起。
  String _keyOf(CreditCategory node, int depth) =>
      node.id.isNotEmpty ? node.id : '${node.name}@$depth';

  bool _isExpanded(CreditCategory node, int depth) =>
      _expanded.contains(_keyOf(node, depth));

  void _toggleNode(CreditCategory node, int depth) {
    final key = _keyOf(node, depth);
    setState(() {
      if (!_expanded.add(key)) {
        _expanded.remove(key);
      }
    });
  }

  /// 一级分类：一张分组卡片（iOS 的 inset grouped 列表）。
  ///
  /// 以前每个分类、包括子分类，都是「白卡 + 8px 间距 + 圆角」，视觉上全部
  /// 平级——展开之后根本看不出哪些内容属于谁。现在只有一级有卡片，子分类
  /// 和课程明细都留在父卡内部，用「缩进 + 内缩分隔线 + 字号递减」表达层级。
  Widget _categoryCard(CreditCategory node) {
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _categoryRow(node, depth: 0),
          if (_isExpanded(node, 0)) ..._expandedContent(node, 1),
        ],
      ),
    );
  }

  /// 展开后的内容：子分类行（每行前一条内缩分隔线）与叶子节点的课程明细。
  List<Widget> _expandedContent(CreditCategory node, int depth) {
    final items = <Widget>[];
    for (final child in node.children) {
      items.add(_rowDivider(depth));
      items.add(_categoryRow(child, depth: depth));
      if (_isExpanded(child, depth)) {
        items.addAll(_expandedContent(child, depth + 1));
      }
    }
    if (node.isLeaf) {
      items.add(_rowDivider(depth));
      items.add(_courseBlock(node, depth: depth));
    }
    return items;
  }

  /// 分隔线从文字起始处开始，和左侧缩进对齐（iOS 分组列表的惯例）
  Widget _rowDivider(int depth) => Divider(
    height: 1,
    thickness: 1,
    indent: _textIndent(depth),
    endIndent: AppSpace.md,
    color: AppColors.divider,
  );

  double _textIndent(int depth) => AppSpace.md + depth * AppSpace.lg;

  TextStyle _rowTitleStyle(int depth) {
    if (depth == 0) return AppText.itemTitle;
    if (depth == 1) {
      return const TextStyle(
        fontSize: AppType.subhead,
        fontWeight: FontWeight.w600,
        color: AppColors.textPrimary,
        height: AppType.lineSnug,
      );
    }
    return const TextStyle(
      fontSize: AppType.footnote,
      color: AppColors.textSecondary,
      height: AppType.lineSnug,
    );
  }

  Widget _categoryRow(CreditCategory node, {required int depth}) {
    final expanded = _isExpanded(node, depth);
    final top = depth == 0 ? AppSpace.md : AppSpace.sm;
    return InkWell(
      onTap: node.isLeaf
          ? () => _toggleCategory(node)
          : () => _toggleNode(node, depth),
      child: Padding(
        padding: EdgeInsets.fromLTRB(_textIndent(depth), top, AppSpace.md, top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    node.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: _rowTitleStyle(depth),
                  ),
                ),
                if (node.passed) ...<Widget>[
                  if (depth == 0)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xs,
                        vertical: AppSpace.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.success.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(AppRadius.micro),
                      ),
                      child: const Text(
                        '已达标',
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: AppColors.success,
                        ),
                      ),
                    )
                  else
                    const Icon(
                      Icons.check_circle,
                      size: 14,
                      color: AppColors.success,
                    ),
                  const SizedBox(width: AppSpace.xs),
                ],
                // 展开箭头转 180°，比直接换 icon 顺
                AnimatedRotation(
                  turns: expanded ? 0.5 : 0,
                  duration: AppMotion.of(context, AppMotion.quick),
                  curve: AppMotion.standard,
                  child: const Icon(
                    Icons.keyboard_arrow_down,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            // 一级显示进度条与完整学分；子级只给一行紧凑数值，避免一堆进度条
            if (depth == 0) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              // 有子分类时不能用"总学分条"——综合素养要求 8 学分，学生在一门
              // 8 学分的课里拿满、另外两个子分类还是 0，总学分条照样是满的，
              // 但培养方案没完成。所以父节点画分段条：一段一个子分类，
              // 每段自己填自己的进度，只有每段都绿了父节点才算绿。
              if (node.isLeaf)
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.micro),
                  child: LinearProgressIndicator(
                    value: node.progress,
                    minHeight: 5,
                    backgroundColor: AppColors.surfaceMuted,
                    valueColor: AlwaysStoppedAnimation<Color>(
                      node.satisfied ? AppColors.success : AppColors.usstRed,
                    ),
                  ),
                )
              else
                _childSegments(node),
              const SizedBox(height: AppSpace.xs),
              if (node.isLeaf)
                Text(
                  '已修 ${node.earned.toStringAsFixed(1)} / 要求 ${node.required.toStringAsFixed(1)} 学分'
                  '${node.missing > 0 ? ' · 还差 ${node.missing.toStringAsFixed(1)}' : ''}',
                  style: const TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.textSecondary,
                  ),
                )
              else
                Row(
                  children: <Widget>[
                    Text(
                      '${node.satisfiedChildren} / ${node.children.length} 分类达标',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        fontWeight: FontWeight.w600,
                        color: node.satisfied
                            ? AppColors.success
                            : AppColors.danger,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${node.earned.toStringAsFixed(1)} / ${node.required.toStringAsFixed(1)} 学分',
                      style: const TextStyle(
                        fontSize: AppType.caption2,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
            ] else
              Text(
                '${node.earned.toStringAsFixed(1)} / ${node.required.toStringAsFixed(1)} 学分',
                style: const TextStyle(
                  fontSize: AppType.caption2,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// 分段进度条：一段一个子分类。
  ///
  /// 段内按各自的学分进度填充，颜色按「这一子分类是否达标」——
  /// 所以「某一门拿满但别的还是 0」时，看到的是一段满绿 + 其余红的条，
  /// 而不是一条骗人的满格。子分类超过 10 个时退回单条（段太窄读不出来）。
  Widget _childSegments(CreditCategory node) {
    final children = node.children;
    if (children.length > 10) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(AppRadius.micro),
        child: LinearProgressIndicator(
          value: children.isEmpty
              ? 0
              : node.satisfiedChildren / children.length,
          minHeight: 5,
          backgroundColor: AppColors.surfaceMuted,
          valueColor: AlwaysStoppedAnimation<Color>(
            node.satisfied ? AppColors.success : AppColors.usstRed,
          ),
        ),
      );
    }
    return SizedBox(
      height: 5,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: 2),
            Expanded(child: _segmentBar(children[i])),
          ],
        ],
      ),
    );
  }

  Widget _segmentBar(CreditCategory child) {
    final color = child.satisfied ? AppColors.success : AppColors.usstRed;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.hairline),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          const ColoredBox(color: AppColors.surfaceMuted),
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: child.progress.clamp(0.0, 1.0),
            child: ColoredBox(color: color),
          ),
        ],
      ),
    );
  }

  Widget _courseBlock(CreditCategory node, {required int depth}) {
    final courses = _courses[node.id];
    Widget child;
    if (_courseLoading.contains(node.id)) {
      child = const Padding(
        padding: EdgeInsets.symmetric(vertical: AppSpace.md),
        child: Center(child: AppSpinner()),
      );
    } else if (_courseError.contains(node.id)) {
      child = _indentedHint('教务暂未返回这个分类的课程明细，稍后再试', depth);
    } else if ((courses ?? const <AcademicCourse>[]).isEmpty) {
      child = _indentedHint('这个分类下暂无课程明细', depth);
    } else {
      child = Column(
        children: <Widget>[
          for (final course in courses ?? const <AcademicCourse>[])
            _courseRow(course, depth: depth),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: child,
    );
  }

  Widget _indentedHint(String text, int depth) => Padding(
    padding: EdgeInsets.fromLTRB(
      _textIndent(depth),
      AppSpace.sm,
      AppSpace.md,
      AppSpace.sm,
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: AppType.caption1,
        color: AppColors.textSecondary,
      ),
    ),
  );

  Widget _hintCard(String text) => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.lg,
      vertical: AppSpace.xxl,
    ),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.card),
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: AppType.subhead,
        color: AppColors.textSecondary,
      ),
    ),
  );

  String _formatTime(DateTime time) => DateFmt.mdHm(time);
}
