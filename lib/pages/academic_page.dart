import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_chevron.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_spinner.dart';
import '../app_theme.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/jwgl_session_runner.dart';
import '../data/date_format.dart';
import '../data/http/cancel_token.dart';
import '../data/jwc/academic_api.dart';
import '../data/jwc/academic_repository.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/pdf_trim_service.dart';
import '../data/jwc/training_plan_repository.dart';
import '../widgets/async_state.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/attachment_opener.dart';
import 'pdf_preview_page.dart';
import 'simple_web_page.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_scroll_list.dart';

/// 学业情况：专业培养计划与学分要求完成情况。
class AcademicPage extends StatefulWidget {
  const AcademicPage({super.key, this.planRepository, this.auth});

  final TrainingPlanRepository? planRepository;
  final JwglAuth? auth;

  @override
  State<AcademicPage> createState() => _AcademicPageState();
}

class _AcademicPageState extends State<AcademicPage> {
  /// 学业进度：缓存先显示，失败保留旧数据
  final AsyncController<AcademicProgress> _academic =
      AsyncController<AcademicProgress>(fallbackError: '学业情况更新失败，请稍后重试');

  AcademicProgress? get _progress => _academic.data;

  bool get _loading => _academic.loading;

  String? get _error => _academic.error;

  final Map<String, List<AcademicCourse>> _courses =
      <String, List<AcademicCourse>>{};
  final Set<String> _expanded = <String>{};
  final Set<String> _courseLoading = <String>{};
  final Set<String> _courseError = <String>{};

  late final TrainingPlanRepository _planRepo =
      widget.planRepository ?? TrainingPlanRepository();
  JwglAuth get _auth => widget.auth ?? JwglAuth.instance;
  String _cachedMajor = '';
  int? _accountCohort;
  bool _planBusy = false;
  String? _planStage;
  double? _planProgress;
  String? _planError;
  RequestCancelToken? _planCancel;

  String get _effectiveMajor {
    if (_cachedMajor.isNotEmpty) return _cachedMajor;
    return (_progress?.majorName ?? '').trim();
  }

  int? get _effectiveCohort =>
      _accountCohort ?? PdfTrimService.cohortFromStudentId(_auth.activeAccount);

  @override
  void initState() {
    super.initState();
    _initPlanIdentity();
    _bootstrap();
  }

  Future<void> _initPlanIdentity() async {
    final snapshot = await CourseRepository.loadCache();
    final account = await _auth.resolveLocalAccount();
    if (!mounted) return;
    final major = snapshot?.majorName.trim() ?? '';
    final cohort = PdfTrimService.cohortFromStudentId(account);
    if (major != _cachedMajor || cohort != _accountCohort) {
      setState(() {
        _cachedMajor = major;
        _accountCohort = cohort;
      });
    }
  }

