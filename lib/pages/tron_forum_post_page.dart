import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_spinner.dart';
import '../data/app_exception.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/lms/exam_forum_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../widgets/app_scroll_list.dart';

/// 讨论发言页：发一条新话题。
class TronForumPostPage extends StatefulWidget {
  const TronForumPostPage({
    super.key,
    required this.courseId,
    required this.activityId,
    required this.courseName,
  });

  final String courseId;
  final String activityId;
  final String courseName;

  @override
  State<TronForumPostPage> createState() => _TronForumPostPageState();
}

class _TronForumPostPageState extends State<TronForumPostPage> {
  final TextEditingController _title = TextEditingController();
  final TextEditingController _content = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _title.addListener(_refresh);
    _content.addListener(_refresh);
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  bool get _canSubmit =>
      _title.text.trim().isNotEmpty && _content.text.trim().isNotEmpty;

  Future<void> _submit() async {
    final title = _title.text.trim();
    final content = _content.text.trim();
    if (content.isEmpty || title.isEmpty || _submitting) {
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) {
        // 抛 AppException：下面的 catch 只认它的 message
        throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后发言');
      }
      await TronExamForumApi(client).createTopic(
        courseId: widget.courseId,
        activityId: widget.activityId,
        title: title,
        content: content,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          // 数据层已经写好人话（登录失效 / 网络 / 找不到分类），别再压成一句
          _error = e is AppException ? e.message : '发言失败，请稍后重试';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('发言'),
        actions: <Widget>[
          TextButton(
            onPressed: (_submitting || !_canSubmit) ? null : _submit,
            child: _submitting
                ? const AppSpinner.inline()
                : Text(
                    '发布',
                    style: TextStyle(
                      color: _canSubmit ? p.usstRedText : p.textSecondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ],
      ),
      body: AppScrollList.children(
        maxContentWidth: AppContentWidth.form,
        padding: AppSpace.listInsets,
        children: <Widget>[
          Text(
            widget.courseName,
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.snug),
          _field(controller: _title, hint: '标题（必填）', maxLines: 1),
          const SizedBox(height: AppSpace.snug),
          _field(
            controller: _content,
            hint: '说点什么…',
            maxLines: 10,
            autofocus: true,
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpace.snug),
            Text(
              _error!,
              style: TextStyle(
                fontSize: AppType.footnote,
                color: p.usstRedText,
              ),
            ),
          ],
          const SizedBox(height: AppSpace.lg),
          FilledButton(
            onPressed: (_submitting || !_canSubmit) ? null : _submit,
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              minimumSize: const Size.fromHeight(46),
            ),
            child: const Text('发布'),
          ),
          const SizedBox(height: AppSpace.snug),
          Text(
            '发布后会出现在这门课的讨论里，所有选课同学可见。',
            style: TextStyle(
              fontSize: AppType.caption1,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String hint,
    required int maxLines,
    bool autofocus = false,
  }) {
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.symmetric(
        horizontal: 14,
        vertical: AppSpace.xs,
      ),
      child: TextField(
        controller: controller,
        maxLines: maxLines,
        autofocus: autofocus,
        // `_canSubmit` 是在 build 里算的，而 TextField 改内容只会重建它自己，
        // 不会重建页面。没有这个回调的话，「发布」按钮永远停在禁用状态——
        // 内容都填满了也点不动。
        onChanged: (_) {
          if (mounted) setState(() {});
        },
        textInputAction: maxLines == 1
            ? TextInputAction.next
            : TextInputAction.newline,
        style: const TextStyle(
          fontSize: AppType.body,
          height: AppType.lineLoose,
        ),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: AppType.body, color: p.textSecondary),
          border: InputBorder.none,
        ),
      ),
    );
  }
}
