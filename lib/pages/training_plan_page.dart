import 'package:flutter/material.dart';

import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/async_controller.dart';
import '../data/http/cancel_token.dart';
import '../data/jwc/training_plan_repository.dart';
import '../widgets/async_state.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_tile.dart';
import 'pdf_preview_page.dart';
import 'simple_web_page.dart';

class TrainingPlanPage extends StatefulWidget {
  const TrainingPlanPage({super.key, this.major = '', this.repository});
  final String major;
  final TrainingPlanRepository? repository;
  @override
  State<TrainingPlanPage> createState() => _TrainingPlanPageState();
}

class _TrainingPlanPageState extends State<TrainingPlanPage> {
  late final TrainingPlanRepository _repository =
      widget.repository ?? TrainingPlanRepository();
  final _search = TextEditingController();

  /// 目录加载：缓存先显示、失败保留旧目录、连点刷新只发一次
  final AsyncController<List<TrainingPlan>> _catalog =
      AsyncController<List<TrainingPlan>>(fallbackError: '培养计划目录加载失败，请检查网络后重试');

  /// PDF 获取失败（和目录加载是两条独立的流，共用顶部那条提示位）
  String? _documentError;

  late bool _onlyMajor = widget.major.trim().isNotEmpty;
  int? _cohort;
  String? _opening;
  double? _downloadProgress;
  RequestCancelToken? _catalogCancel;
  RequestCancelToken? _documentCancel;
  Uri _webUrl = TrainingPlanRepository.catalogUrl;

  List<TrainingPlan> get _plans => _catalog.data ?? const <TrainingPlan>[];

  bool get _loading => _catalog.loading;

  String? get _error => _documentError ?? _catalog.error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 真取消上一轮 HTTP（controller 只能丢弃结果，取消得靠 RequestCancelToken）
    _catalogCancel?.cancel();
    final cancel = RequestCancelToken();
    _catalogCancel = cancel;

    final cached = await _repository.loadCached();
    if (!mounted || cancel.isCancelled) return;
    if (cached.isNotEmpty) _catalog.seed(cached);