  @override
  void dispose() {
    _planCancel?.cancel();
    _academic.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() => JwglSessionRunner.bootstrap(
    _academic,
    loadCache: AcademicRepository.loadCache,
    fetch: AcademicRepository.refresh,
    isMounted: () => mounted,
    // 登录态决定空态文案（「登录后自动同步学业情况」）
    onAuthRestored: () => setState(() {}),
    auth: _auth,
    expiredMessage: AuthGate.jwgl.expiredMessage,
  );

  Future<void> _refresh({bool silent = false}) => JwglSessionRunner.refresh(
    _academic,
    fetch: AcademicRepository.refresh,
    silent: silent,
    onUnauthenticated: _toast,
    // 静默刷新失败只落 error，界面不会把「取不到」显示成「还没有数据」
    onFailure: _toast,
    auth: _auth,
    unauthenticatedMessage: AuthGate.jwgl.message,
    expiredMessage: AuthGate.jwgl.expiredMessage,
  );

  void _toast(String message) {
    if (mounted) AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      // 刷新统一走页面下拉：AppBar 上不再挂刷新按钮和它旁边那个转圈
      appBar: AppBar(title: const Text('学业情况')),
      body: ListenableBuilder(
        listenable: _academic,
        builder: (context, _) {
          final progress = _progress;
          return AppRefreshView(
            onRefresh: () => _refresh(),
            child: AppScrollList.children(
              maxContentWidth: AppContentWidth.standard,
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
                          _auth.isLoggedIn ? '还没有数据，下拉刷新试试' : '登录后自动同步学业情况',
                        )
                else ...<Widget>[
                  _overallCard(progress),
                  const SizedBox(height: AppSpace.md),
                  const AppSectionTitle('按培养方案分类'),
                  for (final category in progress.categories)
                    _categoryCard(category),
                  const SizedBox(height: AppSpace.sm),
                  Text(
                    '更新于 ${DateFmt.mdHm(progress.updatedAt)}',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _planCard() {
    final p = context.palette;
    final major = _effectiveMajor;
    final cohort = _effectiveCohort;
    final isBroad = major.isNotEmpty && PdfTrimService.isBroadCategory(major);
    final title = cohort == null ? '培养计划' : '$cohort 级培养计划';
    final subtitle = major.isEmpty
        ? '同步课表或学业情况后自动匹配，也可直接查看网页'
        : isBroad
        ? '$major · 招生大类'
        : major;

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppPressable(
            borderRadius: BorderRadius.circular(AppRadius.sm),
            onTap: _planBusy
                ? null
                : (major.isEmpty ? _openPlanWeb : _openPlan),
            child: Row(
              children: <Widget>[
                const AppIconBadge(
                  icon: PhosphorIconsRegular.fileText,
                  size: 40,
                ),
                const SizedBox(width: AppSpace.lg),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      const SizedBox(height: AppSpace.tight),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_planBusy && _planError == null)
                  Icon(
                    PhosphorIconsRegular.caretRight,
                    size: 18,
                    color: p.textMuted,
                  ),
              ],
            ),
          ),
          if (_planBusy) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      if (_planStage != null)
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: AppSpace.tight,
                          ),
                          child: Text(
                            _planStage!,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      AppProgressBar(value: _planProgress),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => _planCancel?.cancel(),
                  child: const Text('取消'),
                ),
              ],
            ),
          ] else if (_planError != null) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            Text(
              _planError!,
              style: TextStyle(fontSize: AppType.caption1, color: p.danger),
            ),
            const SizedBox(height: AppSpace.xs),
            Wrap(
              spacing: AppSpace.sm,
              children: <Widget>[
                if (major.isNotEmpty)
                  TextButton(onPressed: _openPlan, child: const Text('重试')),
                TextButton(onPressed: _openPlanWeb, child: const Text('查看网页')),
              ],
            ),
          ],
          if (isBroad && !_planBusy) ...<Widget>[
            const SizedBox(height: AppSpace.sm),
            const AppInsetDivider(indent: 0),
            const SizedBox(height: AppSpace.xs),
            AppPressable(
              onTap: _openCohortVolumes,
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppSpace.xs,
                  horizontal: AppSpace.xs,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      PhosphorIconsRegular.bookOpen,
                      size: 18,
                      color: p.usstRedText,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        '查看完整培养计划（上、下册）',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          fontWeight: FontWeight.w500,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      PhosphorIconsRegular.caretRight,
                      size: 18,
                      color: p.textMuted,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openPlanWeb() => Navigator.of(context).push(
    appRoute<void>(
      (_) => SimpleWebPage(
        title: '学校培养计划',
        url: TrainingPlanRepository.catalogUrl.toString(),
      ),
    ),
  );

  String? _formatTrimBanner(PdfTrimMeta? meta) {
    if (meta == null || !meta.trimmed) return null;
    final rangeText = meta.ranges.map((r) => r.toString()).join('、');
    if (meta.sourcePageCount > 0 && rangeText.isNotEmpty) {
      return '已精简裁切（$rangeText，共 ${meta.pageCount}/${meta.sourcePageCount} 页）';
    }
    return '已精简裁切（共 ${meta.pageCount} 页）';
  }

  Future<void> _openPlan() async {
    if (_planBusy) return;
    var major = _effectiveMajor;
    if (major.isEmpty) {
      final snapshot = await CourseRepository.loadCache();
      if (!mounted || _planBusy) return;
      major = (snapshot?.majorName ?? _progress?.majorName ?? '').trim();
    }
    if (major.isEmpty) {
      _openPlanWeb();
      return;
    }
    final cancel = RequestCancelToken();
    _planCancel = cancel;
    setState(() {
      _planBusy = true;
      _planStage = '正在匹配培养计划…';
      _planProgress = null;
      _planError = null;
    });
    TrainingPlanOpenResult? result;
    try {
      final account = await _auth.resolveLocalAccount();
      if (!mounted || cancel.isCancelled) return;
      final cohort =
          _effectiveCohort ?? PdfTrimService.cohortFromStudentId(account);
      result = await _planRepo.resolveMyPlan(
        major: major,
        cohort: cohort,
        cancelToken: cancel,
        onProgress: (stage, progress) {
          if (!mounted || cancel.isCancelled) return;
          setState(() {
            _planStage = stage;
            _planProgress = progress;
          });
        },
      );
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _planError = e is TrainingPlanException
            ? e.message
            : '培养计划获取失败，请检查网络或查看学校网页';
      });
    } finally {
      if (identical(_planCancel, cancel)) {
        _planCancel = null;
        if (mounted) {
          setState(() {
            _planBusy = false;
            _planStage = null;
            _planProgress = null;
          });
        }
      }
    }
    if (result == null || !mounted || cancel.isCancelled) return;
    await _openPdf(
      result.title,
      result.path,
      trimBanner: _formatTrimBanner(result.meta),
      fullDocument: result.fullDocument,
    );
  }

  Future<void> _openCohortVolumes() async {
    if (_planBusy) return;
    final cancel = RequestCancelToken();
    _planCancel = cancel;
    setState(() {
      _planBusy = true;
      _planStage = '正在拼接本年级完整培养计划…';
      _planProgress = null;
      _planError = null;
    });
    TrainingPlanOpenResult? result;
    try {
      final account = await _auth.resolveLocalAccount();
      if (!mounted || cancel.isCancelled) return;
      final cohort =
          _effectiveCohort ?? PdfTrimService.cohortFromStudentId(account);
      result = await _planRepo.openMergedVolumes(
        cohort: cohort,
        cancelToken: cancel,
        onProgress: (stage, progress) {
          if (!mounted || cancel.isCancelled) return;
          setState(() {
            _planStage = stage;
            _planProgress = progress;
          });
        },
      );
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _planError = e is TrainingPlanException
            ? e.message
            : '完整培养计划获取失败，请检查网络或查看学校网页';
      });
    } finally {
      if (identical(_planCancel, cancel)) {
        _planCancel = null;
        if (mounted) {
          setState(() {
            _planBusy = false;
            _planStage = null;
            _planProgress = null;
          });
        }
      }
    }
    if (result == null || !mounted || cancel.isCancelled) return;
    await _openPdf(result.title, result.path);
  }

