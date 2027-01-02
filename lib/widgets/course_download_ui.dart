import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/download_prefs.dart';
import '../data/file_size.dart';
import 'app_motion.dart';
import 'app_overlays.dart';
import 'app_pressable.dart';
import 'app_progress.dart';
import 'app_scroll_list.dart';
import 'app_surfaces.dart';

/// 多选下载弹层里的单个待选文件。
class CourseDownloadItem {
  const CourseDownloadItem({
    required this.id,
    required this.name,
    required this.size,
    required this.typeLabel,
  });

  final String id;
  final String name;
  final int size;
  final String typeLabel;
}

/// 询问并保存课件下载位置（首次下载与设置页共用）。
Future<DownloadDestination?> showDownloadDestinationSheet(
  BuildContext context, {
  DownloadDestination? initial,
}) {
  return showAppSheet<DownloadDestination>(
    context: context,
    builder: (_) => _DownloadDestinationSheet(initial: initial),
  );
}

/// 确保用户已经选择过下载位置；首次使用时弹 `showAppSheet` 询问并持久化。
Future<DownloadDestination?> ensureDownloadDestination(
  BuildContext context,
) async {
  await DownloadPrefs.instance.ensureLoaded();
  final existing = DownloadPrefs.instance.destination.value;
  if (existing != null) return existing;
  if (!context.mounted) return null;
  final picked = await showDownloadDestinationSheet(
    context,
    initial: DownloadDestination.appCache,
  );
  if (picked == null) return null;
  await DownloadPrefs.instance.setDestination(picked);
  return picked;
}

class _DownloadDestinationSheet extends StatefulWidget {
  const _DownloadDestinationSheet({this.initial});

  final DownloadDestination? initial;

  @override
  State<_DownloadDestinationSheet> createState() =>
      _DownloadDestinationSheetState();
}

class _DownloadDestinationSheetState extends State<_DownloadDestinationSheet> {
  late DownloadDestination _selected =
      widget.initial ?? DownloadDestination.appCache;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '选择课件保存位置',
                    style: TextStyle(
                      fontSize: AppType.headline,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(PhosphorIconsRegular.x, size: 20),
                ),
              ],
            ),
            Text(
              '之后可随时在「设置 → 存储 → 课件下载位置」中修改',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            for (final dest in DownloadDestination.values)
              _DestinationOptionTile(
                destination: dest,
                selected: _selected == dest,
                onTap: () => setState(() => _selected = dest),
              ),
            const SizedBox(height: AppSpace.md),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(_selected),
              child: const Text('确定'),
            ),
          ],
        ),
      ),
    );
  }
}

