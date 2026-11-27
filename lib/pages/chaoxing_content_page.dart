import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/attachment_cache.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import '../data/file_size.dart';
import '../data/request_guard.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_toast.dart';
import '../widgets/attachment_opener.dart';
import '../widgets/auth_gate.dart';
import 'chaoxing_video_page.dart';

/// 学习通章节内容：原生附件列表 + PDF/文档预览 + 右上角下载。
class ChaoxingContentPage extends StatefulWidget {
  const ChaoxingContentPage({
    super.key,
    required this.course,
    required this.chapterId,
    required this.title,
  });

  final ChaoxingCourse course;
  final String chapterId;
  final String title;

  @override
  State<ChaoxingContentPage> createState() => _ChaoxingContentPageState();
}

class _ChaoxingContentPageState extends State<ChaoxingContentPage> {
  List<ChaoxingCourseAttachment>? _attachments;
  String? _error;
  String? _openingObjectId;
  String? _downloadKey;
  final RequestGuard _guard = RequestGuard();

  @override
  void dispose() {
    _guard.invalidate();
    if (_downloadKey != null) AttachmentCache.cancel(_downloadKey!);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = _guard.begin();
    setState(() => _error = null);
    try {
      final auth = ChaoxingAuth.instance;
      if (!auth.isLoggedIn) await auth.restore();
      if (!mounted || !_guard.isCurrent(token)) return;
      if (!await auth.ensureSession()) {
        if (!mounted || !_guard.isCurrent(token)) return;
        setState(() => _error = AuthGate.chaoxing.expiredMessage);
        return;
      }
      if (!mounted || !_guard.isCurrent(token)) return;
      final client = auth.client;
      if (client == null) {
        setState(() => _error = AuthGate.chaoxing.expiredMessage);
        return;
      }
      final list = await ChaoxingCourseDetailApi(client)
          .fetchAttachments(widget.course, widget.chapterId);
      if (mounted && _guard.isCurrent(token)) {
        setState(() => _attachments = list);
      }
    } catch (e) {
      debugPrint('[chaoxing] 章节内容加载失败: $e');
      if (mounted && _guard.isCurrent(token)) {
        setState(
          () =>
              _error = AppException.messageOf(e, fallback: '章节内容加载失败，请检查网络后重试'),
        );
      }
    }
  }

  Future<void> _open(ChaoxingCourseAttachment attachment) async {
    if (_openingObjectId != null) return;
    setState(() => _openingObjectId = attachment.objectId);
    try {
      final auth = ChaoxingAuth.instance;
      final client = auth.client;
      if (client == null) {
        throw AppException(AppFailure.auth, AuthGate.chaoxing.expiredMessage);
      }
      final api = ChaoxingCourseDetailApi(client);
      final yun = await api.fetchYunFile(attachment.objectId);

      final lowerName = attachment.name.toLowerCase();
      // 接口直接给了 isVideo 就用它；其余按后缀兜底，避免漏掉 mpg/mov 这类。
      final isVideo =
          attachment.isVideo ||
          lowerName.endsWith('.mp4') ||
          lowerName.endsWith('.flv') ||
          lowerName.endsWith('.wmv') ||
          lowerName.endsWith('.avi') ||
          lowerName.endsWith('.rmvb') ||
          lowerName.endsWith('.mpg') ||
          lowerName.endsWith('.mpeg') ||
          lowerName.endsWith('.mov') ||
          lowerName.endsWith('.m4v');
      if (isVideo) {
        final stream = yun?.streamUrl ?? '';
        if (stream.isEmpty) {
          if (mounted) {
            AppToast.show(context, '这个视频暂时没有可播放地址');
          }
          return;
        }
        if (!mounted) return;
        await Navigator.of(context).push(
          appRoute<void>(
            (_) => ChaoxingVideoPage(title: attachment.name, url: stream),
          ),
        );
        return;
      }
      final isPdf =
          attachment.name.toLowerCase().endsWith('.pdf') ||
          (yun?.pdfUrl.isNotEmpty ?? false);
      final cacheName = isPdf && !lowerName.endsWith('.pdf')
          ? '${attachment.name}.pdf'
          : attachment.name;
      String? path;
      String? remote = isPdf ? yun?.pdfUrl : yun?.downloadUrl;
      if (remote == null || remote.isEmpty) {
        remote = yun?.pdfUrl.isNotEmpty == true
            ? yun!.pdfUrl
            : yun?.downloadUrl;
      }
      if (remote != null && remote.isNotEmpty) {
        _downloadKey = AttachmentCache.key(
          source: 'chaoxing',
          account: JwglAuth.instance.savedUsername,
          attachmentId:
              '${widget.course.courseId}:${widget.course.classId}:${attachment.objectId}',
          version: '${attachment.size}:$isPdf',
        );
        final target = Uri.parse(remote);
        final downloader = CasClient(initialCookies: client.jar.cookies);
        path = await AttachmentCache.download(
          key: _downloadKey!,
          name: cacheName,
          receive: (path, token) => downloader.downloadFile(
            target.scheme == 'http' ? target.replace(scheme: 'https') : target,
            path,
            cancelToken: token,
          ),
        );
        _downloadKey = null;
      }
      if (!mounted) return;

      if (path == null) {
        AppToast.show(context, '这个附件暂时没有可用的下载地址');
        return;
      }
      await AttachmentPreview.openLocal(
        context,
        name: attachment.name,
        path: path,
        forcePdf: isPdf,
        externalMessageSuffix: '视频或特殊格式建议使用对应播放器/Office 打开。',
      );
    } catch (e) {
      debugPrint('[chaoxing] 附件下载失败: $e');
      if (mounted) {
        AppToast.show(
          context,
          AppException.messageOf(e, fallback: '附件下载失败，请稍后重试'),
        );
      }
    } finally {
      _downloadKey = null;
      if (mounted) setState(() => _openingObjectId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final items = _attachments;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, overflow: TextOverflow.ellipsis),
      ),
      body: _error != null
          ? Center(
              child: AuthAwareErrorState(message: _error!, onRetry: _load),
            )
          : items == null
          ? const Center(child: AppSpinner())
          : items.isEmpty
          ? Center(
              child: Text(
                '这个章节没有可下载内容',
                style: TextStyle(color: p.textSecondary),
              ),
            )
          : AppScrollList(
              scrollToTop: true,
              padding: const EdgeInsets.all(AppSpace.lg),
              itemCount: items.length,
              separator: const SizedBox(height: AppSpace.sm),
              itemBuilder: (context, i) {
                final item = items[i];
                final opening = _openingObjectId == item.objectId;
                return AppCard(
                  // ListTile 自带 16 的行内边距，卡片再给 16 会变成 32 的内缩
                  padding: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  onTap: _openingObjectId == null ? () => _open(item) : null,
                  child: ListTile(
                    splashColor: Colors.transparent,
                    leading: const AppIconBadge(
                      icon: Icons.insert_drive_file_outlined,
                    ),
                    title: Text(
                      item.name,
                      style: const TextStyle(fontSize: AppType.subhead),
                    ),
                    subtitle: Text(
                      FileSizeFmt.format(item.size),
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.textSecondary,
                      ),
                    ),
                    trailing: opening
                        ? const AppSpinner.inline()
                        : Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: p.textSecondary,
                          ),
                  ),
                );
              },
            ),
    );
  }
}
