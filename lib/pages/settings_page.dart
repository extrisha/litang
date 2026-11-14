import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../widgets/app_tile.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_surfaces.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_appearance.dart';
import '../data/internal/internal_settings.dart';
import '../data/attachment_cache.dart';
import '../services/update_service.dart';
import 'update_page.dart';
import 'internal_mode_page.dart';
import 'widget_settings_page.dart';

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
      appBar: AppBar(
        title: const Text('设置'),
        backgroundColor: p.bg,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: <Widget>[
          const AppGroupHeader('外观'),
          _group(<Widget>[
            _appearanceTile(),
            _tile(
              icon: Icons.widgets_outlined,
              title: '桌面小组件',
              onTap: () =>
                  Navigator.of(context)
                      .push(appRoute<void>((_) => const WidgetSettingsPage())),
            ),
          ]),
          const AppGroupHeader('存储'),
          _group(<Widget>[_cacheTile()]),
          const AppGroupHeader('更新'),
          _group(<Widget>[_updateTile()]),
          ValueListenableBuilder<InternalSettings>(
            valueListenable: InternalMode.instance.settings,
            builder: (context, settings, _) {
              if (!settings.enabled) return const SizedBox.shrink();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const AppGroupHeader('内部'),
                  _group(<Widget>[
                    _tile(
                      icon: Icons.monitor_heart_outlined,
                      title: '签到监控',
                      onTap: () => Navigator.of(
                        context,
                      ).push(appRoute<void>((_) => const InternalModePage())),
                    ),
                  ]),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// iOS 风格：一张白底圆角卡片包住若干行，行间用内缩细线分隔。
  Widget _group(List<Widget> children) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(const AppInsetDivider());
      }
      rows.add(children[i]);
    }
    // 用 Material 而不是 Container：ListTile 的水波纹画在最近的 Material 上，
    // 外面套一层带背景色的 DecoratedBox 会把它盖住（框架会直接 assert）。
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }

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
  ///
  /// 副标题写明"仍在适配中"是有意为之：`AppColors` 还是浅色常量，深色下
  /// 只有换成 `context.palette` 的界面才会变深。
  Widget _appearanceTile() {
    return ValueListenableBuilder<AppearanceMode>(
      valueListenable: AppAppearance.instance.mode,
      builder: (context, mode, _) {
        final p = context.palette;
        return _tile(
          icon: Icons.dark_mode_outlined,
          title: '深色模式',
          subtitle: mode == AppearanceMode.dark ? '页面仍在校准，部分界面还是浅色' : null,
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
                          color: context.palette.usstRed,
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

  Widget _cacheTile() {
    return ValueListenableBuilder<int>(
      valueListenable: AttachmentCache.sizeNotifier,
      builder: (context, bytes, _) {
        final label = bytes <= 0
            ? '暂无文件'
            : bytes < 1024 * 1024
            ? '${(bytes / 1024).toStringAsFixed(0)} KB'
            : '${(bytes / 1024 / 1024).toStringAsFixed(1)} MB';
        // 整行可点：之前只有右侧那个小「清理」能点，点行本身没反应
        return AppTile(
          icon: Icons.cleaning_services_outlined,
          title: '清理下载文件',
          subtitle: '下载文件夹：$label',
          onTap: _clearCache,
          // 右侧做成真正的按钮：整行能点，但这里也是明确的点击热区
          trailing: TextButton(
            onPressed: _clearCache,
            child: Text(
              bytes <= 0 ? '无需清理' : '清理',
              style: TextStyle(
                fontSize: AppType.footnote,
                color: bytes <= 0
                    ? context.palette.textMuted
                    : context.palette.usstRed,
              ),
            ),
          ),
        );
      },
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
                    : context.palette.usstRed,
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _clearCache() async {
    await AttachmentCache.clear();
    if (!mounted) return;
    AppToast.show(context, '下载文件已清理');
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
