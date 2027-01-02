import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_tabbed_page.dart';
import '../widgets/app_tabs.dart';
import '../widgets/app_toast.dart';
import '../widgets/attachment_opener.dart';
import '../widgets/app_course_item_card.dart';
import '../widgets/app_disclosure.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/course_download_ui.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/app_exception.dart';
import '../data/attachment_cache.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/bounded_requests.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import '../data/download_prefs.dart';
import '../data/request_guard.dart';
import 'chaoxing_exam_detail_page.dart';
import 'chaoxing_homework_page.dart';
import 'chaoxing_video_page.dart';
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
  String? _chaptersError;
  String? _homeworksError;
  String? _examsError;

  int _tabIndex = 0;
  bool _selecting = false;
  bool _probing = false;
  int _probedCount = 0;
  int _probeTotal = 0;

  final Set<String> _expandedChapters = <String>{};
  final Map<String, List<ChaoxingCourseAttachment>> _chapterAttachments =
      <String, List<ChaoxingCourseAttachment>>{};
  final Set<String> _loadingChapters = <String>{};
  final Set<String> _failedChapters = <String>{};
  final Map<String, Set<String>> _selectedFiles = <String, Set<String>>{};

  String? _openingObjectId;
  String? _singleDownloadKey;

  bool _batchDownloading = false;
  bool _choosingDest = false;
  int _batchDone = 0;
  int _batchTotal = 0;
  String? _batchCancelKey;
  bool _batchCancelled = false;
  final RequestGuard _loadGuard = RequestGuard();

  @override
  void dispose() {
    _loadGuard.invalidate();
    if (_singleDownloadKey != null) AttachmentCache.cancel(_singleDownloadKey!);
    if (_batchCancelKey != null) AttachmentCache.cancel(_batchCancelKey!);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final token = _loadGuard.begin();
    // 重试时必须把 `_units` 清回 null，否则会先显示上一次的空列表而不是转圈
    setState(() {
      _error = null;
      _units = null;
      _chaptersError = null;
      _homeworksError = null;
      _examsError = null;
    });
    try {
      final auth = ChaoxingAuth.instance;
      if (!auth.isLoggedIn) await auth.restore();
      if (!mounted || !_loadGuard.isCurrent(token)) return;
      if (!await auth.ensureSession()) {
        if (!mounted || !_loadGuard.isCurrent(token)) return;
        setState(() => _error = AuthGate.chaoxing.expiredMessage);
        return;
      }
      if (!mounted || !_loadGuard.isCurrent(token)) return;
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
      String? chaptersError;
      String? homeworksError;
      String? examsError;
      try {
        units = await unitsFuture;
      } catch (e) {
        chaptersError = AppException.messageOf(e, fallback: '章节拉取失败，请检查网络后重试');
        debugPrint('[chaoxing] 章节拉取失败: $e');
      }
      try {
        homeworks = await homeworksFuture;
      } catch (e) {
        homeworksError = AppException.messageOf(e, fallback: '作业拉取失败，请检查网络后重试');
        debugPrint('[chaoxing] 作业拉取失败: $e');
      }
      try {
        exams = await examsFuture;
      } catch (e) {
        examsError = AppException.messageOf(e, fallback: '考试拉取失败，请检查网络后重试');
        debugPrint('[chaoxing] 考试拉取失败: $e');
      }
      if (mounted && _loadGuard.isCurrent(token)) {
        setState(() {
          _units = units;
          _homeworks = homeworks;
          _exams = exams;
          _chaptersError = chaptersError;
          _homeworksError = homeworksError;
          _examsError = examsError;
        });
      }
    } catch (e) {
      debugPrint('[chaoxing] 课程详情加载失败: $e');
      if (mounted && _loadGuard.isCurrent(token)) {
        setState(
          () => _error = AppException.messageOf(e, fallback: '学习通数据加载失败，请稍后重试'),
        );
      }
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
    final units = _units;
    final hasChapters = units != null && units.isNotEmpty;
    return AppTabbedPage(
      title: widget.courseName,
      onTabChanged: (index) {
        if (!mounted) return;
        setState(() {
          _tabIndex = index;
          if (index != 0 && _selecting && !_batchDownloading) {
            _selecting = false;
            _selectedFiles.clear();
          }
        });
      },
      actions: _tabIndex == 0 && hasChapters
          ? <Widget>[
              if (_selecting)
                TextButton(
                  onPressed: _batchDownloading ? null : _exitSelecting,
                  child: const Text('取消'),
                )
              else
                IconButton(
                  tooltip: '多选下载',
                  icon: const Icon(
                    PhosphorIconsRegular.downloadSimple,
                    size: 20,
                  ),
                  onPressed: _enterSelecting,
                ),
            ]
          : null,
      bottomNavigationBar: _selecting && _tabIndex == 0 && hasChapters
          ? _buildSelectionBar(units)
          : null,
      tabs: <Widget>[
        AppTabLabel('章节', count: _chapterCount),
        AppTabLabel('作业', count: _homeworks.length),
        AppTabLabel('考试', count: _exams.length),
      ],
      children: <Widget>[_chapterList(), _homeworkList(), _examList()],
    );
  }

  /// 空状态 vs 拉取失败：两者绝不能长一样。
  //
  // 走统一的三态组件：失败态用 AuthAwareErrorState（学习通的"未登录/失效"
  // 会被识别成"去登录"，而不是让人对着「重试」点一万次）。
  Widget _emptyOrFailed({required String? error, required String emptyText}) {
    if (error == null) return AsyncStateView(emptyText: emptyText);
    return AuthAwareErrorState(message: error, onRetry: _load);
  }

  static bool _isVideoAttachment(ChaoxingCourseAttachment attachment) {
    if (attachment.isVideo) return true;
    final lower = attachment.name.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.flv') ||
        lower.endsWith('.wmv') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.rmvb') ||
        lower.endsWith('.mpg') ||
        lower.endsWith('.mpeg') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m4v');
  }

  static String _fileTypeLabel(String name) {
    final lower = name.toLowerCase();
    if (lower.endsWith('.pdf')) return 'PDF';
    if (lower.endsWith('.ppt') || lower.endsWith('.pptx')) return 'PPT';
    if (lower.endsWith('.doc') || lower.endsWith('.docx')) return 'DOC';
    return 'FILE';
  }

  List<ChaoxingCourseAttachment> _downloadableOf(String chapterId) {
    final list = _chapterAttachments[chapterId];
    if (list == null) return const <ChaoxingCourseAttachment>[];
    return list.where((a) => !_isVideoAttachment(a)).toList();
  }

  void _enterSelecting() {
    setState(() {
      _selecting = true;
      _selectedFiles.clear();
    });
    unawaited(_probeMissingChapters());
  }

  void _exitSelecting() {
    setState(() {
      _selecting = false;
      _selectedFiles.clear();
    });
  }

  Future<void> _probeMissingChapters() async {
    final units = _units;
    if (units == null || _probing) return;
    final missing = <String>[
      for (final unit in units)
        for (final chapter in unit.chapters)
          if (!_chapterAttachments.containsKey(chapter.id)) chapter.id,
    ];
    if (missing.isEmpty) return;

    final client = ChaoxingAuth.instance.client;
    if (client == null) return;
    final api = ChaoxingCourseDetailApi(client);

    setState(() {
      _probing = true;
      _probedCount = 0;
      _probeTotal = missing.length;
    });
    try {
      await mapWithConcurrency<String, void>(missing, (chapterId) async {
        try {
          final list = await api.fetchAttachments(widget.course, chapterId);
          if (!mounted) return;
          setState(() {
            _chapterAttachments[chapterId] = list;
            _failedChapters.remove(chapterId);
          });
        } catch (_) {
          if (!mounted) return;
          setState(() => _failedChapters.add(chapterId));
        } finally {
          if (mounted) {
            setState(() => _probedCount++);
          }
        }
      }, limit: 4);
    } finally {
      if (mounted) {
        setState(() => _probing = false);
      }
    }
  }

  Widget _buildSelectionBar(List<ChaoxingChapterUnit> units) {
    final downloadableChapters = <ChaoxingChapter>[
      for (final unit in units)
        for (final chapter in unit.chapters)
          if (_downloadableOf(chapter.id).isNotEmpty) chapter,
    ];
    var selectedCount = 0;
    var totalBytes = 0;
    var allSelected = downloadableChapters.isNotEmpty;
    for (final chapter in downloadableChapters) {
      final docs = _downloadableOf(chapter.id);
      final chosen = _selectedFiles[chapter.id] ?? const <String>{};
      if (chosen.length != docs.length) {
        allSelected = false;
      }
      for (final doc in docs) {
        if (chosen.contains(doc.objectId)) {
          selectedCount++;
          totalBytes += doc.size;
        }
      }
    }
    return CourseSelectionBar(
      selectedCount: selectedCount,
      totalCount: downloadableChapters.length,
      allSelected: allSelected,
      totalBytes: totalBytes,
      probing: _probing,
      probedCount: _probedCount,
      probeTotal: _probeTotal,
      downloading: _batchDownloading,
      downloadedCount: _batchDone,
      downloadTotal: _batchTotal,
      onToggleAll: () => setState(() {
        if (allSelected) {
          _selectedFiles.clear();
        } else {
          for (final chapter in downloadableChapters) {
            _selectedFiles[chapter.id] = _downloadableOf(chapter.id)
                .map((e) => e.objectId)
                .toSet();
          }
        }
      }),
      onDownload: () => _startBatchDownload(units),
      onCancelDownload: () {
        _batchCancelled = true;
        if (_batchCancelKey != null) {
          AttachmentCache.cancel(_batchCancelKey!);
        }
      },
    );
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
      return _emptyOrFailed(error: _chaptersError, emptyText: '暂无章节');
    }
    return AppDisclosureList(
      scrollToTop: true,
      itemCount: units.length,
      itemBuilder: (context, i) {
        final unit = units[i];
        // 分区卡和行都和一网畅学课程详情共用（app_disclosure.dart）：
        // 序号方块 + 标题 + 「N 个章节」+ 翻转箭头，行尾留给各自的元信息。
        return AppDisclosureSection(
          index: i + 1,
          title: unit.title,
          countLabel: '${unit.chapters.length} 个章节',
          expanded: _selecting ? true : null,
          children: <Widget>[
            for (final chapter in unit.chapters)
              _buildChapterRow(context, chapter),
          ],
        );
      },
    );
  }

  Widget _buildChapterRow(BuildContext context, ChaoxingChapter chapter) {
    final p = context.palette;
    if (_selecting) {
      final loaded = _chapterAttachments.containsKey(chapter.id);
      final docs = _downloadableOf(chapter.id);
      final hasDocs = docs.isNotEmpty;
      final selectedIds = _selectedFiles[chapter.id] ?? const <String>{};
      final allChecked = hasDocs && selectedIds.length == docs.length;
      final partial = hasDocs && selectedIds.isNotEmpty && !allChecked;
      final meta = !loaded
          ? (_probing ? '检查中' : null)
          : !hasDocs
          ? '无可下载'
          : docs.length > 1 && selectedIds.isNotEmpty
          ? '已选 ${selectedIds.length}/${docs.length}'
          : docs.length > 1
          ? '${docs.length} 个文件'
          : _fileTypeLabel(docs.single.name);

      return AppDisclosureRow(
        number: chapter.number,
        title: chapter.title,
        meta: meta,
        enabled: (!loaded || hasDocs) && !_batchDownloading,
        showChevron: docs.length > 1,
        leading: Icon(
          allChecked
              ? PhosphorIconsFill.checkSquare
              : partial
              ? PhosphorIconsFill.minusSquare
              : PhosphorIconsRegular.square,
          size: 20,
          color: loaded && !hasDocs
              ? p.textMuted
              : (allChecked || partial)
              ? p.usstRedText
              : p.textSecondary,
        ),
        onTap: () => _onSelectChapterTap(chapter),
      );
    }

    final isOpen = _expandedChapters.contains(chapter.id);
    return AppDisclosureRow(
      number: chapter.number,
      title: chapter.title,
      expandable: true,
      expanded: isOpen,
      // 学完的章节给一个绿色勾，没学完给灰色空心圆——比原来用琥珀色
      // 「未完成」更安静，一排下去不会满屏黄点。
      statusIcon: Icon(
        chapter.completed
            ? PhosphorIconsFill.checkCircle
            : PhosphorIconsRegular.circle,
        size: 16,
        color: chapter.completed ? p.success : p.borderStrong,
      ),
      expandedChild: _chapterExpandedContent(chapter),
      onTap: () => _toggleChapter(chapter),
    );
  }

  void _toggleChapter(ChaoxingChapter chapter) {
    final willOpen = !_expandedChapters.contains(chapter.id);
    setState(() {
      if (willOpen) {
        _expandedChapters.add(chapter.id);
      } else {
        _expandedChapters.remove(chapter.id);
      }
    });
    if (willOpen &&
        !_chapterAttachments.containsKey(chapter.id) &&
        !_loadingChapters.contains(chapter.id)) {
      unawaited(_loadChapterAttachments(chapter.id));
    }
  }

  Future<void> _loadChapterAttachments(String chapterId) async {
    setState(() {
      _loadingChapters.add(chapterId);
      _failedChapters.remove(chapterId);
    });
    try {
      final auth = ChaoxingAuth.instance;
      if (!auth.isLoggedIn) await auth.restore();
      if (!await auth.ensureSession()) {
        if (mounted) setState(() => _failedChapters.add(chapterId));
        return;
      }
      final client = auth.client;
      if (client == null) {
        if (mounted) setState(() => _failedChapters.add(chapterId));
        return;
      }
      final list = await ChaoxingCourseDetailApi(client)
          .fetchAttachments(widget.course, chapterId);
      if (!mounted) return;
      setState(() => _chapterAttachments[chapterId] = list);
    } catch (_) {
      if (mounted) setState(() => _failedChapters.add(chapterId));
    } finally {
      if (mounted) setState(() => _loadingChapters.remove(chapterId));
    }
  }

  Widget _chapterExpandedContent(ChaoxingChapter chapter) {
    final p = context.palette;
    final loading = _loadingChapters.contains(chapter.id);
    final failed = _failedChapters.contains(chapter.id);
    final attachments = _chapterAttachments[chapter.id];
    return Padding(
      padding: EdgeInsets.only(
        left: AppDisclosureSection.rowIndent(context) - AppSpace.md,
        right: AppSpace.sm,
        bottom: AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.md),
              child: Center(child: AppSpinner.inline()),
            )
          else if (failed && attachments == null)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.xs,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '章节内容加载失败',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _loadChapterAttachments(chapter.id),
                    child: const Text('重试'),
                  ),
                ],
              ),
            )
          else if (attachments == null || attachments.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.md,
                vertical: AppSpace.xs,
              ),
              child: Text(
                '这一节没有检测到可下载的课件或视频',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            )
          else
            for (final att in attachments)
              CourseInlineAttachmentTile(
                name: att.name,
                typeLabel: _fileTypeLabel(att.name),
                size: att.size,
                isVideo: _isVideoAttachment(att),
                busy: _openingObjectId == att.objectId,
                onCancel: () {
                  if (_singleDownloadKey != null) {
                    AttachmentCache.cancel(_singleDownloadKey!);
                  }
                },
                onTap: () => _openAttachment(att),
              ),
        ],
      ),
    );
  }

  Future<void> _openAttachment(ChaoxingCourseAttachment attachment) async {
    if (_openingObjectId != null) return;
    setState(() => _openingObjectId = attachment.objectId);
    try {
      final client = ChaoxingAuth.instance.client;
      if (client == null) {
        AppToast.show(context, AuthGate.chaoxing.expiredMessage);
        return;
      }
      final yun = await ChaoxingCourseDetailApi(client)
          .fetchYunFile(attachment.objectId);
      if (!mounted) return;

      if (_isVideoAttachment(attachment)) {
        final stream = yun?.streamUrl ?? '';
        if (stream.isEmpty) {
          AppToast.show(context, '这个视频暂时没有可播放地址');
          return;
        }
        await Navigator.of(context).push(
          appRoute<void>(
            (_) => ChaoxingVideoPage(title: attachment.name, url: stream),
          ),
        );
        return;
      }

      final resolved = _resolveDocumentDownload(attachment, yun);
      if (resolved == null) {
        AppToast.show(context, '这个附件暂时没有可用的下载地址');
        return;
      }
      _singleDownloadKey = AttachmentCache.key(
        source: 'chaoxing',
        account: JwglAuth.instance.savedUsername,
        attachmentId:
            '${widget.course.courseId}:${widget.course.classId}:${attachment.objectId}',
        version: '${attachment.size}:${resolved.isPdf}',
      );
      final target = Uri.parse(resolved.remote);
      final downloader = CasClient(initialCookies: client.jar.cookies);
      final path = await AttachmentCache.download(
        key: _singleDownloadKey!,
        name: resolved.cacheName,
        receive: (path, token) => downloader.downloadFile(
          target.scheme == 'http' ? target.replace(scheme: 'https') : target,
          path,
          cancelToken: token,
        ),
      );
      _singleDownloadKey = null;
      if (!mounted) return;
      await AttachmentPreview.openLocal(
        context,
        name: attachment.name,
        path: path,
        forcePdf: resolved.isPdf,
        externalMessageSuffix: '视频或特殊格式建议使用对应播放器/Office 打开。',
      );
    } catch (_) {
      if (mounted) AppToast.show(context, '打开附件失败，请稍后重试');
    } finally {
      _singleDownloadKey = null;
      if (mounted) setState(() => _openingObjectId = null);
    }
  }

  ({bool isPdf, String remote, String cacheName})? _resolveDocumentDownload(
    ChaoxingCourseAttachment attachment,
    ChaoxingYunFile? yun,
  ) {
    final lowerName = attachment.name.toLowerCase();
    final isPdf =
        lowerName.endsWith('.pdf') || (yun?.pdfUrl.isNotEmpty ?? false);
    final cacheName = isPdf && !lowerName.endsWith('.pdf')
        ? '${attachment.name}.pdf'
        : attachment.name;
    var remote = isPdf ? yun?.pdfUrl : yun?.downloadUrl;
    if (remote == null || remote.isEmpty) {
      remote = yun?.pdfUrl.isNotEmpty == true ? yun!.pdfUrl : yun?.downloadUrl;
    }
    if (remote == null || remote.isEmpty) return null;
    return (isPdf: isPdf, remote: remote, cacheName: cacheName);
  }

  Future<void> _onSelectChapterTap(ChaoxingChapter chapter) async {
    if (!_chapterAttachments.containsKey(chapter.id)) {
      await _loadChapterAttachments(chapter.id);
      if (!mounted) return;
    }
    final docs = _downloadableOf(chapter.id);
    if (docs.isEmpty) return;
    if (docs.length == 1) {
      final doc = docs.single;
      setState(() {
        final current = _selectedFiles[chapter.id];
        if (current != null && current.contains(doc.objectId)) {
          _selectedFiles.remove(chapter.id);
        } else {
          _selectedFiles[chapter.id] = <String>{doc.objectId};
        }
      });
      return;
    }
    final picked = await showMultiFilePickerSheet(
      context,
      title: chapter.title,
      items: <CourseDownloadItem>[
        for (final doc in docs)
          CourseDownloadItem(
            id: doc.objectId,
            name: doc.name,
            size: doc.size,
            typeLabel: _fileTypeLabel(doc.name),
          ),
      ],
      initialSelectedIds: _selectedFiles[chapter.id] ?? const <String>{},
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (picked.isEmpty) {
        _selectedFiles.remove(chapter.id);
      } else {
        _selectedFiles[chapter.id] = picked;
      }
    });
  }

  Future<void> _startBatchDownload(List<ChaoxingChapterUnit> units) async {
    if (_batchDownloading || _choosingDest) return;
    final queue = <ChaoxingCourseAttachment>[];
    for (final unit in units) {
      for (final chapter in unit.chapters) {
        final chosen = _selectedFiles[chapter.id];
        if (chosen == null || chosen.isEmpty) continue;
        for (final doc in _downloadableOf(chapter.id)) {
          if (chosen.contains(doc.objectId)) {
            queue.add(doc);
          }
        }
      }
    }
    if (queue.isEmpty) return;

    _choosingDest = true;
    final DownloadDestination? dest;
    try {
      dest = await ensureDownloadDestination(context);
    } finally {
      _choosingDest = false;
    }
    if (dest == null || !mounted || _batchDownloading) return;

    setState(() {
      _batchDownloading = true;
      _batchDone = 0;
      _batchTotal = queue.length;
      _batchCancelled = false;
      _batchCancelKey = null;
    });

    var okCount = 0;
    var failCount = 0;
    var exportedCount = 0;
    try {
      final client = ChaoxingAuth.instance.client;
      if (client == null) {
        if (mounted) AppToast.show(context, AuthGate.chaoxing.expiredMessage);
        return;
      }
      final api = ChaoxingCourseDetailApi(client);
      final downloader = CasClient(initialCookies: client.jar.cookies);
      for (final doc in queue) {
        if (_batchCancelled || !mounted) break;
        try {
          final yun = await api.fetchYunFile(doc.objectId);
          if (_batchCancelled || !mounted) break;
          final resolved = _resolveDocumentDownload(doc, yun);
          if (resolved == null) {
            failCount++;
          } else {
            final key = AttachmentCache.key(
              source: 'chaoxing',
              account: JwglAuth.instance.savedUsername,
              attachmentId:
                  '${widget.course.courseId}:${widget.course.classId}:${doc.objectId}',
              version: '${doc.size}:${resolved.isPdf}',
            );
            _batchCancelKey = key;
            final target = Uri.parse(resolved.remote);
            final path = await AttachmentCache.download(
              key: key,
              name: resolved.cacheName,
              receive: (path, token) => downloader.downloadFile(
                target.scheme == 'http'
                    ? target.replace(scheme: 'https')
                    : target,
                path,
                cancelToken: token,
              ),
            );
            okCount++;
            if (_batchCancelled || !mounted) break;
            if (dest == DownloadDestination.systemDownloads) {
              final exported = await exportToSystemDownloads(
                sourcePath: path,
                courseName: widget.courseName,
                fileName: resolved.cacheName,
              );
              if (exported) exportedCount++;
            }
          }
        } catch (_) {
          if (_batchCancelled) break;
          failCount++;
        }
        if (mounted) {
          setState(() => _batchDone++);
        }
      }
    } finally {
      if (mounted) {
        setState(() {
          _batchDownloading = false;
          _batchCancelKey = null;
          if (!_batchCancelled) {
            _selecting = false;
            _selectedFiles.clear();
          }
        });
      }
    }

    if (!mounted) return;
    if (_batchCancelled) {
      AppToast.show(context, '已取消下载（已完成 $okCount 个）');
      return;
    }
    final suffix =
        dest == DownloadDestination.systemDownloads && exportedCount > 0
        ? '，已导出到系统下载目录'
        : '';
    final failText = failCount > 0 ? '，$failCount 个失败' : '';
    AppToast.show(context, '已下载 $okCount 个文件$suffix$failText');
  }

  Widget _homeworkList() {
    final p = context.palette;
    if (_error != null) {
      return AuthAwareErrorState(message: _error!, onRetry: _load);
    }
    if (_units == null) {
      return const Center(child: AppSpinner());
    }
    if (_homeworks.isEmpty) {
      return _emptyOrFailed(error: _homeworksError, emptyText: '暂无作业');
    }
    return AppScrollList(
      maxContentWidth: AppContentWidth.standard,
      scrollToTop: true,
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
          statusColor: _workStatusColor(p, work),
          time: work.deadline,
          onTap: () => Navigator.of(context)
              .push(appRoute<void>((_) => ChaoxingHomeworkPage(work: work))),
        );
      },
    );
  }

  static Color _workStatusColor(AppPalette p, ChaoxingWork work) {
    final s = work.statusText;
    if (work.score.isNotEmpty ||
        s.contains('已交') ||
        s.contains('已完成') ||
        s.contains('已批阅') ||
        s.contains('待批阅') ||
        s.contains('已提交')) {
      return p.successText;
    }
    if (s.contains('已过期') ||
        s.contains('已结束') ||
        s.contains('已截止') ||
        s.contains('已逾期')) {
      return p.textSecondary;
    }
    return p.usstRedText;
  }

  Widget _examList() {
    final p = context.palette;
    if (_error != null) {
      return AuthAwareErrorState(message: _error!, onRetry: _load);
    }
    if (_units == null) {
      return const Center(child: AppSpinner());
    }
    if (_exams.isEmpty) {
      return _emptyOrFailed(error: _examsError, emptyText: '暂无考试');
    }
    return AppScrollList(
      maxContentWidth: AppContentWidth.standard,
      scrollToTop: true,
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
          // 已结束/已完成/已过期的不再抢红：和待办保持同一口径（进行中/待考才红）
          statusColor: exam.isFinishedOrExpired()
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
