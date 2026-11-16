import 'package:flutter/material.dart';

import '../widgets/app_routes.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_tabs.dart';
import '../widgets/app_surfaces.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import 'chaoxing_content_page.dart';
import 'chaoxing_exam_detail_page.dart';
import 'chaoxing_homework_page.dart';
import '../widgets/app_spinner.dart';
import '../widgets/async_state.dart';
import '../widgets/app_pressable.dart';

/// 学习通课程详情（原生页面，先接章节）。
class ChaoxingCourseDetailPage extends StatefulWidget {
  const ChaoxingCourseDetailPage({
    super.key,
    required this.courseName,
    required this.course,
  });

  final String courseName;
  final ChaoxingCourse course;

  @override
  State<ChaoxingCourseDetailPage> createState() =>
      _ChaoxingCourseDetailPageState();
}

class _ChaoxingCourseDetailPageState extends State<ChaoxingCourseDetailPage> {
  List<ChaoxingChapterUnit>? _units;
  // ignore: prefer_final_fields
  List<ChaoxingWork> _homeworks = const <ChaoxingWork>[];
  // ignore: prefer_final_fields
  List<ChaoxingExam> _exams = const <ChaoxingExam>[];
  String? _error;

  /// 三个请求各自失败时留痕。原来它们被 `catch (_) {}` 吞掉、列表留空，
  /// 对应 tab 就显示「暂无作业 / 暂无考试」——把"没取到"说成了"没有"。
  bool _chaptersFailed = false;
  bool _homeworksFailed = false;
  bool _examsFailed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 重试时必须把 `_units` 清回 null，否则会先显示上一次的空列表而不是转圈
    setState(() {
      _error = null;
      _units = null;
      _chaptersFailed = false;
      _homeworksFailed = false;
      _examsFailed = false;
    });
    try {
      final auth = ChaoxingAuth.instance;
      if (!auth.isLoggedIn) await auth.restore();
      if (!await auth.ensureSession()) {
        setState(() => _error = AuthGate.chaoxing.expiredMessage);
        return;
      }
      final client = auth.client;
      if (client == null) {
        setState(() => _error = AuthGate.chaoxing.expiredMessage);
        return;
      }
      final api = ChaoxingCourseDetailApi(client);
      // 三个请求互不依赖，并发拉，减少白屏时间
      final unitsFuture = api.fetchChapters(widget.course);
      final homeworksFuture = api.fetchHomeworks(
        widget.course,
        withScores: true,
      );
      final examsFuture = api.fetchExams(widget.course);
      List<ChaoxingChapterUnit> units = const <ChaoxingChapterUnit>[];
      List<ChaoxingWork> homeworks = const <ChaoxingWork>[];
      List<ChaoxingExam> exams = const <ChaoxingExam>[];
      var chaptersFailed = false;
      var homeworksFailed = false;
      var examsFailed = false;
      try {
        units = await unitsFuture;
      } catch (e) {
        chaptersFailed = true;
        debugPrint('[chaoxing] 章节拉取失败: $e');
      }
      try {
        homeworks = await homeworksFuture;
      } catch (e) {
        homeworksFailed = true;
        debugPrint('[chaoxing] 作业拉取失败: $e');
      }
      try {
        exams = await examsFuture;
      } catch (e) {
        examsFailed = true;
        debugPrint('[chaoxing] 考试拉取失败: $e');
      }
      if (mounted) {
        setState(() {
          _units = units;
          _homeworks = homeworks;
          _exams = exams;
          _chaptersFailed = chaptersFailed;
          _homeworksFailed = homeworksFailed;
          _examsFailed = examsFailed;
        });
      }
    } catch (e) {
      debugPrint('[chaoxing] 课程详情加载失败: $e');
      if (mounted) setState(() => _error = '学习通数据加载失败，请稍后重试');
    }
  }

  /// 章节总数（还没拉到时为 null，Tab 上就不显示数字）
  int? get _chapterCount {
    final units = _units;
    if (units == null) return null;
    return units.fold<int>(0, (sum, unit) => sum + unit.chapters.length);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.courseName, overflow: TextOverflow.ellipsis),
          bottom: TabBar(
            // 选中色/指示条来自 tabBarTheme
            tabs: <Widget>[
              AppTabLabel('章节', count: _chapterCount),
              AppTabLabel('作业', count: _homeworks.length),
              AppTabLabel('考试', count: _exams.length),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[_chapterList(), _homeworkList(), _examList()],
        ),
      ),
    );
  }

  /// 空状态 vs 拉取失败：两者绝不能长一样。
  //
  // 走统一的三态组件：失败态用 AuthAwareErrorState（学习通的"未登录/失效"
  // 会被识别成"去登录"，而不是让人对着「重试」点一万次）。
  Widget _emptyOrFailed({
    required bool failed,
    required String emptyText,
    required String failedText,
  }) {
    if (!failed) return AsyncStateView(emptyText: emptyText);
    return AuthAwareErrorState(message: failedText, onRetry: _load);
  }

  Widget _chapterList() {
    if (_error != null) {
      return AuthAwareErrorState(message: _error!, onRetry: _load);
    }
    final units = _units;
    if (units == null) {
      return const Center(child: AppSpinner());
    }
    if (units.isEmpty) {
      return _emptyOrFailed(
        failed: _chaptersFailed,
        emptyText: '暂无章节',
        failedText: '章节拉取失败',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      itemCount: units.length,
      itemBuilder: (context, i) {
        final unit = units[i];
        return _chapterUnitCard(context, i, unit);
      },
    );
  }

  /// 一个「单元」卡片：序号 + 标题 + 章节数，展开后是要点进去的章节行。
  ///
  /// 这里踩过一个坑：序号方块原来写的是
  /// `Container(constraints: BoxConstraints(minWidth: 28, minHeight: 28),
  /// alignment: Alignment.center)`。`ListTile` 给 leading 的是**松约束**
  /// （最大宽度 = 整行宽），而 `Container` 一旦设了 `alignment` 就会尽量铺满
  /// 可用空间 —— 于是序号块吃掉整行，框架直接断言
  /// 「Leading widget consumes the entire tile width」，展开栏被撑成一整块空白。
  /// 现在把宽高都按字号缩放成正方形（有界、不会被撑开），序号仍然居中。
  Widget _chapterUnitCard(
    BuildContext context,
    int i,
    ChaoxingChapterUnit unit,
  ) {
    final p = context.palette;
    final side = MediaQuery.textScalerOf(context).scale(28);
    return AppCard(
      margin: const EdgeInsets.only(bottom: 8),
      // ExpansionTile 自带行内边距，卡片再给 16 会双重内缩
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        initiallyExpanded: i == 0,
        // 展开动画跟全站同一个档位（原来吃的是框架默认的 200ms + easeIn，
        // 和 AppMotion.quick/standard 不是一套）
        expansionAnimationStyle: AnimationStyle(
          duration: AppMotion.of(context, AppMotion.quick),
          curve: AppMotion.standard,
        ),
        // AppCard 的底色已经由 Material 铺好，ExpansionTile 不要再自己画一层
        backgroundColor: Colors.transparent,
        collapsedBackgroundColor: Colors.transparent,
        // 展开箭头是"次要操作"，和 AppTile 的 chevron 一样用次要色；M3 默认
        // 会给它 primary（品牌红），一屏里两三种红的观感很杂
        iconColor: p.textSecondary,
        collapsedIconColor: p.textSecondary,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.xxs,
        ),
        childrenPadding: EdgeInsets.zero,
        leading: Container(
          width: side,
          height: side,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: p.surfaceMuted,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Text(
            '${i + 1}',
            style: TextStyle(
              fontSize: AppType.caption1,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
        ),
        title: Text(
          unit.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppType.body,
            fontWeight: FontWeight.w600,
            height: AppType.lineSnug,
          ),
        ),
        subtitle: Text(
          '${unit.chapters.length} 个章节',
          style: TextStyle(fontSize: AppType.caption2, color: p.textSecondary),
        ),
        children: <Widget>[
          for (final chapter in unit.chapters)
            _chapterRow(context, unit, chapter),
        ],
      ),
    );
  }

  /// 章节行：左侧对到单元标题的位置（60 = 卡片 16 + 序号 28 + 间距 16），
  /// 右侧只留一个箭头 —— 之前每行都挂着 check/圆圈图标，和左侧序号抢视线。
  Widget _chapterRow(
    BuildContext context,
    ChaoxingChapterUnit unit,
    ChaoxingChapter chapter,
  ) {
    final p = context.palette;
    return ListTile(
      dense: true,
      contentPadding: const EdgeInsets.only(
        left: AppSpace.lg + 28 + AppSpace.lg,
        right: AppSpace.md,
      ),
      horizontalTitleGap: AppSpace.md,
      title: Row(
        children: <Widget>[
          if (chapter.number.isNotEmpty) ...<Widget>[
            Text(
              chapter.number,
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(width: AppSpace.sm),
          ],
          Expanded(
            child: Text(
              chapter.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: AppType.subhead),
            ),
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // 学完的章节给一个绿色勾，没学完给灰色空心圆——比原来用琥珀色
          // 「未完成」更安静，一排下去不会满屏黄点。
          Icon(
            chapter.completed
                ? Icons.check_circle
                : Icons.radio_button_unchecked,
            size: 16,
            color: chapter.completed ? p.success : p.borderStrong,
          ),
          const SizedBox(width: AppSpace.xs),
          Icon(Icons.chevron_right, size: 16, color: p.textMuted),
        ],
      ),
      onTap: () => Navigator.of(context).push(
        appRoute<void>(
          (_) => ChaoxingContentPage(
            course: widget.course,
            chapterId: chapter.id,
            title: chapter.title,
          ),
        ),
      ),
    );
  }

  Widget _homeworkList() {
    final p = context.palette;
    if (_homeworks.isEmpty) {
      return _emptyOrFailed(
        failed: _homeworksFailed,
        emptyText: '暂无作业',
        failedText: '作业拉取失败',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _homeworks.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final work = _homeworks[i];
        return AppPressable(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () => Navigator.of(context)
              .push(appRoute<void>((_) => ChaoxingHomeworkPage(work: work))),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  work.title,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                Row(
                  children: <Widget>[
                    Text(
                      work.score.isEmpty
                          ? work.statusText
                          : '${work.statusText} · ${work.score} 分',
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: work.score.isEmpty ? p.usstRedText : p.success,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      work.deadline,
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _examList() {
    final p = context.palette;
    if (_exams.isEmpty) {
      return _emptyOrFailed(
        failed: _examsFailed,
        emptyText: '暂无考试',
        failedText: '考试拉取失败',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _exams.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final exam = _exams[i];
        return AppPressable(
          borderRadius: BorderRadius.circular(AppRadius.lg),
          onTap: () => Navigator.of(context).push(
            appRoute<void>(
              (_) => ChaoxingExamDetailPage(exam: exam, course: widget.course),
            ),
          ),
          child: AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Row(
              children: <Widget>[
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: p.redTint,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Icon(
                    Icons.assignment_outlined,
                    size: 19,
                    color: p.usstRedText,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        exam.title,
                        style: const TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (exam.remaining.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          exam.remaining,
                          style: TextStyle(
                            fontSize: AppType.caption2,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: <Widget>[
                    Text(
                      exam.status,
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.usstRedText,
                      ),
                    ),
                    if (exam.score.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 3),
                      Text(
                        '${exam.score} 分',
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
                Icon(Icons.chevron_right, size: 18, color: p.textSecondary),
              ],
            ),
          ),
        );
      },
    );
  }
}
