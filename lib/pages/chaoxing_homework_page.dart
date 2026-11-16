import 'package:flutter/material.dart';

import '../widgets/app_toast.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_detail_header.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../services/reminder_service.dart';
import 'homework_submit_page.dart';
import 'simple_web.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_scroll_list.dart';

/// 学习通作业详情（原生），避免 WebView 登录态问题。
class ChaoxingHomeworkPage extends StatefulWidget {
  const ChaoxingHomeworkPage({super.key, required this.work});

  final ChaoxingWork work;

  @override
  State<ChaoxingHomeworkPage> createState() => _ChaoxingHomeworkPageState();
}

class _ChaoxingHomeworkPageState extends State<ChaoxingHomeworkPage> {
  /// 作业详情：缓存没有，纯网络三态
  final AsyncController<ChaoxingWorkDetail> _detail =
      AsyncController<ChaoxingWorkDetail>(fallbackError: '作业详情加载失败');

  bool? _reminderOn;

  @override
  void initState() {
    super.initState();
    _load();
    _loadReminder();
  }

  @override
  void dispose() {
    _detail.dispose();
    super.dispose();
  }

  Future<void> _loadReminder() async {
    final on = await ReminderService.instance.isReminderEnabled(
      'cx:${widget.work.workId}',
    );
    if (mounted) setState(() => _reminderOn = on);
  }

  Future<void> _toggleReminder(bool value) async {
    setState(() => _reminderOn = value);
    await ReminderService.instance.setReminderEnabled(
      'cx:${widget.work.workId}',
      value,
    );
    if (value) {
      await ReminderService.instance.scheduleChaoxingOne(widget.work);
    }
    if (!mounted) return;
    AppToast.show(context, value ? '已开启截止提醒' : '已关闭截止提醒');
  }

