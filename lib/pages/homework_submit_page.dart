import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:file_selector/file_selector.dart';
import 'package:image_picker/image_picker.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_tile.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/file_size.dart';
import '../data/http/cancel_token.dart';
import '../data/upload_file.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_scroll_list.dart';

/// 附件类型。
enum SubmitKind { image, video, file }

/// 待提交的附件。
class SubmitAttachment {
  const SubmitAttachment({required this.upload, required this.kind});

  final UploadFile upload;
  String get name => upload.name;
  int get length => upload.length;
  final SubmitKind kind;

  bool get isVideo => kind == SubmitKind.video;
}

/// 提交内容（文字 + 附件）。
class SubmitPayload {
  const SubmitPayload({
    required this.text,
    required this.attachments,
    required this.cancelToken,
    required this.onProgress,
    required this.onSubmitting,
  });

  final String text;
  final List<SubmitAttachment> attachments;
  final RequestCancelToken cancelToken;
  final void Function(double) onProgress;
  final VoidCallback onSubmitting;
}

/// 通用作业提交页：文字输入 + 图片/视频附件。
class HomeworkSubmitPage extends StatefulWidget {
  const HomeworkSubmitPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onSubmit,
    this.initialText = '',
  });

  final String title;
  final String subtitle;
  final String initialText;
  final Future<void> Function(SubmitPayload payload) onSubmit;

  @override
  State<HomeworkSubmitPage> createState() => _HomeworkSubmitPageState();
}