  Future<void> _openFullDocument(TrainingPlan doc) async {
    if (_planBusy) return;
    final cancel = RequestCancelToken();
    _planCancel = cancel;
    setState(() {
      _planBusy = true;
      _planStage = '正在打开 ${doc.title}…';
      _planProgress = null;
      _planError = null;
    });
    String? path;
    try {
      path = await _planRepo.download(
        doc,
        cancelToken: cancel,
        onProgress: (r, t) {
          if (!mounted || cancel.isCancelled) return;
          setState(() {
            _planProgress = t > 0 ? r / t : null;
          });
        },
      );
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(() {
        _planError = e is TrainingPlanException
            ? e.message
            : '完整原件获取失败，请检查网络或查看学校网页';
      });
    } finally {
      if (identical(_planCancel, cancel)) {
        _planCancel = null;
        if (mounted) {
          setState(() {
            _planBusy = false;
            _planStage = null;
            _planProgress = null;
          });
        }
      }
    }
    if (path == null || !mounted || cancel.isCancelled) return;
    await _openPdf(doc.title, path);
  }

  Future<void> _openPdf(
    String title,
    String path, {
    String? trimBanner,
    TrainingPlan? fullDocument,
  }) async {
    if (AttachmentPreview.useSystemOpener) {
      final name = title.toLowerCase().endsWith('.pdf') ? title : '$title.pdf';
      await AttachmentPreview.openWithSystem(context, path: path, name: name);
      if (trimBanner != null && mounted) {
        AppToast.show(context, trimBanner);
      }
      return;
    }
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => PdfPreviewPage(
          title: title,
          path: path,
          trimBanner: trimBanner,
          onOpenFull: fullDocument == null
              ? null
              : () {
                  Navigator.of(context).pop();
                  _openFullDocument(fullDocument);
                },
        ),
      ),
    );
  }

  Widget _overallCard(AcademicProgress progress) {
    final p = context.palette;
    final percent = (progress.progress * 100).toStringAsFixed(1);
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
              Expanded(
                child: Text(
                  progress.majorName.isEmpty ? '培养方案' : progress.majorName,
                  style: TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w700,
                  color: p.usstRedText,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.md),
          AppProgressBar(
            value: progress.progress,
            minHeight: 8,
            radius: AppRadius.micro,
            color: progress.allSatisfied ? p.success : p.usstRed,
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
          style: TextStyle(
            fontSize: AppType.caption1,
            color: context.palette.textSecondary,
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
    final auth = _auth;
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
    final p = context.palette;
    final color = switch (course.status) {
      'passed' => p.successText,
      'inProgress' => p.usstRedText,
      'failed' => p.danger,
      _ => p.textSecondary,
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
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            '${course.credits.toStringAsFixed(1)} 学分',
            style: TextStyle(
              fontSize: AppType.caption2,
              color: p.textSecondary,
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
    // 内层行有水波纹，要裁在圆角里
    return AppCard(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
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

  /// 分隔线从文字起始处开始，和左侧缩进对齐（iOS 分组列表的惯例）。
  ///
  /// 学习档案是树形缩进，缩进量按层级算，所以这里仍要自己给 `indent`／
  /// `endIndent`；线本身（0.6px + `divider` 色）走 [AppInsetDivider] 的规格。
  Widget _rowDivider(int depth) => AppInsetDivider(
    indent: _textIndent(depth),
    height: 1,
    endIndent: AppSpace.md,
  );

  double _textIndent(int depth) => AppSpace.md + depth * AppSpace.lg;

  TextStyle _rowTitleStyle(int depth) {
    final p = context.palette;
    if (depth == 0) {
      return TextStyle(
        fontSize: AppType.body,
        fontWeight: FontWeight.w600,
        color: p.textPrimary,
        height: AppType.lineSnug,
      );
    }
    if (depth == 1) {
      return TextStyle(
        fontSize: AppType.subhead,
        fontWeight: FontWeight.w600,
        color: p.textPrimary,
        height: AppType.lineSnug,
      );
    }
    return TextStyle(
      fontSize: AppType.footnote,
      color: p.textSecondary,
      height: AppType.lineSnug,
    );
  }

  Widget _categoryRow(CreditCategory node, {required int depth}) {
    final p = context.palette;
    final expanded = _isExpanded(node, depth);
    final top = depth == 0 ? AppSpace.md : AppSpace.sm;
    return AppPressable(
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
                        color: p.successBg,
                        borderRadius: BorderRadius.circular(AppRadius.micro),
                      ),
                      child: Text(
                        '已达标',
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.successText,
                        ),
                      ),
                    )
                  else
                    Icon(
                      PhosphorIconsFill.checkCircle,
                      size: 14,
                      color: p.success,
                    ),
                  const SizedBox(width: AppSpace.xs),
                ],
                // 展开箭头：全站只有一颗（AppChevronFlip），时长取 240ms 的
                // 收起档、曲线 arrowFlipCurve。这里原来是手写 AnimatedRotation
                // （200ms + easeOut），同一颗箭头比别处"快一档"，正是
                // app_chevron.dart 注释里说要消灭的那种写法。
                AppChevronFlip(open: expanded, size: 18, color: p.textMuted),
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
                AppProgressBar(
                  value: node.progress,
                  minHeight: 5,
                  radius: AppRadius.micro,
                  color: node.satisfied ? p.success : p.usstRed,
                )
              else
                _childSegments(node),
              const SizedBox(height: AppSpace.xs),
              if (node.isLeaf)
                Text(
                  '已修 ${node.earned.toStringAsFixed(1)} / 要求 ${node.required.toStringAsFixed(1)} 学分'
                  '${node.missing > 0 ? ' · 还差 ${node.missing.toStringAsFixed(1)}' : ''}',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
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
                        color: node.satisfied ? p.successText : p.danger,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${node.earned.toStringAsFixed(1)} / ${node.required.toStringAsFixed(1)} 学分',
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
            ] else
              Text(
                '${node.earned.toStringAsFixed(1)} / ${node.required.toStringAsFixed(1)} 学分',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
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
    final p = context.palette;
    final children = node.children;
    if (children.length > 10) {
      return AppProgressBar(
        value: children.isEmpty ? 0 : node.satisfiedChildren / children.length,
        minHeight: 5,
        radius: AppRadius.micro,
        color: node.satisfied ? p.success : p.usstRed,
      );
    }
    return SizedBox(
      height: 5,
      child: Row(
        children: <Widget>[
          for (var i = 0; i < children.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: AppSpace.xxs),
            Expanded(child: _segmentBar(children[i])),
          ],
        ],
      ),
    );
  }

  Widget _segmentBar(CreditCategory child) {
    final p = context.palette;
    final color = child.satisfied ? p.success : p.usstRed;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.hairline),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: p.surfaceMuted),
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
      style: TextStyle(
        fontSize: AppType.caption1,
        color: context.palette.textSecondary,
      ),
    ),
  );

  Widget _hintCard(String text) => AppCard(
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpace.lg,
      vertical: AppSpace.xxl,
    ),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: AppType.subhead,
        color: context.palette.textSecondary,
      ),
    ),
  );
}