    final ok = await _catalog.run(
      () => _repository.fetchCatalog(cancelToken: cancel),
      // 页面已销毁 / 又点了一次刷新：这一轮结果不要了
      stillValid: () => !cancel.isCancelled,
    );
    if (!ok || cancel.isCancelled) return;
    final plans = _catalog.data!;
    if (!plans.any((plan) => plan.cohort == _cohort)) {
      setState(() => _cohort = null);
    }
  }

  void _openWeb() => Navigator.of(context).push(
    appRoute<void>(
      (_) => SimpleWebPage(title: '学校培养计划', url: _webUrl.toString()),
    ),
  );

  Future<void> _open(TrainingPlan plan) async {
    if (_opening != null) return;
    final cancel = RequestCancelToken();
    _documentCancel = cancel;
    setState(() {
      _opening = plan.url.toString();
      _webUrl = plan.url;
      _downloadProgress = null;
      _documentError = null;
    });
    try {
      final documents = await _repository.documents(plan, cancelToken: cancel);
      if (!mounted || cancel.isCancelled) return;
      final ordered = [
        ...documents.where((item) => item.matchesMajor(widget.major)),
        ...documents.where((item) => !item.matchesMajor(widget.major)),
      ];
      final document = documents.length == 1 && !plan.isSummary
          ? documents.single
          : await showAppSheet<TrainingPlan>(
              context: context,
              builder: (ctx) => SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(
                        left: AppSpace.lg,
                        top: AppSpace.xs,
                        right: AppSpace.lg,
                        bottom: AppSpace.sm,
                      ),
                      child: Text(
                        '选择培养计划 PDF',
                        style: TextStyle(
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w600,
                          color: ctx.palette.textPrimary,
                        ),
                      ),
                    ),
                    Flexible(
                      child: AppScrollList.children(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: AppSpace.sm),
                        children: <Widget>[
                          for (var i = 0; i < ordered.length; i++) ...<Widget>[
                            if (i > 0)
                              const AppInsetDivider(indent: AppSpace.lg),
                            AppTile(
                              title: ordered[i].title,
                              subtitle: ordered[i].matchesMajor(widget.major)
                                  ? '专业名称匹配，仍请核对年级与方向'
                                  : '适用专业待核对，请以 PDF 原文为准',
                              trailing: Icon(
                                Icons.picture_as_pdf_outlined,
                                size: 18,
                                color: ctx.palette.textMuted,
                              ),
                              onTap: () => Navigator.of(ctx).pop(ordered[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
      if (document == null || !mounted || cancel.isCancelled) return;
      final path = await _repository.download(
        document,
        cancelToken: cancel,
        onProgress: (received, total) {
          if (!mounted || cancel.isCancelled) return;
          final progress = total > 0 ? received / total : null;
          if (progress == null ||
              _downloadProgress == null ||
              (progress - _downloadProgress!).abs() >= 0.01 ||
              received == total) {
            setState(() => _downloadProgress = progress);
          }
        },
      );
      if (!mounted || cancel.isCancelled) return;
      await Navigator.of(context).push(
        appRoute<void>(
          (_) => PdfPreviewPage(title: document.title, path: path),
        ),
      );
    } catch (e) {
      if (!mounted || cancel.isCancelled) return;
      setState(
        () => _documentError = e is TrainingPlanException
            ? e.message
            : 'PDF 获取失败，请检查网络后重试',
      );
    } finally {
      if (mounted) {
        setState(() {
          _opening = null;
          _downloadProgress = null;
        });
      }
    }
  }

  @override
  void dispose() {
    _catalogCancel?.cancel();
    _documentCancel?.cancel();
    _search.dispose();
    _catalog.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('培养计划'),
        actions: [
          IconButton(
            tooltip: '刷新目录',
            onPressed: _load,
            icon: const Icon(Icons.refresh, size: 20),
          ),
          IconButton(
            tooltip: '学校网页',
            onPressed: _openWeb,
            icon: const Icon(Icons.open_in_new, size: 20),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _catalog,
        builder: (context, _) {
          final plans = _plans;
          final query = _search.text.trim().toLowerCase();
          final visible = plans
              .where(
                (plan) =>
                    (!_onlyMajor ||
                        plan.matchesMajor(widget.major) ||
                        plan.isSummary) &&
                    (_cohort == null || plan.cohort == _cohort) &&
                    (query.isEmpty || plan.title.toLowerCase().contains(query)),
              )
              .toList();
          final years =
              plans.map((plan) => plan.cohort).whereType<int>().toSet().toList()
                ..sort((a, b) => b.compareTo(a));
          return AppScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Column(
                        children: [
                          Text(
                            widget.major.isEmpty
                                ? '未获取到专业，可搜索专业名称或浏览全部计划。'
                                : '当前专业：${widget.major}。请核对计划中的入学年级与专业方向。',
                          ),
                          TextField(
                            controller: _search,
                            onChanged: (_) => setState(() {}),
                            decoration: const InputDecoration(
                              labelText: '搜索专业或计划名称',
                              prefixIcon: Icon(Icons.search),
                            ),
                          ),
                          if (widget.major.isNotEmpty)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('本专业及待核对汇总'),
                              value: _onlyMajor,
                              onChanged: (value) =>
                                  setState(() => _onlyMajor = value),
                            ),
                          DropdownButton<int>(
                            isExpanded: true,
                            value: _cohort,
                            hint: const Text('全部年级'),
                            items: [
                              const DropdownMenuItem<int>(
                                value: null,
                                child: Text('全部年级'),
                              ),
                              for (final year in years)
                                DropdownMenuItem(
                                  value: year,
                                  child: Text('$year 级'),
                                ),
                            ],
                            onChanged: (value) =>
                                setState(() => _cohort = value),
                          ),
                        ],
                      ),
                    ),
                    if (_loading) const AppProgressBar(),
                    if (_error != null)
                      // 手拼的「两行文字 + 两个 TextButton」换成统一的提示块：
                      // 失败原因用 warning 语气、动作放在 message 下面（右侧塞两个
                      // 按钮会把文案挤成两三个字一行）。
                      AppNoticeBlock(
                        tone: AppNoticeTone.warning,
                        margin: const EdgeInsets.all(AppSpace.md),
                        message: _plans.isEmpty
                            ? _error!
                            : '$_error\n当前显示已缓存目录。',
                        child: Wrap(
                          spacing: AppSpace.md,
                          children: <Widget>[
                            TextButton(
                              onPressed: _load,
                              child: const Text('重试'),
                            ),
                            TextButton(
                              onPressed: _openWeb,
                              child: const Text('学校网页'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              if (visible.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: AsyncStateView(
                    loading: _loading && _plans.isEmpty,
                    emptyText: _plans.isEmpty
                        ? '尚无可用的培养计划目录'
                        : '没有匹配的计划，请调整专业、年级或搜索条件',
                  ),
                )
              else
                SliverList.builder(
                  itemCount: visible.length,
                  itemBuilder: (_, index) {
                    final plan = visible[index];
                    return ListTile(
                      leading: Icon(
                        plan.isPdf
                            ? Icons.picture_as_pdf_outlined
                            : Icons.description_outlined,
                      ),
                      title: Text(plan.title),
                      subtitle: Text(
                        [
                          plan.cohort == null
                              ? '适用年级请以原文为准'
                              : '${plan.cohort} 级',
                          if (plan.isSummary) '专业待核对，展开查看 PDF',
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _opening == null ? () => _open(plan) : null,
                    );
                  },
                ),
            ],
          );
        },
      ),
      bottomNavigationBar: _opening == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                child: Row(
                  children: [
                    Expanded(child: AppProgressBar(value: _downloadProgress)),
                    TextButton(
                      onPressed: () => _documentCancel?.cancel(),
                      child: const Text('取消'),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
