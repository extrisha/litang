import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_detail_header.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/async_state.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/lms/exam_forum_api.dart';
import '../data/lms/tronclass_auth.dart';
import 'simple_web_page.dart';
import '../widgets/app_scroll_list.dart';

/// 一网畅学考试详情：时间、题数、总分、我的得分与提交记录。
///
/// 考试相关的内容不在 App 里做（风险太高），实际作答/查看都跳网页。
class TronExamDetailPage extends StatefulWidget {
  const TronExamDetailPage({
    super.key,
    required this.courseId,
    required this.examId,
    required this.courseName,
  });

  final String courseId;
  final int examId;
  final String courseName;

  @override
  State<TronExamDetailPage> createState() => _TronExamDetailPageState();
}

class _TronExamDetailPageState extends State<TronExamDetailPage> {
  final AsyncController<TronExamDetail> _exam = AsyncController<TronExamDetail>(
    fallbackError: '考试详情加载失败，请稍后重试',
  );

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _exam.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await _exam.run(() async {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) {
        throw AppException(AppFailure.auth, AuthGate.jwgl.message);
      }
      return TronExamForumApi(client).fetchExam(widget.examId);
    });
  }

  String get _effectiveCourseId {
    if (widget.courseId.isNotEmpty && widget.courseId != '0') {
      return widget.courseId;
    }
    final detail = _exam.data;
    if (detail != null && detail.courseId > 0) {
      return detail.courseId.toString();
    }
    return widget.courseId;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('测验与考试'),
        actions: <Widget>[
          IconButton(
            tooltip: '在网页中打开',
            icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 20),
            onPressed: _openWeb,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _exam,
        builder: (context, _) => _body(),
      ),
    );
  }

  Widget _body() {
    final p = context.palette;
    final detail = _exam.data;
    if (_exam.loading) {
      return const Center(child: AsyncStateView(loading: true));
    }
    if (_exam.error != null || detail == null) {
      return Center(
        child: AuthAwareErrorState(
          // detail 为 null 但没抛异常时，不能写成「暂无数据」——
          // 这是「没取到」，用户看到「暂无」会以为这场考试没有资料
          message: _exam.error ?? '没取到考试详情，请点重试',
          onRetry: _load,
          secondaryLabel: '直接在网页中打开作答',
          onSecondary: _openWeb,
        ),
      );
    }
    return AppScrollList.children(
      maxContentWidth: AppContentWidth.reading,
      padding: AppSpace.listInsets,
      children: <Widget>[
        _header(detail),
        const SizedBox(height: AppSpace.md),
        _infoCard(detail),
        if (detail.description.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          AppCard(
            child: Text(
              detail.description,
              style: const TextStyle(
                fontSize: AppType.subhead,
                height: AppType.lineReading,
              ),
            ),
          ),
        ],
        if (detail.submissions.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          _submissionCard(detail),
        ],
        const SizedBox(height: AppSpace.xl),
        FilledButton.icon(
          onPressed: _openWeb,
          icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 18),
          label: Text(detail.closed ? '在网页中查看' : '去网页作答'),
          style: FilledButton.styleFrom(
            backgroundColor: p.usstRed,
            // 48 是主页面的按钮档位；46 是当年随手写的
            minimumSize: const Size.fromHeight(48),
          ),
        ),
      ],
    );
  }

  Future<void> _openWeb() async {
    final cookies = await TronclassAuth.instance.getMergedCookies();
    final url = TronclassAuth.activityWebUrl(
      courseId: _effectiveCourseId,
      activityId: widget.examId,
      isExam: true,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: widget.courseName.isEmpty ? '测验与考试' : widget.courseName,
          url: url,
          cookies: cookies,
        ),
      ),
    );
    if (mounted) {
      _load();
    }
  }

  Widget _header(TronExamDetail detail) {
    final p = context.palette;
    final color = detail.closed
        ? p.textSecondary
        : (detail.started ? p.usstRedText : p.info);
    return AppCard(
      child: AppDetailHeader(
        title: detail.title,
        subtitle: widget.courseName,
        tags: <Widget>[
          AppTag(detail.status, color: color),
          if (detail.score != null)
            AppTag(
              '得分 ${_num(detail.score)}',
              color: p.successText,
              background: p.successFaint,
            ),
        ],
      ),
    );
  }

  Widget _infoCard(TronExamDetail detail) {
    return AppCard(
      child: Column(
        children: <Widget>[
          _row('开始时间', detail.startAt.isEmpty ? '未公布' : detail.startAt),
          const AppInsetDivider(indent: 0),
          _row('结束时间', detail.endAt.isEmpty ? '未公布' : detail.endAt),
          const AppInsetDivider(indent: 0),
          _row(
            '题目 / 总分',
            '${detail.subjectsCount} 题'
                '${detail.totalPoints == null ? '' : ' · ${_num(detail.totalPoints)} 分'}',
          ),
          const AppInsetDivider(indent: 0),
          _row(
            '作答次数',
            detail.submitTimes > 0
                ? '已提交 ${detail.submittedTimes} / 可提交 ${detail.submitTimes}'
                : '已提交 ${detail.submittedTimes}',
          ),
        ],
      ),
    );
  }

  Widget _submissionCard(TronExamDetail detail) {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AppCardTitle('提交记录', count: '${detail.submissions.length} 次'),
          const SizedBox(height: AppSpace.snug),
          for (var i = 0; i < detail.submissions.length; i++) ...<Widget>[
            if (i > 0) const AppInsetDivider(indent: 0, height: 18),
            Row(
              children: <Widget>[
                Text(
                  '第 ${i + 1} 次',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpace.snug),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        detail.submissions[i].methodText.isEmpty
                            ? '已提交'
                            : detail.submissions[i].methodText,
                        style: const TextStyle(fontSize: AppType.subhead),
                      ),
                      if (detail.submissions[i].submittedAt.isNotEmpty)
                        Text(
                          detail.submissions[i].submittedAt,
                          style: TextStyle(
                            fontSize: AppType.caption2,
                            color: p.textSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                Text(
                  detail.submissions[i].score == null
                      ? '—'
                      : '${_num(detail.submissions[i].score)} 分',
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    final p = context.palette;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: AppType.subhead),
            ),
          ),
        ],
      ),
    );
  }

  static String _num(double? value) {
    if (value == null) return '—';
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(1);
  }
}
