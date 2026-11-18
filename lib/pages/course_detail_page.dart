import 'package:flutter/material.dart';

import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../widgets/attachment_opener.dart';
import '../data/app_exception.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/file_size.dart';
import '../data/lms/course_detail_api.dart';
import '../data/lms/todo_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../data/task_deadline.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_tabs.dart';
import '../widgets/app_tabbed_page.dart';
import '../widgets/async_state.dart';
import '../widgets/app_course_item_card.dart';
import '../widgets/app_disclosure.dart';
import '../widgets/app_scroll_list.dart';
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
  /// 课程详情（5 个 Tab 共用一份数据）
  final AsyncController<TronCourseDetail> _course =
      AsyncController<TronCourseDetail>(fallbackError: '课程详情拉取失败');

  final TronAttachmentRunner _attachments = TronAttachmentRunner();

  @override
  void dispose() {
    _attachments.dispose();
    _course.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _course.run(() async {
      await TronclassAuth.instance.ensureLoggedIn();
      final client = JwglAuth.instance.client;
      if (client == null) {
        throw AppException(AppFailure.auth, AuthGate.jwgl.message);
      }
      return TronCourseDetailApi(client).fetch(widget.courseId);
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _course,
      builder: (context, _) {
        final detail = _course.data;
        if (_course.loading) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.courseName)),
            body: const Center(child: AppSpinner()),
          );
        }
        if (_course.error != null || detail == null) {
          return Scaffold(
            appBar: AppBar(title: Text(widget.courseName)),
            body: Center(
              child: AuthAwareErrorState(
                // detail 为 null 但没抛异常时，不能写成「暂无数据」——
                // 这是「没取到」，用户看到「暂无」会以为这门课没有资料
                message: _course.error ?? '没取到课程详情，请点重试',
                onRetry: _load,
              ),
            ),
          );
        }

        return AppTabbedPage(
          title: widget.courseName,
          // 5 个 Tab 平分屏宽，标签必须能在空间不够时整体缩小而不是丢字，
          // 所以统一用 AppTabLabel（FittedBox + 收窄的 labelPadding）
          tabs: <Widget>[
            AppTabLabel('章节', count: detail.chapters.length),
            AppTabLabel('公告', count: detail.announcements.length),
            AppTabLabel('作业', count: detail.homeworks.length),
            AppTabLabel('测试', count: detail.exams.length),
            AppTabLabel('讨论', count: detail.discussions.length),
          ],
          children: <Widget>[
            _chapterList(detail.chapters, detail.modules),
            _announcementList(detail.announcements),
            _homeworkList(detail.homeworks),
            _examList(detail.exams),
            _discussionList(detail.discussions),
          ],
        );
      },
    );
  }

  Widget _empty(String text) {
    // 空态统一走 AsyncStateView：图标、间距、居中一处定义。
    // 之前这里是「Center + 灰字」，同一个 App 里对"没有"有两种脸。
    return AsyncStateView(emptyText: text);
  }

  Widget _chapterList(
    List<TronCourseChapter> items,
    Map<String, String> modules,
  ) {
    if (items.isEmpty) return _empty('暂无课程内容');
    // 和学习通同一个分组口径：模块 → 章节（moduleId 为空的自己一组）
    final groups = <String, List<TronCourseChapter>>{};
    for (final item in items) {
      final key = item.moduleId.isEmpty
          ? '__single_${item.title}'
          : item.moduleId;
      groups.putIfAbsent(key, () => <TronCourseChapter>[]).add(item);
    }
    final entries = groups.entries.toList();
    // 分区卡、行、列表壳都和学习通课程详情共用（app_disclosure.dart）：
    // 同一个"课程 → 模块 → 章节"在两个平台得是同一个长相。
    return AppDisclosureList(
      scrollToTop: true,
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final list = entries[i].value;
        return AppDisclosureSection(
          index: i + 1,
          title: modules[entries[i].key] ?? '模块 ${i + 1}',
          countLabel: '${list.length} 个章节',
          children: <Widget>[
            for (final item in list)
              AppDisclosureRow(
                title: item.title,
                // 一网畅学的章节常常只有「第1章 …」这种标题，真正的文件在附件里：
                // 有描述用描述，没有描述时副标题就是那个文件名
                subtitle: item.subtitle,
                meta: item.typeLabel,
                onTap: () => _openContent(context, item),
              ),
          ],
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

  Widget _announcementList(List<TronCourseAnnouncement> items) {
    final p = context.palette;
    if (items.isEmpty) return _empty('暂无公告');
    return ListenableBuilder(
      listenable: _attachments,
      builder: (context, _) => AppScrollList(
        scrollToTop: true,
        itemCount: items.length,
        padding: const EdgeInsets.all(AppSpace.lg),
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
                  const SizedBox(height: AppSpace.sm),
                  for (final attachment in item.attachments)
                    _attachmentRow(attachment),
                ],
                if (item.createdAt.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpace.sm),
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
      ),
    );
  }

  Widget _attachmentRow(TronAttachment attachment) {
    final p = context.palette;
    final opening = _attachments.isOpening(attachment.id);
    return AppPressable(
      onTap: opening
          ? null
          : () => _attachments.open(
              context,
              id: attachment.id,
              name: attachment.name,
              size: attachment.size,
            ),
      builder: (context, pressed) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpace.tight),
        child: PressScaleContent(
          pressed: pressed,
          child: Row(
            children: <Widget>[
              Icon(Icons.attach_file, size: 16, color: p.textSecondary),
              const SizedBox(width: AppSpace.tight),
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
              const SizedBox(width: AppSpace.sm),
              Text(
                '${attachment.typeLabel} · '
                '${FileSizeFmt.format(attachment.size, empty: '未知大小')}',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(width: AppSpace.tight),
              if (opening)
                IconButton(
                  tooltip: '取消下载',
                  icon: const Icon(Icons.close, size: 16),
                  onPressed: _attachments.cancel,
                )
              else
                Icon(Icons.download_outlined, size: 16, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _homeworkList(List<TronCourseHomework> items) {
    if (items.isEmpty) return _empty('暂无作业');
    return AppScrollList(
      scrollToTop: true,
      itemCount: items.length,
      padding: const EdgeInsets.all(AppSpace.lg),
      itemBuilder: (context, i) {
        final item = items[i];
        // 和学习通作业页同一张卡（AppCourseItemCard）：标题 / 副标题 /
        // 状态 | 截止。学习通的"状态"来自接口（已交、已批阅），一网畅学没有
        // 交没交的信息，就用倒计时占这一格——位置一致，内容各说各的实话。
        final deadline = TaskDeadline.parse(item.deadline);
        return AppCourseItemCard(
          title: item.title,
          subtitle: item.description,
          status: TaskDeadline.remainingLabel(deadline),
          statusColor: _ddlColor(context, deadline),
          time: item.deadline.isEmpty ? null : '截止 ${item.deadline}',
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
        );
      },
    );
  }

  /// 倒计时颜色：逾期/当天用红、三天内用警示色，其余次要色（和待办卡一致）。
  static Color _ddlColor(BuildContext context, DateTime? deadline) {
    final p = context.palette;
    if (deadline == null) return p.textSecondary;
    final diff = deadline.difference(DateTime.now());
    if (diff.isNegative || diff.inHours < 24) return p.danger;
    if (diff.inDays < 3) return p.warning;
    return p.textSecondary;
  }

  Widget _examList(List<TronCourseExam> items) {
    if (items.isEmpty) return _empty('暂无测试');
    return AppScrollList(
      scrollToTop: true,
      itemCount: items.length,
      padding: const EdgeInsets.all(AppSpace.lg),
      itemBuilder: (context, i) {
        final item = items[i];
        // 和学习通考试页同一张卡：图标块去掉（每张都挂同一个试卷图标 =
        // 没有信息量），状态 | 考试时段各归其位。
        final time = item.startAt.isEmpty
            ? ''
            : '${item.startAt} ~ ${item.endAt}';
        return AppCourseItemCard(
          title: item.title,
          status: item.score == null
              ? item.status
              : '${item.status} · ${item.score!.toStringAsFixed(0)} 分',
          statusColor: _examStatusColor(context, item.status),
          time: time,
          chevron: true,
          onTap: () => Navigator.of(context).push(
            appRoute<void>(
              (_) => TronExamDetailPage(
                courseId: widget.courseId,
                examId: item.id,
                courseName: widget.courseName,
              ),
            ),
          ),
        );
      },
    );
  }

  /// 进行中的考试用品牌红，未开始/已结束用次要色（不抢"正在考"的那一场）
  static Color _examStatusColor(BuildContext context, String status) {
    final p = context.palette;
    return status == '进行中' ? p.usstRedText : p.textSecondary;
  }

  Widget _discussionList(List<TronCourseDiscussion> items) {
    if (items.isEmpty) return _empty('暂无讨论');
    return AppScrollList(
      scrollToTop: true,
      itemCount: items.length,
      padding: const EdgeInsets.all(AppSpace.lg),
      itemBuilder: (context, i) {
        final item = items[i];
        // 和学习通/本页其他条目同一种卡：标题 / 描述 / 回复数 | 箭头。
        // 「N 条回复」接口本来就给了（forum_count），之前解析了却没地方显示。
        return AppCourseItemCard(
          title: item.title,
          subtitle: item.description,
          status: item.replies > 0 ? '${item.replies} 条回复' : '暂无回复',
          time: null,
          chevron: true,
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
        // 正文列表也走全站那个壳：controller 来自 sheet（拖动伸缩靠它）
        builder: (context, controller) => AppScrollList.children(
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
            const SizedBox(height: AppSpace.md),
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
