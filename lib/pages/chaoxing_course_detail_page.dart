import 'package:flutter/material.dart';

import '../widgets/app_routes.dart';
import '../widgets/app_tabs.dart';
import '../widgets/app_course_item_card.dart';
import '../widgets/app_disclosure.dart';
import '../widgets/app_scroll_list.dart';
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
    final p = context.palette;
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
    return AppDisclosureList(
      itemCount: units.length,
      itemBuilder: (context, i) {
        final unit = units[i];
        // 分区卡和行都和一网畅学课程详情共用（app_disclosure.dart）：
        // 序号方块 + 标题 + 「N 个章节」+ 翻转箭头，行尾留给各自的元信息。
        return AppDisclosureSection(
          index: i + 1,
          title: unit.title,
          countLabel: '${unit.chapters.length} 个章节',
          children: <Widget>[
            for (final chapter in unit.chapters)
              AppDisclosureRow(
                number: chapter.number,
                title: chapter.title,
                // 学完的章节给一个绿色勾，没学完给灰色空心圆——比原来用琥珀色
                // 「未完成」更安静，一排下去不会满屏黄点。
                statusIcon: Icon(
                  chapter.completed
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  size: 16,
                  color: chapter.completed ? p.success : p.borderStrong,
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
              ),
          ],
        );
      },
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
    return AppScrollList(
      itemCount: _homeworks.length,
      padding: const EdgeInsets.all(AppSpace.lg),
      itemBuilder: (context, i) {
        final work = _homeworks[i];
        // 作业卡就是全站那一条（AppCourseItemCard）：标题 / 状态·分数 | 截止。
        // 一网畅学的作业页用的是同一张卡，两边只有"状态"那段的数据来源不同。
        return AppCourseItemCard(
          title: work.title,
          status: work.score.isEmpty
              ? work.statusText
              : '${work.statusText} · ${work.score} 分',
          statusColor: work.score.isEmpty ? p.usstRedText : p.success,
          time: work.deadline,
          onTap: () => Navigator.of(context)
              .push(appRoute<void>((_) => ChaoxingHomeworkPage(work: work))),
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
    return AppScrollList(
      itemCount: _exams.length,
      padding: const EdgeInsets.all(AppSpace.lg),
      itemBuilder: (context, i) {
        final exam = _exams[i];
        // 图标块去掉了：一屏考试每张都挂同一个「试卷」图标，除了挤标题没有信息量。
        // 剩余时间从副标题挪到右下角，和作业卡同一个位置。
        return AppCourseItemCard(
          title: exam.title,
          status: exam.score.isEmpty
              ? exam.status
              : '${exam.status} · ${exam.score} 分',
          // 已结束的不再抢红：和一网畅学那边同一个口径（进行中/待考才红）
          statusColor: exam.status.contains('结束')
              ? p.textSecondary
              : p.usstRedText,
          time: exam.remaining,
          chevron: true,
          onTap: () => Navigator.of(context).push(
            appRoute<void>(
              (_) => ChaoxingExamDetailPage(exam: exam, course: widget.course),
            ),
          ),
        );
      },
    );
  }
}