class _HomeworkSubmitPageState extends State<HomeworkSubmitPage> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );
  final List<SubmitAttachment> _attachments = <SubmitAttachment>[];
  bool _submitting = false;
  bool _picking = false;
  bool _committing = false;
  double _progress = 0;
  RequestCancelToken? _cancelToken;

  int get _totalBytes => _attachments.fold<int>(0, (sum, a) => sum + a.length);

  void _toast(String message) {
    if (mounted) AppToast.show(context, message);
  }

  /// 统一包一层：选文件/读文件都会抛（权限被拒、SAF 异常、文件已删除…），
  /// 不兜住的话用户点「添加图片」就是毫无反应。
  Future<void> _guardPick(String action, Future<void> Function() body) async {
    if (_picking || _submitting) return;
    setState(() => _picking = true);
    try {
      await body();
    } catch (e) {
      debugPrint('[submit] $action 失败: $e');
      _toast(
        AppMotion.isDesktop
            ? '$action失败，请检查文件是否可读后重试'
            : '$action失败，请检查存储/相册权限后重试',
      );
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  void dispose() {
    if (!_committing) _cancelToken?.cancel('已离开提交页面');
    _controller.dispose();
    super.dispose();
  }

  /// 加图片：先让用户选「拍照」还是「从相册选」。
  ///
  /// 原来只有一个「添加图片」直接开系统相册，想现拍就没路走（`pickMultiImage`
  /// 只开相册）。现在两步：拍照走相机单选，相册仍然支持多选。
  Future<void> _pickImages() async {
    if (AppMotion.isDesktop) {
      final files = await ImagePicker().pickMultiImage(imageQuality: 85);
      if (files.isEmpty || !mounted) return;
      for (var i = 0; i < files.length; i++) {
        await _addFile(files[i], SubmitKind.image);
      }
      if (mounted) setState(() {});
      return;
    }
    final source = await showAppSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: AppSpace.sm),
            AppTile(
              icon: PhosphorIconsRegular.camera,
              title: '拍照',
              onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
            ),
            const AppInsetDivider(indent: AppSpace.lg),
            AppTile(
              icon: PhosphorIconsRegular.images,
              title: '从相册选择',
              onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
            ),
            const SizedBox(height: AppSpace.sm),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;

    if (source == ImageSource.camera) {
      final shot = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
      );
      if (shot == null || !mounted) return;
      await _addFile(shot, SubmitKind.image);
      if (mounted) setState(() {});
      return;
    }

    final files = await ImagePicker().pickMultiImage(imageQuality: 85);
    if (files.isEmpty || !mounted) return;
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      await _addFile(file, SubmitKind.image);
    }
    if (mounted) setState(() {});
  }

  Future<void> _pickVideo() async {
    final file = await ImagePicker().pickVideo(source: ImageSource.gallery);
    if (file == null || !mounted) return;
    await _addFile(file, SubmitKind.video);
    if (mounted) setState(() {});
  }

  Future<void> _pickFiles() async {
    final files = await openFiles(
      acceptedTypeGroups: const <XTypeGroup>[XTypeGroup(label: '文件')],
    );
    if (files.isEmpty || !mounted) return;
    for (final file in files) {
      await _addFile(file, SubmitKind.file);
    }
    if (mounted) setState(() {});
  }

  Future<void> _addFile(XFile file, SubmitKind kind) async {
    final length = await file.length();
    if (!mounted) return;
    final error = UploadFile.selectionError(length, _totalBytes);
    if (error != null) {
      _toast('${file.name}：$error');
      return;
    }
    // Repeated picker taps should not queue the same local file twice.
    if (_attachments.any(
      (a) => a.upload.file.path == file.path && a.length == length,
    )) {
      return;
    }
    _attachments.add(
      SubmitAttachment(
        upload: UploadFile(file: file, name: file.name, length: length),
        kind: kind,
      ),
    );
  }

  Future<void> _submit() async {
    if (_submitting || _picking) return;
    final text = _controller.text.trim();
    if (text.isEmpty && _attachments.isEmpty) {
      AppToast.show(context, '请填写文字或添加附件');
      return;
    }
    final token = RequestCancelToken();
    setState(() {
      _submitting = true;
      _committing = false;
      _progress = 0;
      _cancelToken = token;
    });
    try {
      await widget.onSubmit(
        SubmitPayload(
          text: text,
          attachments: List<SubmitAttachment>.unmodifiable(_attachments),
          cancelToken: token,
          onProgress: (value) {
            if (mounted) setState(() => _progress = value);
          },
          onSubmitting: () {
            if (mounted) setState(() => _committing = true);
          },
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      debugPrint('[submit] 提交作业失败: $e');
      if (mounted) {
        AppToast.show(
          context,
          e is RequestCancelledException || token.isCancelled
              ? '上传已取消，附件仍保留，可重新提交'
              : AppException.messageOf(e, fallback: '提交失败，请检查网络后重试'),
        );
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
    return PopScope(
      canPop: !_submitting,
      child: Scaffold(
        backgroundColor: p.bg,
        appBar: AppBar(title: const Text('提交作业')),
        body: AppScrollList.children(
          maxContentWidth: AppContentWidth.form,
          padding: AppSpace.listInsets,
          children: <Widget>[
            AppCard(
              padding: const EdgeInsets.all(AppSpace.md),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    widget.title,
                    style: const TextStyle(
                      fontSize: AppType.headline,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (widget.subtitle.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpace.xs),
                    Text(
                      widget.subtitle,
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            AppCard(
              padding: const EdgeInsets.all(AppSpace.md),
              child: TextField(
                controller: _controller,
                minLines: 5,
                maxLines: 8,
                decoration: const InputDecoration(
                  hintText: '输入文字说明或答案（可选）',
                  border: InputBorder.none,
                ),
                style: const TextStyle(
                  fontSize: AppType.subhead,
                  height: AppType.lineLoose,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => _guardPick('添加图片', _pickImages),
                    icon: const Icon(PhosphorIconsRegular.image, size: 15),
                    label: const Text(
                      '添加图片',
                      style: TextStyle(fontSize: AppType.caption1),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xxs,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => _guardPick('添加视频', _pickVideo),
                    icon: const Icon(
                      PhosphorIconsRegular.videoCamera,
                      size: 15,
                    ),
                    label: const Text(
                      '添加视频',
                      style: TextStyle(fontSize: AppType.caption1),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xxs,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () => _guardPick('添加文件', _pickFiles),
                    icon: const Icon(PhosphorIconsRegular.paperclip, size: 15),
                    label: const Text(
                      '添加文件',
                      style: TextStyle(fontSize: AppType.caption1),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xxs,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            Text(
              '单个附件上限 50MB、总计 100MB；大视频或大文件建议在网页端提交',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
            if (_attachments.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpace.snug),
              for (var i = 0; i < _attachments.length; i++)
                AppCard(
                  margin: const EdgeInsets.only(bottom: AppSpace.tight),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.snug,
                    vertical: AppSpace.sm,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        switch (_attachments[i].kind) {
                          SubmitKind.video => PhosphorIconsRegular.videoCamera,
                          SubmitKind.file => PhosphorIconsRegular.file,
                          SubmitKind.image => PhosphorIconsRegular.image,
                        },
                        size: 16,
                        color: p.usstRedText,
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          _attachments[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: AppType.footnote),
                        ),
                      ),
                      Text(
                        FileSizeFmt.format(_attachments[i].length),
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.textSecondary,
                        ),
                      ),
                      IconButton(
                        tooltip: '移除这个附件',
                        visualDensity: VisualDensity.compact,
                        // compact 会把热区压到 28dp 左右，这里补回 44dp 最小目标
                        constraints: const BoxConstraints(
                          minWidth: 44,
                          minHeight: 44,
                        ),
                        icon: const Icon(PhosphorIconsRegular.x, size: 16),
                        onPressed: _submitting
                            ? null
                            : () => setState(() => _attachments.removeAt(i)),
                      ),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 18),
            if (_submitting) ...[
              AppProgressBar(value: _committing ? null : _progress),
              Text(
                _committing
                    ? '正在确认提交结果…'
                    : '正在上传 ${(_progress * 100).round()}%',
              ),
              if (!_committing)
                TextButton(
                  onPressed: () => _cancelToken?.cancel('用户取消上传'),
                  child: const Text('取消上传'),
                ),
            ],
            FilledButton(
              onPressed: _submitting || _picking ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: p.usstRed,
                minimumSize: const Size.fromHeight(46),
              ),
              child: _submitting
                  ? const AppSpinner.onBrand()
                  : const Text('提交'),
            ),
          ],
        ),
      ),
    );
  }
}
