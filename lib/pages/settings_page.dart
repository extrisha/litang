import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../widgets/app_alert.dart';
import '../widgets/app_tile.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_appearance.dart';
import '../data/cache_store.dart';
import '../data/internal/internal_settings.dart';
import '../data/attachment_cache.dart';
import '../data/jwc/training_plan_repository.dart';
import '../services/update_service.dart';
import 'update_page.dart';
import 'internal_mode_page.dart';
import 'widget_settings_page.dart';
import '../widgets/app_scroll_list.dart';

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

  /// 正在检查更新（两个镜像各 10 秒超时，期间要给出可见状态）
  bool _checkingUpdate = false;

  int? _cacheBytes;
  bool _clearingDownloads = false;
  bool _clearingCache = false;

  @override
  void initState() {
    super.initState();
    unawaited(_refreshStorageSizes());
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
      body: AppScrollList.children(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          const AppGroupHeader('外观'),
          AppListGroup(
            children: <Widget>[
              _appearanceTile(),
              _fontTile(),
              _tile(
                icon: Icons.widgets_outlined,
                title: '桌面小组件',
                onTap: () => Navigator.of(context)
                    .push(appRoute<void>((_) => const WidgetSettingsPage())),
              ),
            ],
          ),
          const AppGroupHeader('存储'),
          AppListGroup(children: <Widget>[_downloadsTile(), _cacheTile()]),
          const AppGroupHeader('更新'),
          AppListGroup(children: <Widget>[_updateTile()]),
          ValueListenableBuilder<InternalSettings>(
            valueListenable: InternalMode.instance.settings,
            builder: (context, settings, _) {
              if (!settings.enabled) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const AppGroupHeader('内部'),
                  AppListGroup(
                    children: <Widget>[
                      _tile(
                        icon: Icons.monitor_heart_outlined,
                        title: '签到监控',
                        onTap: () => Navigator.of(
                          context,
                        ).push(appRoute<void>((_) => const InternalModePage())),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// iOS 风格：一张白底圆角卡片包住若干行，行间用内缩细线分隔。

  Widget _tile({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      onTap: onTap,
      trailing:
          trailing ??
          Icon(Icons.chevron_right, size: 18, color: context.palette.textMuted),
    );
  }

  /// 深色模式：三选一（跟随系统 / 浅色 / 深色）。
  Widget _appearanceTile() {
    return ValueListenableBuilder<AppearanceMode>(
      valueListenable: AppAppearance.instance.mode,
      builder: (context, mode, _) {
        final p = context.palette;
        return _tile(
          icon: Icons.dark_mode_outlined,
          title: '深色模式',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                mode.label,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textSecondary,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: p.textMuted),
            ],
          ),
          onTap: _pickAppearance,
        );
      },
    );
  }

  /// 界面字体：系统默认 / 黑体 / 宋体（候选字体族，设备上没有会自动回退）。
  Widget _fontTile() {
    return ValueListenableBuilder<AppFontStyle>(
      valueListenable: AppAppearance.instance.font,
      builder: (context, font, _) {
        final p = context.palette;
        return _tile(
          icon: Icons.text_fields_outlined,
          title: '界面字体',
          subtitle: '字体取决于设备已安装的字体，缺失时自动回退',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                font.label,
                style: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textSecondary,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: p.textMuted),
            ],
          ),
          onTap: _pickFont,
        );
      },
    );
  }

  Future<void> _pickFont() async {
    final current = AppAppearance.instance.font.value;
    final picked = await showAppSheet<AppFontStyle>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final f in AppFontStyle.values)
                AppTile(
                  title: f.label,
                  trailing: f == current
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: context.palette.usstRedText,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(f),
                ),
            ],
          ),
        );
      },
    );
    if (picked == null || picked == current) return;
    await AppAppearance.instance.setFont(picked);
  }

  Future<void> _pickAppearance() async {
    final current = AppAppearance.instance.mode.value;
    final picked = await showAppSheet<AppearanceMode>(
      context: context,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              for (final mode in AppearanceMode.values)
                AppTile(
                  title: mode.label,
                  icon: switch (mode) {
                    AppearanceMode.system => Icons.brightness_auto_outlined,
                    AppearanceMode.light => Icons.light_mode_outlined,
                    AppearanceMode.dark => Icons.dark_mode_outlined,
                  },
                  trailing: mode == current
                      ? Icon(
                          Icons.check,
                          size: 18,
                          color: context.palette.usstRedText,
                        )
                      : null,
                  onTap: () => Navigator.of(sheetContext).pop(mode),
                ),
            ],
          ),
        );
      },
    );
    if (picked == null || picked == current) return;
    await AppAppearance.instance.setMode(picked);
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
  }) {
    final p = context.palette;
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      busy: busy,
      onTap: busy ? null : onTap,
      trailing: TextButton(
        onPressed: busy ? null : onTap,
        child: Text(
          busy
              ? '清理中'
              : hasData
              ? '清理'
              : '无需清理',
          style: TextStyle(
            fontSize: AppType.footnote,
            color: busy || !hasData ? p.textMuted : p.usstRedText,
          ),
        ),
      ),
    );
  }

  Widget _downloadsTile() {
    return ValueListenableBuilder<int>(
      valueListenable: AttachmentCache.sizeNotifier,
      builder: (context, bytes, _) => _storageTile(
        icon: Icons.file_download_outlined,
        title: '清理下载',
        subtitle: '已下载附件：${_formatBytes(bytes, emptyLabel: '暂无文件')}',
        hasData: bytes > 0,
        busy: _clearingDownloads,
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
      icon: Icons.cleaning_services_outlined,
      title: '清理缓存',
      subtitle: subtitle,
      hasData: (bytes ?? 0) > 0,
      busy: _clearingCache,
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
          icon: Icons.system_update_alt,
          title: '检查更新',
          // 检查要等两个镜像各 10 秒超时，期间必须让用户看到"在检查"，
          // 否则点完像没反应（这也是之前误以为"必须长按"的原因之一）
          subtitle: _checkingUpdate ? '正在检查…' : version,
          busy: _checkingUpdate,
          onTap: _checkingUpdate ? null : _checkUpdate,
          onLongPress: _onVersionLongPress,
          trailing: TextButton(
            onPressed: _checkingUpdate ? null : _checkUpdate,
            child: Text(
              _checkingUpdate ? '检查中' : '检查',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: _checkingUpdate
                    ? context.palette.textMuted
                    : context.palette.usstRedText,
              ),
            ),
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
    AppToast.show(context, '已开启内部模式');
  }
}
