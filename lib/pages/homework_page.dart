import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_detail_header.dart';
import '../widgets/app_routes.dart';
import '../widgets/attachment_opener.dart';
import '../widgets/deadline_reminder_card.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/date_format.dart';
import '../data/lms/homework_api.dart';
import '../data/lms/todo_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../services/reminder_service.dart';
import 'homework_submit_page.dart';
import '../data/lms/exam_forum_api.dart';
import 'simple_web_page.dart';
import 'tron_exam_detail_page.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_scroll_list.dart';

/// 作业详情（原生）：只保留标题、截止时间、状态、说明和附件。
class HomeworkPage extends StatefulWidget {
  const HomeworkPage({super.key, required this.todo});

  final LmsTodo todo;

  @override
  State<HomeworkPage> createState() => _HomeworkPageState();
}

class _HomeworkPageState extends State<HomeworkPage> {
  /// 详情 + 历史提交（提交记录查不到时为空列表，不影响主内容）
  final AsyncController<
    ({HomeworkDetail detail, List<HomeworkSubmission> submissions})
  >
  _loaded =
      AsyncController<
        ({HomeworkDetail detail, List<HomeworkSubmission> submissions})
      >(fallbackError: '作业详情加载失败，请稍后重试');

  HomeworkDetail? get _detail => _loaded.data?.detail;

  List<HomeworkSubmission> get _submissions =>
      _loaded.data?.submissions ?? const <HomeworkSubmission>[];

  final TronAttachmentRunner _attachments = TronAttachmentRunner();

  @override
  void dispose() {
    _attachments.dispose();
    _loaded.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 详情接口里才有准确截止时间（从通知点进来时 widget.todo 可能没有）。
  DateTime? get _deadline => _detail?.deadline ?? widget.todo.deadline;

  Future<void> _load() async {
    // 失败 → 点重试 → 成功：错误由 controller 在每次 run 开始时清掉，
    // 不会出现「detail 有值但 error 还留着」导致重试永远无效
    final ok = await _loaded.run(
      () async {
        if (!await TronclassAuth.instance.ensureLoggedIn()) {
          throw AppException(AppFailure.auth, AuthGate.tron.expiredMessage);
        }
        final client = JwglAuth.instance.client;
        if (client == null) {
          throw AppException(AppFailure.auth, AuthGate.tron.expiredMessage);
        }
        final api = HomeworkApi(client);
        final detail = await api.fetch(widget.todo.id);
        // 历史提交要单独查：接口按课程返回，再按 activity_id 过滤。
        var submissions = const <HomeworkSubmission>[];
        try {
          final all = await api.fetchSubmissions(widget.todo.courseId);
          submissions =
              all.where((s) => s.activityId == widget.todo.id).toList()
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        } catch (_) {
          submissions = const <HomeworkSubmission>[];
        }
        return (detail: detail, submissions: submissions);
      },
      onFailure: _loaded.hasData
          ? (msg) {
              if (mounted) AppToast.show(context, msg);
            }
          : null,
    );

    if (ok ||
        !mounted ||
        _loaded.hasData ||
        _loaded.failure == AppFailure.auth) {
      return;
    }

    // 容错：有些选择题/客观题测试在作业接口里会查不到，试试考试接口；
    // 能查到就无缝替换成测验详情页
    final client = JwglAuth.instance.client;
    if (client == null) return;
    try {
      await TronExamForumApi(client).fetchExam(widget.todo.id);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        appRoute<void>(
          (_) => TronExamDetailPage(
            courseId: widget.todo.courseId.toString(),
            examId: widget.todo.id,
            courseName: widget.todo.courseName,
          ),
        ),
      );
    } catch (_) {
      // 说明既不是普通作业也不是考试接口，或者网络错误：错误态已经由 controller 画好
    }
  }

  int get _effectiveCourseId {
    if (widget.todo.courseId > 0) {
      return widget.todo.courseId;
    }
    return _detail?.courseId ?? 0;
  }

