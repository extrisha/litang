import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../widgets/app_alert.dart';
import '../widgets/app_choice_chip.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_pressable.dart';
import '../widgets/app_tile.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/blocking_progress.dart';
import '../widgets/course_download_ui.dart';
import '../widgets/filter_panel.dart';
import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import '../data/app_appearance.dart';
import '../data/cache_store.dart';
import '../data/desktop_window_prefs.dart';
import '../data/download_prefs.dart';
import '../data/ext/ext_models.dart';
import '../data/internal/internal_settings.dart';
import '../data/attachment_cache.dart';
import '../data/jwc/school_schedule_store.dart';
import '../data/jwc/training_plan_repository.dart';
import '../data/notice_search.dart';
import '../services/ext/ext_host.dart';
import '../services/update_service.dart';
import '../services/widget_sync_service.dart';
import '../widgets/desktop_title_bar.dart';
import 'ext/ext_page.dart';
import 'update_page.dart';
import 'internal_mode_page.dart';
import 'widget/widget_settings_section.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_slider.dart';

/// 设置页：外观 / 存储 / 更新 / 内部，全部收在一处（iOS 风格分组列表）。
///
/// 以前这些散在「我的」页面的四个小节里，越加越长。现在「我的」只留
/// 学业与网页入口两个功能入口，其余都从这里进。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  /// 连按「版本号」5 次开启内部模式。
  int _versionTaps = 0;
  Timer? _versionTapTimer;

  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();
  late final Listenable _appearanceListenable = Listenable.merge(<Listenable>[
    AppAppearance.instance.mode,
    AppAppearance.instance.lightAccent,
    AppAppearance.instance.darkAccent,
    AppAppearance.instance.skinId,
    ExtHost.instance.records,
  ]);

  /// 正在检查更新（两个镜像各 10 秒超时，期间要给出可见状态）
  bool _checkingUpdate = false;

  int? _cacheBytes;
  bool _transferringDownloads = false;
  bool _clearingDownloads = false;
  bool _clearingCache = false;

  final GlobalKey _appearancePillKey = GlobalKey();
  final GlobalKey _skinPillKey = GlobalKey();
  bool _pickingAppearance = false;
  bool _pickingSkin = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStorageSizes());
    unawaited(DownloadPrefs.instance.ensureLoaded());
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      unawaited(DesktopWindowPrefs.instance.ensureLoaded());
    }
  }

  Future<void> _refreshStorageSizes() async {
    unawaited(AttachmentCache.refreshSize());
    final bytes = await _measureCacheBytes();
    if (!mounted) return;
    setState(() => _cacheBytes = bytes);
  }

  Future<int> _measureCacheBytes() async {
    final sizes = await Future.wait<int>(<Future<int>>[
      CacheStore.cacheSize(),
      TrainingPlanRepository.cacheSize(),
      UpdateService.cachedApkSize(),
    ]);
    return sizes.fold<int>(0, (sum, value) => sum + value);
  }

  @override
  void dispose() {
    _versionTapTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      // 栏底色/去 tint 由 appBarTheme 统一给（和「关于」「内部模式」一致）
      appBar: AppBar(title: const Text('设置')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = AppLayout.horizontalInset(
            constraints.maxWidth,
            maxContentWidth: AppContentWidth.standard,
            minHorizontal: AppSpace.lg,
          );
          return AppScrollList.children(
            padding: EdgeInsets.only(
              left: hPad,
              right: hPad,
              top: AppSpace.sm,
              bottom: AppSpace.xxxl,
            ),
            children: <Widget>[
              const AppGroupHeader('外观'),
              _appearanceGroup(),
              if (WidgetSyncService.isSupported) ...<Widget>[
                const AppGroupHeader('桌面小组件'),
                const WidgetSettingsSection(),
              ],
              const AppGroupHeader('存储'),
              AppListGroup(
                children: <Widget>[
                  _downloadDestTile(),
                  if (!kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.windows)
                    _openDownloadsDirTile(),
                  _transferDownloadsTile(),
                  _downloadsTile(),
                  _cacheTile(),
                ],
              ),
              const AppGroupHeader('更新'),
              AppListGroup(children: <Widget>[_updateTile()]),
              const AppGroupHeader('扩展'),
              AppListGroup(
                children: <Widget>[
                  _tile(
                    icon: PhosphorIconsRegular.puzzlePiece,
                    title: '扩展管理',
                    subtitle: '导入与管理本地扩展包',
                    role: AppAccentRole.grades,
                    onTap: () =>
                        Navigator.of(context)
                            .push(appRoute<void>((_) => const ExtPage())),
                  ),
                  if (!kIsWeb &&
                      defaultTargetPlatform == TargetPlatform.windows)
                    ValueListenableBuilder<bool>(
                      valueListenable:
                          DesktopWindowPrefs.instance.minimizeToTray,
                      builder: (context, toTray, _) {
                        return SwitchListTile(
                          dense: true,
                          value: toTray,
                          title: const Text(
                            '关闭窗口时最小化到托盘',
                            style: TextStyle(fontSize: AppType.body),
                          ),
                          subtitle: Text(
                            '保留在右下角托盘静默运行，后台扩展定时器不中断',
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                          onChanged: (value) async {
                            await DesktopWindowPrefs.instance.setMinimizeToTray(
                              value,
                            );
                            await DesktopTitleBar.setMinimizeToTray(value);
                          },
                        );
                      },
                    ),
                ],
              ),
              ValueListenableBuilder<InternalSettings>(
                valueListenable: InternalMode.instance.settings,
                builder: (context, settings, _) {
                  if (!settings.enabled) return const SizedBox.shrink();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const AppGroupHeader('内部测试'),
                      AppListGroup(
                        children: <Widget>[
                          _tile(
                            icon: PhosphorIconsRegular.flask,
                            title: '地图采样与定位诊断',
                            role: AppAccentRole.space,
                            onTap: () => Navigator.of(context).push(
                              appRoute<void>((_) => const InternalModePage()),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  /// iOS 风格：一张白底圆角卡片包住若干行，行间用内缩细线分隔。

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    AppAccentRole? role,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      role: role,
      onTap: onTap,
      trailing:
          trailing ??
          Icon(
            PhosphorIconsRegular.caretRight,
            size: 18,
            color: context.palette.textMuted,
          ),
    );
  }

  String _effectiveSkinId(String rawSkinId) {
    if (rawSkinId == kDefaultSkinId) {
      return rawSkinId;
    }
    final pluginId = parseExtSkinPluginId(rawSkinId);
    if (pluginId != null &&
        ExtHost.instance.findActiveThemeRecord(pluginId) != null) {
      return rawSkinId;
    }
    return kDefaultSkinId;
  }

  /// 外观分组：界面风格 + 深色模式（胶囊下拉菜单）+ 按当前模式按需展示浅/深主题色或色板预览。
  Widget _appearanceGroup() {
    final appearance = AppAppearance.instance;
    return ListenableBuilder(
      listenable: _appearanceListenable,
      builder: (context, _) {
        final mode = appearance.mode.value;
        final skinId = _effectiveSkinId(appearance.skinId.value);
        final showLight =
            mode == AppearanceMode.system || mode == AppearanceMode.light;
        final showDark =
            mode == AppearanceMode.system || mode == AppearanceMode.dark;
        final isDefaultSkin = skinId == kDefaultSkinId;
        return AppListGroup(
          children: <Widget>[
            if (ExtHost.instance.activeThemeRecords().isNotEmpty ||
                skinId != kDefaultSkinId)
              _skinTile(skinId),
            _appearanceTile(mode),
            if (isDefaultSkin) ...<Widget>[
              if (showLight)
                _accentTile(
                  isDark: false,
                  custom: appearance.lightAccent.value,
                ),
              if (showDark)
                _accentTile(isDark: true, custom: appearance.darkAccent.value),
            ] else
              _skinPreviewTile(),
          ],
        );
      },
    );
  }

  String _skinLabel(String skinId) {
    if (skinId == kDefaultSkinId) return '理堂默认';
    final pluginId = parseExtSkinPluginId(skinId);
    if (pluginId != null) {
      final rec = ExtHost.instance.findActiveThemeRecord(pluginId);
      if (rec != null) {
        return rec.package.themeSpec?.displayName ?? rec.package.name;
      }
    }
    return '理堂默认';
  }

  Widget _skinTile(String skinId) {
    return _tile(
      icon: PhosphorIconsRegular.swatches,
      title: '界面风格',
      role: AppAccentRole.todo,
      trailing: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 168),
        child: KeyedSubtree(
          key: _skinPillKey,
          child: AppChoiceChip(
            label: _skinLabel(skinId),
            selected: skinId != kDefaultSkinId,
            dense: true,
            fitLabel: true,
            open: _pickingSkin,
            trailingIcon: PhosphorIconsRegular.caretDown,
          ),
        ),
      ),
      onTap: _pickSkin,
    );
  }

  Widget _skinPreviewTile() {
    final p = context.palette;
    final skin = context.skin;
    final swatches = skin.previewSwatches.take(8).toList(growable: false);
    return _tile(
      icon: PhosphorIconsRegular.palette,
      title: '当前配色色板',
      subtitle: '来自已启用的主题扩展包',
      role: AppAccentRole.todo,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < swatches.length; i++) ...<Widget>[
            if (i > 0) const SizedBox(width: AppSpace.xs),
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: swatches[i],
                shape: BoxShape.circle,
                border: Border.all(color: p.borderStrong, width: 0.5),
              ),
            ),
          ],
        ],
      ),
      onTap: _pickSkin,
    );
  }

  Future<void> _pickSkin() async {
    if (_pickingSkin) return;
    final current = _effectiveSkinId(AppAppearance.instance.skinId.value);
    final themeExts = ExtHost.instance.activeThemeRecords();
    setState(() => _pickingSkin = true);
    String? pickedId;
    try {
      pickedId = await showFilterPanel(
        context: context,
        anchorKey: _skinPillKey,
        dense: true,
        minWidth: 210,
        items: <FilterOption>[
          FilterOption(
            value: kDefaultSkinId,
            label: '理堂默认',
            selected: current == kDefaultSkinId,
          ),
          for (final ExtRecord rec in themeExts)
            FilterOption(
              value: extSkinId(rec.id),
              label:
                  '${rec.package.themeSpec?.displayName ?? rec.package.name}（扩展）',
              selected: current == extSkinId(rec.id),
            ),
        ],
      );
    } finally {
      if (mounted) {
        setState(() => _pickingSkin = false);
      }
    }
    if (!mounted || pickedId == null || pickedId == current) return;
    await AppAppearance.instance.setSkinId(pickedId);
  }

  /// 深色模式：三选一（跟随系统 / 浅色 / 深色），点击弹出就地下拉浮层。
  Widget _appearanceTile(AppearanceMode mode) {
    return _tile(
      icon: PhosphorIconsRegular.moon,
      title: '深色模式',
      role: AppAccentRole.todo,
      trailing: KeyedSubtree(
        key: _appearancePillKey,
        child: AppChoiceChip(
          label: mode.label,
          selected: false,
          dense: true,
          open: _pickingAppearance,
          trailingIcon: PhosphorIconsRegular.caretDown,
        ),
      ),
      onTap: _pickAppearance,
    );
  }

  Widget _accentTile({required bool isDark, required Color? custom}) {
    final p = context.palette;
    final resolved = isDark
        ? AppPalette.darkWithAccent(custom).usstRed
        : AppPalette.lightWithAccent(custom).usstRed;
    final hex = _formatHex(resolved);
    return _tile(
      icon: PhosphorIconsRegular.palette,
      title: isDark ? '深色主题色' : '浅色主题色',
      role: AppAccentRole.todo,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (custom != null) ...<Widget>[
            AppPressable(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              onTap: () => isDark
                  ? AppAppearance.instance.setDarkAccent(null)
                  : AppAppearance.instance.setLightAccent(null),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: AppSpace.xs,
                ),
                child: Text(
                  '重置',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.xs),
          ],
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.sm,
              vertical: AppSpace.xs,
            ),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(AppRadius.md),
              border: Border.all(color: p.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: resolved,
                    shape: BoxShape.circle,
                    border: Border.all(color: p.borderStrong, width: 0.5),
                  ),
                ),
                const SizedBox(width: AppSpace.tight),
                Text(
                  custom == null ? '默认' : hex,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                    fontFeatures: AppType.numeric,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      onTap: () => _pickAccentColor(isDark: isDark, current: custom),
    );
  }

  static String _formatHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  Future<void> _pickAppearance() async {
    if (_pickingAppearance) return;
    final current = AppAppearance.instance.mode.value;
    setState(() => _pickingAppearance = true);
    String? pickedName;
    try {
      pickedName = await showFilterPanel(
        context: context,
        anchorKey: _appearancePillKey,
        dense: true,
        minWidth: 136,
        items: <FilterOption>[
          for (final mode in AppearanceMode.values)
            FilterOption(
              value: mode.name,
              label: mode.label,
              selected: mode == current,
            ),
        ],
      );
    } finally {
      if (mounted) {
        setState(() => _pickingAppearance = false);
      }
    }
    if (!mounted || pickedName == null) return;
    final picked = AppearanceMode.fromName(pickedName);
    if (picked == current) return;
    await AppAppearance.instance.setMode(picked);
  }

  Future<void> _pickAccentColor({
    required bool isDark,
    required Color? current,
  }) async {
    final result = await showAppDialog<_AccentDialogResult>(
      context: context,
      builder: (dialogContext) =>
          _AccentColorDialog(isDark: isDark, initial: current),
    );
    if (result == null) return;
    if (isDark) {
      await AppAppearance.instance.setDarkAccent(result.color);
    } else {
      await AppAppearance.instance.setLightAccent(result.color);
    }
  }

  String _formatBytes(int bytes, {required String emptyLabel}) {
    if (bytes <= 0) return emptyLabel;
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Widget _storageTile({
    required IconData icon,
    required String title,
    required String subtitle,
    required bool hasData,
    required bool busy,
    required VoidCallback onTap,
    AppAccentRole? role,
    bool disableWhenEmpty = false,
  }) {
    final p = context.palette;
    final disabled = busy || (disableWhenEmpty && !hasData);
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      role: role,
      busy: busy,
      onTap: disabled ? null : onTap,
      trailing: disabled
          ? null
          : Icon(PhosphorIconsRegular.caretRight, size: 18, color: p.textMuted),
    );
  }

  Widget _downloadDestTile() {
    return ValueListenableBuilder<DownloadDestination?>(
      valueListenable: DownloadPrefs.instance.destination,
      builder: (context, value, _) {
        final effective = value ?? DownloadDestination.appCache;
        return _tile(
          icon: PhosphorIconsRegular.folder,
          title: '课件下载位置',
          subtitle: effective.title,
          role: AppAccentRole.jwgl,
          onTap: () async {
            final picked = await showDownloadDestinationSheet(
              context,
              initial: effective,
            );
            if (picked == null) return;
            await DownloadPrefs.instance.setDestination(picked);
          },
        );
      },
    );
  }

  Widget _openDownloadsDirTile() {
    return _tile(
      icon: PhosphorIconsRegular.folderOpen,
      title: '打开系统下载目录',
      subtitle: 'Download/理堂/',
      role: AppAccentRole.jwgl,
      onTap: () async {
        final ok = await openSystemDownloadsFolder();
        if (!ok && mounted) {
          AppToast.show(context, '未能打开系统下载目录');
        }
      },
    );
  }

  Widget _transferDownloadsTile() {
    return ValueListenableBuilder<int>(
      valueListenable: AttachmentCache.sizeNotifier,
      builder: (context, bytes, _) {
        final hasData = bytes > 0;
        return _storageTile(
          icon: PhosphorIconsRegular.folderSimplePlus,
          title: '转移下载文件',
          subtitle: hasData
              ? '移至系统 Download/理堂/（${_formatBytes(bytes, emptyLabel: '暂无文件')}）'
              : '暂无可转移的下载文件',
          hasData: hasData,
          busy: _transferringDownloads,
          disableWhenEmpty: true,
          role: AppAccentRole.jwgl,
          onTap: () => _transferDownloads(bytes),
        );
      },
    );
  }

  Widget _downloadsTile() {
    return ValueListenableBuilder<int>(
      valueListenable: AttachmentCache.sizeNotifier,
      builder: (context, bytes, _) => _storageTile(
        icon: PhosphorIconsRegular.downloadSimple,
        title: '清理下载',
        subtitle: '已下载附件：${_formatBytes(bytes, emptyLabel: '暂无文件')}',
        hasData: bytes > 0,
        busy: _clearingDownloads,
        role: AppAccentRole.jwgl,
        onTap: () => _clearDownloads(bytes),
      ),
    );
  }

  Widget _cacheTile() {
    final bytes = _cacheBytes;
    final subtitle = bytes == null
        ? '正在统计…'
        : '临时缓存：${_formatBytes(bytes, emptyLabel: '暂无缓存')}';
    return _storageTile(
      icon: PhosphorIconsRegular.broom,
      title: '清理缓存',
      subtitle: subtitle,
      hasData: (bytes ?? 0) > 0,
      busy: _clearingCache,
      role: AppAccentRole.jwgl,
      onTap: _clearCache,
    );
  }

  Widget _updateTile() {
    return FutureBuilder<PackageInfo>(
      future: _packageInfo,
      builder: (context, snap) {
        final version = snap.data == null ? '' : '当前版本 ${snap.data!.version}';
        // 整行可点 = 检查更新；长按 = 内部模式入口（原来的长按才是唯一动作，
        // 短按没接，用户以为"检查更新必须长按"）
        return AppTile(
          icon: PhosphorIconsRegular.cloudArrowDown,
          title: '检查更新',
          role: AppAccentRole.navMap,
          // 检查要等两个镜像各 10 秒超时，期间必须让用户看到"在检查"，
          // 否则点完像没反应（这也是之前误以为"必须长按"的原因之一）
          subtitle: _checkingUpdate ? '正在检查…' : version,
          busy: _checkingUpdate,
          onTap: _checkingUpdate ? null : _checkUpdate,
          onLongPress: _onVersionLongPress,
          trailing: Icon(
            PhosphorIconsRegular.caretRight,
            size: 18,
            color: context.palette.textMuted,
          ),
        );
      },
    );
  }

  Future<bool> _confirmClear({
    required String title,
    required String message,
  }) async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: title,
        message: message,
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false),
          AppAlertAction<bool>(label: '清理', result: true, destructive: true),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _transferDownloads(int bytes) async {
    if (_transferringDownloads || bytes <= 0) return;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (_) => const AppAlertDialog<bool>(
        title: '转移下载文件？',
        message: '将把应用内已下载的课程资料与附件转移到系统下载目录（Download/理堂/），转移成功后会释放应用内下载缓存。',
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false),
          AppAlertAction<bool>(label: '转移', result: true),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _transferringDownloads = true);
    late final ({int total, int moved, int failed}) result;
    try {
      result =
          await runWithBlockingProgress<({int total, int moved, int failed})>(
            context,
            '正在转移下载文件…',
            () async {
              final files = await AttachmentCache.listFiles();
              if (files.isEmpty) {
                await AttachmentCache.refreshSize();
                return (total: 0, moved: 0, failed: 0);
              }
              final movedFiles = <File>[];
              var failed = 0;
              for (final file in files) {
                final fileName = file.path.split(RegExp(r'[/\\]')).last;
                final exported = await exportToSystemDownloads(
                  sourcePath: file.path,
                  fileName: fileName,
                );
                if (exported) {
                  movedFiles.add(file);
                } else {
                  failed++;
                }
              }
              if (movedFiles.isNotEmpty) {
                await AttachmentCache.deleteFiles(movedFiles);
              }
              return (
                total: files.length,
                moved: movedFiles.length,
                failed: failed,
              );
            },
          );
    } finally {
      if (mounted) setState(() => _transferringDownloads = false);
    }
    if (!mounted) return;
    if (result.total == 0) {
      AppToast.show(context, '暂无可转移的下载文件');
    } else if (result.failed == 0) {
      AppToast.show(context, '已转移 ${result.moved} 个文件到系统下载目录');
    } else if (result.moved > 0) {
      AppToast.show(
        context,
        '已转移 ${result.moved} 个文件，${result.failed} 个失败（已保留在缓存）',
      );
    } else {
      AppToast.show(context, '转移失败，请检查系统存储权限或稍后重试');
    }
  }

  Future<void> _clearDownloads(int bytes) async {
    if (_clearingDownloads) return;
    if (bytes > 0) {
      final ok = await _confirmClear(
        title: '清理下载文件？',
        message: '将删除已下载的课程资料与附件，不会影响设置与登录状态。',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _clearingDownloads = true);
    try {
      await AttachmentCache.clear();
    } finally {
      if (mounted) setState(() => _clearingDownloads = false);
    }
    if (!mounted) return;
    AppToast.show(context, '下载文件已清理');
  }

  Future<void> _clearCache() async {
    if (_clearingCache) return;
    final current = _cacheBytes ?? await _measureCacheBytes();
    if (!mounted) return;
    if (current > 0) {
      final ok = await _confirmClear(
        title: '清理缓存？',
        message: '将清理通知、课程与培养计划等临时缓存；登录状态、设置与地图数据会保留。',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _clearingCache = true);
    var remaining = 0;
    try {
      SchoolScheduleRepository.instance.clearMemory();
      NoticeSearchIndex.clearCache();
      await Future.wait<Object>(<Future<Object>>[
        CacheStore.clearCache(),
        TrainingPlanRepository.clearCache(),
        UpdateService.clearCachedApks(),
      ]);
      PaintingBinding.instance.imageCache.clear();
      remaining = await _measureCacheBytes();
    } finally {
      if (mounted) {
        setState(() {
          _cacheBytes = remaining;
          _clearingCache = false;
        });
      }
    }
    if (!mounted) return;
    AppToast.show(context, '缓存已清理');
  }

  Future<void> _checkUpdate() async {
    if (!UpdateService.isSupported) {
      AppToast.show(context, '当前平台暂不支持应用内自动更新');
      return;
    }
    if (_checkingUpdate) return;
    setState(() => _checkingUpdate = true);
    ({UpdateInfo? info, bool failed}) result;
    try {
      result = await UpdateService.checkWithStatus();
    } catch (error) {
      // 网络层理论上会兜住，但真出异常也不能让界面卡在"检查中"
      debugPrint('[settings] 检查更新失败: $error');
      result = (info: null, failed: true);
    } finally {
      if (mounted) setState(() => _checkingUpdate = false);
    }
    if (!mounted) return;
    final info = result.info;
    if (info == null) {
      AppToast.show(context, result.failed ? '检查更新失败，请检查网络后重试' : '当前已是最新版本');
      return;
    }
    await showUpdateDialog(context, info, mandatory: info.mandatory);
  }

  void _onVersionLongPress() {
    _versionTapTimer?.cancel();
    _versionTapTimer = Timer(const Duration(seconds: 3), () {
      _versionTaps = 0;
    });
    _versionTaps++;
    if (_versionTaps >= 5) {
      _versionTaps = 0;
      _versionTapTimer?.cancel();
      unawaited(_enableInternalMode());
    }
  }

  Future<void> _enableInternalMode() async {
    await InternalMode.instance.setEnabled(true);
    if (!mounted) return;
    setState(() {});
    AppToast.show(context, '已开启内部测试');
  }
}

class _AccentDialogResult {
  const _AccentDialogResult(this.color);

  final Color? color;
}

class _AccentColorDialog extends StatefulWidget {
  const _AccentColorDialog({required this.isDark, required this.initial});

  final bool isDark;
  final Color? initial;

  @override
  State<_AccentColorDialog> createState() => _AccentColorDialogState();
}

class _AccentColorDialogState extends State<_AccentColorDialog> {
  late HSLColor _hsl;
  late final TextEditingController _hexCtrl;

  @override
  void initState() {
    super.initState();
    final seed =
        widget.initial ??
        (widget.isDark ? AppPalette.dark.usstRed : AppPalette.light.usstRed);
    _hsl = HSLColor.fromColor(seed);
    _hexCtrl = TextEditingController(text: _toHex(_hsl.toColor()));
  }

  @override
  void dispose() {
    _hexCtrl.dispose();
    super.dispose();
  }

  static String _toHex(Color color) {
    final rgb = color.toARGB32() & 0x00FFFFFF;
    return '#${rgb.toRadixString(16).padLeft(6, '0').toUpperCase()}';
  }

  void _updateHsl(HSLColor next) {
    setState(() {
      _hsl = next;
      _hexCtrl.text = _toHex(next.toColor());
    });
  }

  void _onHexChanged(String raw) {
    final cleaned = raw.trim().replaceFirst('#', '');
    if (cleaned.length != 6) return;
    final value = int.tryParse(cleaned, radix: 16);
    if (value == null) return;
    setState(() {
      _hsl = HSLColor.fromColor(Color(0xFF000000 | value));
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final rawColor = _hsl.toColor();
    final preview = widget.isDark
        ? AppPalette.darkWithAccent(rawColor)
        : AppPalette.lightWithAccent(rawColor);

    return Dialog(
      backgroundColor: p.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.card),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              widget.isDark ? '自定义深色主题色' : '自定义浅色主题色',
              style: TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpace.md),
            Container(
              padding: const EdgeInsets.all(AppSpace.md),
              decoration: BoxDecoration(
                color: preview.card,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: Border.all(color: preview.border),
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.tight,
                    ),
                    decoration: BoxDecoration(
                      color: preview.usstRed,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                    ),
                    child: const Text(
                      '主按钮',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.sm,
                      vertical: AppSpace.tight,
                    ),
                    decoration: BoxDecoration(
                      color: preview.redTintBg,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: preview.usstRed),
                    ),
                    child: Text(
                      '选中态',
                      style: TextStyle(
                        fontSize: AppType.footnote,
                        fontWeight: FontWeight.w600,
                        color: preview.usstRedText,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '文字',
                    style: TextStyle(
                      fontSize: AppType.subhead,
                      fontWeight: FontWeight.w600,
                      color: preview.usstRedText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppSpace.md),
            AppSliderRow(
              label: '色相',
              value: _hsl.hue,
              min: 0,
              max: 360,
              activeColor: rawColor,
              onChanged: (v) => _updateHsl(_hsl.withHue(v)),
            ),
            AppSliderRow(
              label: '饱和',
              value: _hsl.saturation,
              min: 0,
              max: 1,
              activeColor: rawColor,
              onChanged: (v) => _updateHsl(_hsl.withSaturation(v)),
            ),
            AppSliderRow(
              label: '亮度',
              value: _hsl.lightness.clamp(0.12, 0.85),
              min: 0.12,
              max: 0.85,
              activeColor: rawColor,
              onChanged: (v) => _updateHsl(_hsl.withLightness(v)),
            ),
            const SizedBox(height: AppSpace.sm),
            TextField(
              controller: _hexCtrl,
              onChanged: _onHexChanged,
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textPrimary,
                fontFeatures: AppType.numeric,
              ),
              decoration: InputDecoration(
                labelText: 'Hex 色值',
                hintText: '#A31C1C',
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: AppSpace.xs,
                runSpacing: AppSpace.xs,
                children: <Widget>[
                  if (widget.initial != null)
                    TextButton(
                      onPressed: () =>
                          Navigator.of(context)
                              .pop(const _AccentDialogResult(null)),
                      child: Text(
                        '恢复默认',
                        style: TextStyle(color: p.textSecondary),
                      ),
                    ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text('取消', style: TextStyle(color: p.textSecondary)),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: preview.usstRed,
                      foregroundColor: Colors.white,
                      elevation: 0,
                    ),
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(_AccentDialogResult(rawColor)),
                    child: const Text('确定'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
