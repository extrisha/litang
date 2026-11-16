import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../widgets/app_toast.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/attachment_cache.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/lms/course_detail_api.dart';
import '../data/lms/homework_api.dart';
import '../data/lms/todo_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_tabs.dart';
import 'homework_page.dart';
import 'tron_content_page.dart';
import 'tron_exam_detail_page.dart';
import 'tron_forum_detail_page.dart';
import '../widgets/app_spinner.dart';

/// 一网畅学课程详情（原生页面）。
class TronCourseDetailPage extends StatefulWidget {
  const TronCourseDetailPage({
    super.key,
    required this.courseName,
    required this.courseId,
  });

  final String courseName;
  final String courseId;

  @override
  State<TronCourseDetailPage> createState() => _TronCourseDetailPageState();
}

class _TronCourseDetailPageState extends State<TronCourseDetailPage> {
  TronCourseDetail? _detail;
  String? _error;
  bool _loading = true;
  int? _openingAttachmentId;
  String? _downloadKey;

  @override
  void dispose() {
    if (_downloadKey != null) AttachmentCache.cancel(_downloadKey!);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) {
        setState(() => _error = AuthGate.jwgl.message);
        return;
      }
      final detail = await TronCourseDetailApi(client).fetch(widget.courseId);
      if (mounted) setState(() => _detail = detail);
    } catch (_) {
      if (mounted) setState(() => _error = '课程详情拉取失败');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.courseName)),
        body: const Center(child: AppSpinner()),
      );
    }
    if (_error != null || detail == null) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.courseName)),
        body: Center(
          child: AuthAwareErrorState(
            // detail 为 null 但没抛异常时，不能写成「暂无数据」——
            // 这是「没取到」，用户看到「暂无」会以为这门课没有资料
            message: _error ?? '没取到课程详情，请点重试',
            onRetry: _load,
          ),
        ),
      );
    }

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.courseName, overflow: TextOverflow.ellipsis),
          bottom: TabBar(
            // 选中色/指示条来自 tabBarTheme，页面不再各写一遍。
            // 5 个 Tab 平分屏宽，标签必须能在空间不够时整体缩小而不是丢字，
            // 所以统一用 AppTabLabel（FittedBox + 收窄的 labelPadding）。
            tabs: <Widget>[
              AppTabLabel('章节', count: detail.chapters.length),
              AppTabLabel('公告', count: detail.announcements.length),
              AppTabLabel('作业', count: detail.homeworks.length),
              AppTabLabel('测试', count: detail.exams.length),
              AppTabLabel('讨论', count: detail.discussions.length),
            ],
          ),
        ),
        body: TabBarView(
          children: <Widget>[
            _chapterList(detail.chapters, detail.modules),
            _announcementList(detail.announcements),
            _homeworkList(detail.homeworks),
            _examList(detail.exams),
            _discussionList(detail.discussions),
          ],
        ),
      ),
    );
  }

  Widget _empty(String text) {
    return Center(
      child: Text(
        text,
        style: TextStyle(
          color: context.palette.textSecondary,
          fontSize: AppType.subhead,
        ),
      ),
    );
  }

  Widget _chapterList(
    List<TronCourseChapter> items,
    Map<String, String> modules,
  ) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无课程内容');
    final groups = <String, List<TronCourseChapter>>{};
    for (final item in items) {
      final key = item.moduleId.isEmpty
          ? '__single_${item.title}'
          : item.moduleId;
      groups.putIfAbsent(key, () => <TronCourseChapter>[]).add(item);
    }
    final entries = groups.entries.toList();
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 20),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final list = entries[i].value;
        if (list.length == 1) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _chapterItem(list.first),
          );
        }
        return AppCard(
          margin: const EdgeInsets.only(bottom: AppSpace.sm),
          // ExpansionTile 自带行内边距，卡片再给 16 会双重内缩
          padding: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          child: ExpansionTile(
            initiallyExpanded: i == 0,
            // 展开动画与学习通课程详情、AppMotion 同一档
            expansionAnimationStyle: AnimationStyle(
              duration: AppMotion.of(context, AppMotion.quick),
              curve: AppMotion.standard,
            ),
            // 箭头用次要色（M3 默认给 primary，红箭头和别处的 chevron 不一类）
            iconColor: p.textSecondary,
            collapsedIconColor: p.textSecondary,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text(
              modules[entries[i].key] ?? '模块 ${i + 1}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.body,
                fontWeight: FontWeight.w600,
              ),
            ),
            subtitle: Text(
              '${list.length} 项内容',
              style: TextStyle(
                fontSize: AppType.caption2,
                color: p.textSecondary,
              ),
            ),
            children: <Widget>[
              for (final item in list)
                ListTile(
                  dense: true,
                  title: Text(
                    item.title,
                    style: const TextStyle(fontSize: AppType.subhead),
                  ),
                  trailing: AppTag(item.typeLabel, color: p.info),
                  onTap: () => _openContent(context, item),
                ),
            ],
          ),
        );
      },
    );
  }

  void _openContent(BuildContext context, TronCourseChapter item) {
    if (item.activityId.isEmpty) {
      _showContent(item.title, item.description);
      return;
    }
    Navigator.of(context).push(
      appRoute<void>(
        (_) => TronContentPage(
          courseName: widget.courseName,
          activityId: item.activityId,
          title: item.title,
        ),
      ),
    );
  }

  Widget _chapterItem(TronCourseChapter item) {
    final p = context.palette;
    // AppCard(onTap:) 自己就是可点卡片（柔光 + 内容内收），
    // 不用再套一层 InkWell——那层水波会被卡片底色挡住
    return AppCard(
      onTap: () => _openContent(context, item),
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AppTag(item.typeLabel, color: p.info),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  item.title,
                  style: const TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          if (item.description.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            Text(
              item.description,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: AppType.footnote,
                height: AppType.lineNormal,
                color: p.textSecondary,
              ),
            ),
          ],
          if (item.publishTime.isNotEmpty) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              item.publishTime,
              style: TextStyle(
                fontSize: AppType.caption2,
                color: p.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _announcementList(List<TronCourseAnnouncement> items) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无公告');
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final item = items[i];
        return AppCard(
          onTap: () => _showContent(item.title, item.content),
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                item.title,
                style: const TextStyle(
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpace.tight),
              Text(
                item.content,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  height: AppType.lineNormal,
                  color: p.textSecondary,
                ),
              ),
              if (item.attachments.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                for (final attachment in item.attachments)
                  _attachmentRow(attachment),
              ],
              if (item.createdAt.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  item.createdAt,
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _attachmentRow(TronAttachment attachment) {
    final p = context.palette;
    final opening = _openingAttachmentId == attachment.id;
    return AppPressable(
      onTap: opening ? null : () => _openAttachment(attachment),
      builder: (context, pressed) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: PressScaleContent(
          pressed: pressed,
          child: Row(
            children: <Widget>[
              Icon(Icons.attach_file, size: 16, color: p.textSecondary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  attachment.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.usstRedText,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${attachment.typeLabel} · ${_sizeLabel(attachment.size)}',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              if (opening)
                IconButton(
                  tooltip: '取消下载',
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: () {
                    if (_downloadKey != null) {
                      AttachmentCache.cancel(_downloadKey!);
                    }
                  },
                )
              else
                Icon(Icons.download_outlined, size: 16, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openAttachment(TronAttachment attachment) async {
    if (_openingAttachmentId != null) return;
    setState(() => _openingAttachmentId = attachment.id);
    try {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) throw Exception('登录已失效');
      final api = HomeworkApi(client);
      _downloadKey = api.attachmentKey(attachment.id, size: attachment.size);
      final path = await api.cachedAttachment(
        attachment.id,
        attachment.name,
        size: attachment.size,
      );
      _downloadKey = null;
      if (!mounted) return;
      final result = await OpenFilex.open(path);
      if (!mounted) return;
      if (result.type != ResultType.done) {
        AppToast.show(
          context,
          '已保存到下载目录：${attachment.name}'
          '${result.message.isEmpty ? '' : '\n${result.message}'}',
        );
      }
    } catch (_) {
      if (mounted) {
        AppToast.show(context, '附件下载失败，请稍后重试');
      }
    } finally {
      _downloadKey = null;
      if (mounted) setState(() => _openingAttachmentId = null);
    }
  }

  String _sizeLabel(int bytes) {
    if (bytes <= 0) return '未知大小';
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  Widget _homeworkList(List<TronCourseHomework> items) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无作业');
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final item = items[i];
        return AppCard(
          onTap: () {
            final id = int.tryParse(widget.courseId) ?? 0;
            Navigator.of(context).push(
              appRoute<void>(
                (_) => HomeworkPage(
                  todo: LmsTodo(
                    id: item.id,
                    courseId: id,
                    title: item.title,
                    courseName: widget.courseName,
                    type: 'homework',
                    deadline: null,
                  ),
                ),
              ),
            );
          },
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.assignment_outlined, size: 18, color: p.info),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              if (item.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.tight),
                Text(
                  item.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    height: AppType.lineNormal,
                    color: p.textSecondary,
                  ),
                ),
              ],
              if (item.deadline.isNotEmpty) ...<Widget>[
                const SizedBox(height: 8),
                Text(
                  '截止 ${item.deadline}',
                  style: TextStyle(
                    fontSize: AppType.caption2,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _examList(List<TronCourseExam> items) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无测试');
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final item = items[i];
        return AppCard(
          onTap: () => Navigator.of(context).push(
            appRoute<void>(
              (_) => TronExamDetailPage(
                courseId: widget.courseId,
                examId: item.id,
                courseName: widget.courseName,
              ),
            ),
          ),
          padding: const EdgeInsets.all(AppSpace.md),
          child: Row(
            children: <Widget>[
              AppIconBadge(
                icon: Icons.assignment_outlined,
                tone: AppIconTone.info,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (item.startAt.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 4),
                      Text(
                        '${item.startAt} ~ ${item.endAt}',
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
                  AppTag(item.status, color: p.usstRedText),
                  if (item.score != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      '${item.score!.toStringAsFixed(0)} 分',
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
        );
      },
    );
  }

  Widget _discussionList(List<TronCourseDiscussion> items) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无讨论');
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpace.snug),
      itemBuilder: (context, i) {
        final item = items[i];
        return AppCard(
          onTap: () => Navigator.of(context).push(
            appRoute<void>(
              (_) => TronForumDetailPage(
                courseId: widget.courseId,
                activityId: item.id,
                title: item.title,
                description: item.description,
                courseName: widget.courseName,
              ),
            ),
          ),
          padding: const EdgeInsets.all(AppSpace.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 18, color: p.textSecondary),
                ],
              ),
              if (item.description.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.tight),
                Text(
                  item.description,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    height: AppType.lineNormal,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  void _showContent(String title, String content) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      // DraggableScrollableSheet 外面再套 Column 会改变高度约束，手柄自己加
      showGrabber: false,
      builder: (context) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.9,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.all(18),
          children: <Widget>[
            const AppSheetGrabber(
              padding: EdgeInsets.only(bottom: AppSpace.sm),
            ),
            Text(
              title,
              style: const TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              content,
              style: const TextStyle(
                fontSize: AppType.subhead,
                height: AppType.lineReading,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