  Future<void> _openWeb() async {
    final cookies = await TronclassAuth.instance.getMergedCookies();
    final isExam = widget.todo.type == 'exam' || widget.todo.type == 'quiz';
    final url = TronclassAuth.activityWebUrl(
      courseId: _effectiveCourseId,
      activityId: widget.todo.id,
      isExam: isExam,
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: widget.todo.courseName.isEmpty
              ? '作业详情'
              : widget.todo.courseName,
          url: url,
          cookies: cookies,
        ),
      ),
    );
    if (mounted) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('作业详情'),
        actions: <Widget>[
          IconButton(
            tooltip: '在网页中打开',
            icon: const Icon(PhosphorIconsRegular.arrowSquareOut, size: 20),
            onPressed: _openWeb,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _loaded,
        builder: (context, _) {
          final detail = _detail;
          if (_loaded.loading && detail == null) {
            return const Center(child: AppSpinner());
          }
          if (detail == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxl),
                child: AuthAwareErrorState(
                  message: _loaded.error ?? '没取到作业详情，请点重试',
                  onRetry: _load,
                  secondaryLabel: '在网页中打开',
                  onSecondary: _openWeb,
                ),
              ),
            );
          }
          return AppScrollList.children(
            maxContentWidth: AppContentWidth.reading,
            padding: AppSpace.listInsets,
            children: <Widget>[
              _header(detail),
              const SizedBox(height: AppSpace.md),
              AppCard(
                padding: const EdgeInsets.all(AppSpace.md),
                child: Row(
                  children: <Widget>[
                    Icon(
                      PhosphorIconsRegular.clock,
                      size: 16,
                      color: p.textSecondary,
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Text(
                      detail.deadline == null
                          ? '截止时间未公布'
                          : '截止 ${DateFmt.mdHm(detail.deadline!)}',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (_deadline != null && !detail.closed) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                DeadlineReminderCard(
                  reminderKey: 'tron:${widget.todo.id}',
                  subtitle: '截止前 1 天和 2 小时各提醒一次',
                  onSchedule: () =>
                      ReminderService.instance.scheduleHomeworkOne(
                        LmsTodo(
                          id: widget.todo.id,
                          courseId: widget.todo.courseId,
                          title: widget.todo.title,
                          courseName: widget.todo.courseName,
                          type: widget.todo.type,
                          deadline: _deadline,
                        ),
                      ),
                ),
              ],
              if (detail.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                _descriptionCard(detail.description),
              ],
              if (detail.attachments.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                _attachmentCard(detail.attachments),
              ],
              if (_submissions.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                _submissionCard(),
              ],
              const SizedBox(height: AppSpace.xl),
              if (detail.closed)
                AppCard(
                  padding: const EdgeInsets.all(AppSpace.md),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        PhosphorIconsRegular.lock,
                        size: 16,
                        color: p.textSecondary,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          '作业已截止，不能再提交了。',
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                FilledButton.icon(
                  onPressed: _submit,
                  icon: const Icon(PhosphorIconsRegular.uploadSimple, size: 18),
                  label: const Text('提交作业'),
                  style: FilledButton.styleFrom(
                    backgroundColor: p.usstRed,
                    minimumSize: const Size.fromHeight(46),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _header(HomeworkDetail detail) {
    final p = context.palette;
    return AppCard(
      child: AppDetailHeader(
        title: detail.title,
        subtitle: widget.todo.courseName,
        tags: <Widget>[
          AppTag(
            detail.submitted ? '已提交' : '未提交',
            color: detail.submitted ? p.successText : p.warningText,
            background: detail.submitted ? p.successFaint : p.warningBg,
          ),
          AppTag(detail.typeLabel, color: p.textSecondary),
          if (detail.closed) AppTag('已截止', color: p.danger),
        ],
      ),
    );
  }

  Widget _descriptionCard(String text) {
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            '作业要求',
            style: TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
          Text(
            text,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: AppType.lineLoose,
            ),
          ),
        ],
      ),
    );
  }

  Widget _attachmentCard(List<HomeworkAttachment> attachments) {
    final p = context.palette;
    return ListenableBuilder(
      listenable: _attachments,
      builder: (context, _) => AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Text(
              '附件',
              style: TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w700,
              ),
            ),
            for (final file in attachments)
              AppPressable(
                borderRadius: BorderRadius.circular(AppRadius.xs),
                onTap: _attachments.openingId == null
                    ? () => _openAttachment(file)
                    : null,
                child: Padding(
                  padding: const EdgeInsets.only(top: AppSpace.sm),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        PhosphorIconsRegular.paperclip,
                        size: 15,
                        color: p.usstRedText,
                      ),
                      const SizedBox(width: AppSpace.tight),
                      Expanded(
                        child: Text(
                          file.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: AppType.footnote),
                        ),
                      ),
                      Text(
                        file.sizeLabel,
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.textSecondary,
                        ),
                      ),
                      if (_attachments.isOpening(file.id))
                        AppPressable.isolateParent(
                          child: IconButton(
                            tooltip: '取消下载',
                            icon: const Icon(PhosphorIconsRegular.x, size: 16),
                            onPressed: _attachments.cancel,
                          ),
                        )
                      else
                        Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 15,
                          color: p.textSecondary,
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final client = JwglAuth.instance.client;
    if (client == null) {
      AppToast.show(context, AuthGate.jwgl.message);
      return;
    }
    final ok = await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => HomeworkSubmitPage(
          title: widget.todo.title,
          subtitle: widget.todo.courseName,
          onSubmit: (payload) async {
            final uploads = payload.attachments.map((a) => a.upload).toList();
            await HomeworkApi(client).submitHomework(
              widget.todo.id,
              uploads,
              comment: payload.text,
              cancelToken: payload.cancelToken,
              onProgress: payload.onProgress,
              onSubmitting: payload.onSubmitting,
            );
          },
        ),
      ),
    );
    if (ok == true && mounted) {
      AppToast.show(context, '作业已提交');
      await _load();
    }
  }

  Widget _submissionCard() {
    final p = context.palette;
    return ListenableBuilder(
      listenable: _attachments,
      builder: (context, _) => AppCard(
        padding: const EdgeInsets.all(AppSpace.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Icon(
                  PhosphorIconsRegular.clockCounterClockwise,
                  size: 16,
                  color: p.usstRedText,
                ),
                const SizedBox(width: AppSpace.tight),
                const Text(
                  '我的提交',
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                Text(
                  '${_submissions.length} 次',
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
            for (var i = 0; i < _submissions.length; i++) ...<Widget>[
              if (i > 0) const AppInsetDivider(indent: 0, height: 20),
              const SizedBox(height: AppSpace.sm),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '第 ${_submissions.length - i} 次 · '
                      '${_submissions[i].createdAt}',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  if (_submissions[i].score != null)
                    Text(
                      '${_submissions[i].score!.toStringAsFixed(1)} 分',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.successText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
              if (_submissions[i].comment.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.tight),
                Text(
                  _submissions[i].comment,
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    height: AppType.lineLoose,
                  ),
                ),
              ],
              for (final file in _submissions[i].attachments)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(
                    PhosphorIconsRegular.file,
                    size: 18,
                    color: p.usstRedText,
                  ),
                  title: Text(
                    file.name,
                    style: const TextStyle(fontSize: AppType.footnote),
                  ),
                  subtitle: file.sizeLabel.isEmpty
                      ? null
                      : Text(
                          file.sizeLabel,
                          style: TextStyle(
                            fontSize: AppType.caption2,
                            color: p.textSecondary,
                          ),
                        ),
                  trailing: _attachments.isOpening(file.id)
                      ? IconButton(
                          tooltip: '取消下载',
                          icon: const Icon(PhosphorIconsRegular.x, size: 16),
                          onPressed: _attachments.cancel,
                        )
                      : Icon(
                          PhosphorIconsRegular.arrowSquareOut,
                          size: 16,
                          color: p.textSecondary,
                        ),
                  onTap: _attachments.openingId == null
                      ? () => _openAttachment(file)
                      : null,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openAttachment(HomeworkAttachment file) => _attachments.open(
    context,
    id: file.id,
    name: file.name,
    size: file.size,
    sizeLabel: file.sizeLabel,
    ensureTronLogin: false,
    confirmBeforeExternal: true,
  );
}
