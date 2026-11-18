import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/file_size.dart';
import '../data/lms/course_detail_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/attachment_opener.dart';
import '../widgets/auth_gate.dart';

/// 一网畅学单个资料/视频活动的原生详情页。
class TronContentPage extends StatefulWidget {
  const TronContentPage({
    super.key,
    required this.courseName,
    required this.activityId,
    required this.title,
  });

  final String courseName;
  final String activityId;
  final String title;

  @override
  State<TronContentPage> createState() => _TronContentPageState();
}

class _TronContentPageState extends State<TronContentPage> {
  final TronAttachmentRunner _attachments = TronAttachmentRunner();
  TronActivityDetail? _detail;
  String? _error;

  @override
  void dispose() {
    _attachments.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) {
        setState(() => _error = AuthGate.jwgl.message);
        return;
      }
      final detail = await TronCourseDetailApi(client)
          .fetchActivity(widget.activityId);
      if (mounted) setState(() => _detail = detail);
    } catch (_) {
      if (mounted) setState(() => _error = '内容加载失败');
    }
  }

  /// 正文：页面 / 链接类活动只有 content 有内容，附件类活动常常只有 description。
  /// 两者相同时只渲染一次，避免重复。
  List<String> get _blocks {
    final detail = _detail;
    if (detail == null) return const <String>[];
    return <String>[
      if (detail.description.isNotEmpty) detail.description,
      if (detail.content.isNotEmpty && detail.content != detail.description)
        detail.content,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
      ),
      body: _error != null
          ? Center(
              child: AuthAwareErrorState(message: _error!, onRetry: _load),
            )
          : detail == null
          ? const Center(child: AppSpinner())
          : ListenableBuilder(
              listenable: _attachments,
              builder: (context, _) => AppScrollList.children(
                scrollToTop: true,
                padding: const EdgeInsets.all(AppSpace.lg),
                children: <Widget>[
                  for (final text in _blocks)
                    AppCard(
                      margin: const EdgeInsets.only(bottom: AppSpace.md),
                      padding: const EdgeInsets.all(AppSpace.md),
                      child: Text(
                        text,
                        style: const TextStyle(
                          fontSize: AppType.subhead,
                          height: AppType.lineReading,
                        ),
                      ),
                    ),
                  if (detail.attachments.isEmpty)
                    Text(
                      '这个内容没有可下载附件',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        color: p.textSecondary,
                      ),
                    )
                  else
                    for (final attachment in detail.attachments)
                      AppCard(
                        margin: const EdgeInsets.only(bottom: AppSpace.sm),
                        // ListTile 自带行内边距，卡片再给 16 会双重内缩
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          leading: AppIconBadge(
                            label: attachment.typeLabel,
                            tone: AppIconTone.info,
                          ),
                          title: Text(
                            attachment.name,
                            style: const TextStyle(fontSize: AppType.subhead),
                          ),
                          subtitle: Text(
                            FileSizeFmt.format(attachment.size),
                            style: TextStyle(
                              fontSize: AppType.caption2,
                              color: p.textSecondary,
                            ),
                          ),
                          trailing: _attachments.isOpening(attachment.id)
                              ? IconButton(
                                  tooltip: '取消下载',
                                  icon: const Icon(Icons.close),
                                  onPressed: _attachments.cancel,
                                )
                              : Icon(
                                  Icons.chevron_right,
                                  size: 20,
                                  color: p.textSecondary,
                                ),
                          onTap: _attachments.openingId == null
                              ? () => _attachments.open(
                                  context,
                                  id: attachment.id,
                                  name: attachment.name,
                                  size: attachment.size,
                                )
                              : null,
                        ),
                      ),
                ],
              ),
            ),
    );
  }
}