  Widget _reminderCard() {
    final p = context.palette;
    final on = _reminderOn;
    return AppCard(
      child: SwitchListTile.adaptive(
        value: on ?? true,
        onChanged: on == null ? null : _toggleReminder,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
        ),
        title: const Text(
          '截止前提醒我',
          style: TextStyle(fontSize: AppType.subhead),
        ),
        subtitle: Text(
          '按「剩余时间」推算，截止前 1 天和 2 小时各提醒一次',
          style: TextStyle(fontSize: AppType.caption2, color: p.textSecondary),
        ),
      ),
    );
  }

  Future<void> _load() async {
    await _detail.run(() async {
      final auth = ChaoxingAuth.instance;
      if (!auth.isLoggedIn && !await auth.ensureSession()) {
        throw AppException(AppFailure.auth, AuthGate.chaoxing.expiredMessage);
      }
      final client = auth.client;
      if (client == null) {
        throw AppException(AppFailure.auth, AuthGate.chaoxing.expiredMessage);
      }
      return client.fetchWorkDetail(widget.work);
    });
  }

  void _openWeb() {
    final client = ChaoxingAuth.instance.client;
    final cookies =
        client?.jar.cookiesForHost('mooc1.chaoxing.com') ?? const <Never>[];
    Navigator.of(context).push(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: widget.work.title,
          url: widget.work.taskUrl,
          cookies: cookies.cast(),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final detail = _detail.data;
    if (detail == null || detail.questions.isEmpty) {
      AppToast.show(context, '没有解析到题目，请用网页版提交');
      return;
    }
    final client = ChaoxingAuth.instance.client;
    if (client == null) {
      AppToast.show(context, AuthGate.chaoxing.expiredMessage);
      return;
    }
    final ok = await Navigator.of(context).push<bool>(
      appRoute<bool>(
        (_) => HomeworkSubmitPage(
          title: widget.work.title,
          subtitle: widget.work.courseName,
          onSubmit: (payload) async {
            final attachments = payload.attachments
                .map(
                  (a) => ChaoxingAttachment(
                    file: a.upload,
                    isVideo: a.isVideo,
                    isFile: a.kind == SubmitKind.file,
                  ),
                )
                .toList();
            await client.submitWorkContent(
              widget.work,
              detail.questions.first,
              text: payload.text,
              attachments: attachments,
              cancelToken: payload.cancelToken,
              onProgress: payload.onProgress,
              onSubmitting: payload.onSubmitting,
            );
          },
        ),
      ),
    );
    if (ok == true && mounted) {
      AppToast.show(context, '作业已提交，等待老师批阅');
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('作业详情')),
      body: ListenableBuilder(
        listenable: _detail,
        builder: (context, _) {
          final detail = _detail.data;
          if (_detail.loading) {
            return const Center(child: AppSpinner());
          }
          if (_detail.error != null || detail == null) {
            return Center(
              child: AuthAwareErrorState(
                message: _detail.error ?? '没取到作业详情，请点重试',
                // 学习通作业详情失败时最实用的是直接去网页版
                onRetry: _openWeb,
              ),
            );
          }
          return _content(detail);
        },
      ),
    );
  }

  Widget _content(ChaoxingWorkDetail detail) {
    final p = context.palette;
    return AppScrollList.children(
      padding: AppSpace.listInsets,
      children: <Widget>[
        AppCard(
          child: AppDetailHeader(
            title: detail.title,
            subtitle: widget.work.courseName,
            extra: detail.info.isEmpty ? null : detail.info,
            tags: <Widget>[
              if (widget.work.score.isNotEmpty)
                AppTag(
                  '得分 ${widget.work.score}',
                  color: p.success,
                  background: p.successFaint,
                  dense: true,
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (!widget.work.finished &&
            !widget.work.expired &&
            ReminderService.parseRemaining(widget.work.deadline) !=
                null) ...<Widget>[_reminderCard(), const SizedBox(height: 12)],
        if (detail.questions.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '没有解析到题目，可点右上角「网页版」查看',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          )
        else
          for (var i = 0; i < detail.questions.length; i++) ...<Widget>[
            _questionCard(i + 1, detail.questions[i]),
            const SizedBox(height: 8),
          ],
        if (detail.hasAnswer) ...<Widget>[
          const SizedBox(height: 12),
          _answerCard(detail),
        ],
        const SizedBox(height: 12),
        if (widget.work.expired)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              '该作业已截止，无法提交',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.textSecondary,
              ),
            ),
          )
        else
          FilledButton.icon(
            onPressed: _submit,
            icon: const Icon(Icons.upload_file, size: 18),
            label: const Text('提交作业'),
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              minimumSize: const Size.fromHeight(46),
            ),
          ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: _openWeb,
            child: const Text(
              '用网页版提交',
              style: TextStyle(fontSize: AppType.footnote),
            ),
          ),
        ),
      ],
    );
  }

  Widget _answerCard(ChaoxingWorkDetail detail) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.check_circle_outline, size: 18, color: p.success),
              const SizedBox(width: 6),
              const Text(
                '我的提交',
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                widget.work.statusText,
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          if (detail.answerText.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              detail.answerText,
              style: const TextStyle(
                fontSize: AppType.footnote,
                height: AppType.lineLoose,
              ),
            ),
          ],
          if (detail.answerImages.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final image in detail.answerImages)
                  AppPressable(
                    tooltip: '查看图片',
                    onTap: () => _previewImage(image),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadius.sm),
                      child: Image.network(
                        image,
                        width: 110,
                        height: 110,
                        fit: BoxFit.cover,
                        // 只按显示尺寸解码（2x 供高 DPI），避免原图整张进内存
                        cacheWidth: 220,
                        headers: const <String, String>{
                          'Referer': 'https://mooc1.chaoxing.com/',
                          'User-Agent': 'Mozilla/5.0',
                        },
                        errorBuilder: (_, _, _) => Container(
                          width: 110,
                          height: 110,
                          color: p.surfaceMuted,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          if (detail.answerFiles.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            for (final file in detail.answerFiles)
              Text(
                file,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: AppType.caption2, color: p.info),
              ),
          ],
        ],
      ),
    );
  }

  void _previewImage(String url) {
    showAppDialog<void>(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: InteractiveViewer(
          child: Image.network(
            url,
            fit: BoxFit.contain,
            headers: const <String, String>{
              'Referer': 'https://mooc1.chaoxing.com/',
              'User-Agent': 'Mozilla/5.0',
            },
            errorBuilder: (_, _, _) => const SizedBox(
              width: 200,
              height: 200,
              child: Center(
                child: Text('图片加载失败', style: TextStyle(color: Colors.white)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _questionCard(int index, ChaoxingQuestion question) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Text(
                '第 $index 题',
                style: const TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (question.type.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.redTint,
                    borderRadius: BorderRadius.circular(AppRadius.micro),
                  ),
                  child: Text(
                    question.type,
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.usstRedText,
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Text(
            question.text,
            style: const TextStyle(
              fontSize: AppType.subhead,
              height: AppType.lineLoose,
            ),
          ),
        ],
      ),
    );
  }
}