class _DestinationOptionTile extends StatelessWidget {
  const _DestinationOptionTile({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final DownloadDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: onTap,
      builder: (context, pressed) => PressScaleContent(
        pressed: pressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpace.snug),
          child: Row(
            children: <Widget>[
              Icon(
                selected
                    ? PhosphorIconsFill.record
                    : PhosphorIconsRegular.circle,
                size: 20,
                color: selected ? p.usstRedText : p.textMuted,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      destination.title,
                      style: TextStyle(
                        fontSize: AppType.body,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: selected ? p.usstRedText : p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xxs),
                    Text(
                      destination.subtitle,
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 当单元包含多个可下载文件时，弹出底部抽屉询问要下载哪些文件。
Future<Set<String>?> showMultiFilePickerSheet(
  BuildContext context, {
  required String title,
  required List<CourseDownloadItem> items,
  required Set<String> initialSelectedIds,
}) {
  return showAppSheet<Set<String>>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _MultiFilePickerSheet(
      title: title,
      items: items,
      initialSelectedIds: initialSelectedIds,
    ),
  );
}

class _MultiFilePickerSheet extends StatefulWidget {
  const _MultiFilePickerSheet({
    required this.title,
    required this.items,
    required this.initialSelectedIds,
  });

  final String title;
  final List<CourseDownloadItem> items;
  final Set<String> initialSelectedIds;

  @override
  State<_MultiFilePickerSheet> createState() => _MultiFilePickerSheetState();
}

class _MultiFilePickerSheetState extends State<_MultiFilePickerSheet> {
  late final Set<String> _selected = widget.initialSelectedIds.isNotEmpty
      ? Set<String>.of(widget.initialSelectedIds)
      : widget.items.map((e) => e.id).toSet();

  bool get _allSelected =>
      widget.items.isNotEmpty && _selected.length == widget.items.length;

  void _toggleAll() {
    setState(() {
      if (_allSelected) {
        _selected.clear();
      } else {
        _selected.addAll(widget.items.map((e) => e.id));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.md,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '选择要下载的内容',
                        style: TextStyle(
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _toggleAll,
                  child: Text(_allSelected ? '取消全选' : '全选'),
                ),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(PhosphorIconsRegular.x, size: 20),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.sm),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: AppScrollList(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                separator: const AppInsetDivider(indent: 0),
                itemCount: widget.items.length,
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final checked = _selected.contains(item.id);
                  return AppPressable(
                    onTap: () => setState(() {
                      if (checked) {
                        _selected.remove(item.id);
                      } else {
                        _selected.add(item.id);
                      }
                    }),
                    builder: (context, pressed) => PressScaleContent(
                      pressed: pressed,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.snug,
                        ),
                        child: Row(
                          children: <Widget>[
                            Icon(
                              checked
                                  ? PhosphorIconsFill.checkSquare
                                  : PhosphorIconsRegular.square,
                              size: 20,
                              color: checked ? p.usstRedText : p.textMuted,
                            ),
                            const SizedBox(width: AppSpace.md),
                            AppIconBadge(
                              label: item.typeLabel,
                              tone: AppIconTone.info,
                            ),
                            const SizedBox(width: AppSpace.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    item.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: AppType.subhead,
                                    ),
                                  ),
                                  if (item.size > 0)
                                    Text(
                                      FileSizeFmt.format(item.size),
                                      style: TextStyle(
                                        fontSize: AppType.caption2,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: AppSpace.md),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(Set<String>.of(_selected)),
              child: Text('确定（已选 ${_selected.length} 项）'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 课程章节二级展开后的单个附件/视频行。
class CourseInlineAttachmentTile extends StatelessWidget {
  const CourseInlineAttachmentTile({
    super.key,
    required this.name,
    required this.typeLabel,
    this.size = 0,
    this.isVideo = false,
    this.busy = false,
    this.onTap,
    this.onCancel,
  });

  final String name;
  final String typeLabel;
  final int size;
  final bool isVideo;
  final bool busy;
  final VoidCallback? onTap;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppPressable(
      onTap: busy ? null : onTap,
      builder: (context, pressed) => PressScaleContent(
        pressed: !busy && pressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          child: Row(
            children: <Widget>[
              AppIconBadge(
                icon: isVideo ? PhosphorIconsFill.play : null,
                label: isVideo ? null : typeLabel,
                tone: isVideo ? AppIconTone.brand : AppIconTone.info,
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: AppType.subhead),
                    ),
                    Text(
                      isVideo
                          ? '点击播放视频'
                          : FileSizeFmt.format(size, empty: '点击下载预览'),
                      style: TextStyle(
                        fontSize: AppType.caption2,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpace.sm),
              if (busy)
                IconButton(
                  tooltip: '取消下载',
                  icon: const Icon(PhosphorIconsRegular.x, size: 18),
                  onPressed: onCancel,
                )
              else
                Icon(
                  isVideo
                      ? PhosphorIconsRegular.playCircle
                      : PhosphorIconsRegular.downloadSimple,
                  size: 18,
                  color: p.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 多选下载模式的底部操作栏（支持全选、下载计数与进度取消）。
class CourseSelectionBar extends StatelessWidget {
  const CourseSelectionBar({
    super.key,
    required this.selectedCount,
    required this.totalCount,
    required this.allSelected,
    this.totalBytes = 0,
    this.probing = false,
    this.probedCount = 0,
    this.probeTotal = 0,
    this.downloading = false,
    this.downloadedCount = 0,
    this.downloadTotal = 0,
    this.onToggleAll,
    this.onDownload,
    this.onCancelDownload,
  });

  final int selectedCount;
  final int totalCount;
  final bool allSelected;
  final int totalBytes;
  final bool probing;
  final int probedCount;
  final int probeTotal;
  final bool downloading;
  final int downloadedCount;
  final int downloadTotal;
  final VoidCallback? onToggleAll;
  final VoidCallback? onDownload;
  final VoidCallback? onCancelDownload;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      color: p.card,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: p.border, width: 0.6)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.lg,
              vertical: AppSpace.sm,
            ),
            child: downloading
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              '正在下载 $downloadedCount / $downloadTotal…',
                              style: TextStyle(
                                fontSize: AppType.subhead,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed: onCancelDownload,
                            child: const Text('取消'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpace.xs),
                      AppProgressBar(
                        value: downloadTotal > 0
                            ? downloadedCount / downloadTotal
                            : null,
                        minHeight: 4,
                        radius: AppRadius.micro,
                      ),
                    ],
                  )
                : Row(
                    children: <Widget>[
                      TextButton.icon(
                        onPressed: totalCount > 0 ? onToggleAll : null,
                        icon: Icon(
                          allSelected
                              ? PhosphorIconsFill.checkSquare
                              : PhosphorIconsRegular.square,
                          size: 18,
                          color: totalCount > 0 ? p.usstRedText : p.textMuted,
                        ),
                        label: Text(allSelected ? '取消全选' : '全选'),
                      ),
                      Expanded(
                        child: Text(
                          probing
                              ? '正在检查可下载内容 ($probedCount/$probeTotal)…'
                              : selectedCount == 0
                              ? '请选择要下载的单元'
                              : totalBytes > 0
                              ? '已选 $selectedCount 项 · ${FileSizeFmt.format(totalBytes)}'
                              : '已选 $selectedCount 项',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      FilledButton(
                        onPressed: selectedCount > 0 ? onDownload : null,
                        child: const Text('下载'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
