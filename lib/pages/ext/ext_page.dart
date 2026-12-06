import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app_palette.dart';
import '../../app_skin.dart';
import '../../app_tokens.dart';
import '../../data/app_appearance.dart';
import '../../data/app_exception.dart';
import '../../data/ext/ext_models.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_layout.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/app_toast.dart';
import 'ext_view_page.dart';

/// 扩展管理页：导入 `.ltplug` 签名扩展包、查看权限、启停与卸载。
class ExtPage extends StatefulWidget {
  const ExtPage({super.key});

  @override
  State<ExtPage> createState() => _ExtPageState();
}

class _ExtPageState extends State<ExtPage> {
  bool _importing = false;

  @override
  void initState() {
    super.initState();
    unawaited(ExtHost.instance.bootstrap());
  }

  Future<void> _importPackage() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final isMobile =
          !kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.android ||
              defaultTargetPlatform == TargetPlatform.iOS);
      final file = await openFile(
        acceptedTypeGroups: isMobile
            ? const <XTypeGroup>[XTypeGroup(label: '所有文件')]
            : const <XTypeGroup>[
                XTypeGroup(
                  label: '理堂扩展包',
                  extensions: <String>['ltplug', 'json'],
                ),
                XTypeGroup(label: '所有文件'),
              ],
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final raw = utf8.decode(bytes);
      final result = await ExtHost.instance.installFromJsonWithResult(raw);
      if (!mounted) return;
      AppToast.show(context, _installToastMessage(result));
    } on AppException catch (e) {
      if (mounted) AppToast.show(context, e.message);
    } catch (_) {
      if (mounted) AppToast.show(context, '读取或解析扩展包失败');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importFromClipboard() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      final raw = data?.text?.trim() ?? '';
      if (raw.isEmpty) {
        if (mounted) AppToast.show(context, '剪贴板为空，请先复制扩展包 JSON 内容');
        return;
      }
      final result = await ExtHost.instance.installFromJsonWithResult(raw);
      if (!mounted) return;
      AppToast.show(context, _installToastMessage(result));
    } on AppException catch (e) {
      if (mounted) AppToast.show(context, e.message);
    } catch (_) {
      if (mounted) AppToast.show(context, '剪贴板内容不是有效的扩展包');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _toggleEnabled(ExtRecord record, bool enabled) async {
    await ExtHost.instance.setEnabled(record.id, enabled);
    if (!enabled &&
        record.package.isTheme &&
        AppAppearance.instance.skinId.value == extSkinId(record.id)) {
      await AppAppearance.instance.setSkinId(kDefaultSkinId);
    }
    if (!mounted) return;
    AppToast.show(
      context,
      enabled ? '已启用「${record.package.name}」' : '已停用「${record.package.name}」',
    );
  }

  Future<void> _showDetails(ExtRecord record) async {
    final pkg = record.package;
    final permText = pkg.permissions.isEmpty
        ? '无特殊权限'
        : pkg.permissions.map((p) => '• ${p.label}（${p.code}）').join('\n');
    final uiModeLabel = pkg.isTheme
        ? '主题皮肤'
        : (pkg.isNativeUi ? '原生声明式' : '沙箱网页');
    final remove = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: '${pkg.name} v${pkg.version}',
        message:
            '${pkg.description.isEmpty ? '无描述信息' : pkg.description}\n\n'
            '标识：${pkg.id}\n'
            '渲染模式：$uiModeLabel\n'
            '签名密钥：${pkg.keyId}\n'
            '声明权限：\n$permText',
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '关闭', result: false),
          AppAlertAction<bool>(label: '卸载', result: true, destructive: true),
        ],
      ),
    );
    if (remove == true && mounted) {
      if (AppAppearance.instance.skinId.value == extSkinId(record.id)) {
        await AppAppearance.instance.setSkinId(kDefaultSkinId);
      }
      await ExtHost.instance.uninstall(record.id);
      if (mounted) {
        AppToast.show(context, '已卸载「${pkg.name}」');
      }
    }
  }

  Future<void> _openRecord(ExtRecord record) async {
    if (!record.enabled) {
      AppToast.show(context, '请先启用该扩展');
      return;
    }
    if (record.package.isTheme) {
      final targetSkin = extSkinId(record.id);
      final active = AppAppearance.instance.skinId.value == targetSkin;
      final nextSkin = active ? kDefaultSkinId : targetSkin;
      await AppAppearance.instance.setSkinId(nextSkin);
      if (mounted) {
        AppToast.show(
          context,
          active ? '已切回「理堂默认」主题' : '已启用主题「${record.package.name}」',
        );
      }
      return;
    }
    if (record.package.hasUi) {
      await Navigator.of(context)
          .push(appRoute<void>((_) => ExtViewPage(pluginId: record.id)));
      return;
    }
    unawaited(_showDetails(record));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('扩展'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.content_paste_go_outlined),
            tooltip: '从剪贴板导入',
            onPressed: _importing ? null : _importFromClipboard,
          ),
          IconButton(
            icon: const Icon(Icons.add_rounded),
            tooltip: '导入扩展包',
            onPressed: _importing ? null : _importPackage,
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = AppLayout.horizontalInset(
            constraints.maxWidth,
            maxContentWidth: AppContentWidth.standard,
            minHorizontal: AppSpace.lg,
          );
          return ListenableBuilder(
            listenable: Listenable.merge(<Listenable>[
              ExtHost.instance.records,
              AppAppearance.instance.skinId,
            ]),
            builder: (context, _) {
              final records = ExtHost.instance.records.value;
              final activeSkinId = AppAppearance.instance.skinId.value;
              return AppScrollList.children(
                padding: EdgeInsets.only(
                  left: hPad,
                  right: hPad,
                  top: AppSpace.sm,
                  bottom: AppSpace.xxxl,
                ),
                children: <Widget>[
                  if (records.isEmpty)
                    _emptyCard(p)
                  else ...<Widget>[
                    const AppGroupHeader('已安装'),
                    AppListGroup(
                      children: <Widget>[
                        for (final record in records)
                          _recordTile(p, record, activeSkinId),
                      ],
                    ),
                    const SizedBox(height: AppSpace.md),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.xs,
                      ),
                      child: Text(
                        '扩展仅可读取自身声明的受控能力，无法访问教务密码或原始会话 Cookie；点击右侧开关可随时停用。',
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                          height: AppType.lineNormal,
                        ),
                      ),
                    ),
                  ],
                ],
              );
            },
          );
        },
      ),
    );
  }

  Widget _emptyCard(AppPalette p) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpace.xl),
      child: AppListGroup(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.all(AppSpace.xl),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                Icon(Icons.extension_outlined, size: 40, color: p.textMuted),
                const SizedBox(height: AppSpace.md),
                Text(
                  '尚未安装扩展',
                  style: TextStyle(
                    fontSize: AppType.headline,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '支持导入经开发者公钥验签的 .ltplug 扩展包；安装后将在本地保留，不随应用更新丢失。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textSecondary,
                    height: AppType.lineNormal,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                OutlinedButton.icon(
                  onPressed: _importing ? null : _importPackage,
                  icon: const Icon(Icons.file_open_outlined, size: 18),
                  label: Text(_importing ? '正在导入…' : '导入扩展包'),
                ),
                const SizedBox(height: AppSpace.xs),
                TextButton(
                  onPressed: _importing ? null : _importFromClipboard,
                  child: const Text('从剪贴板导入'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _installToastMessage(ExtInstallResult result) {
    final pkg = result.record.package;
    switch (result.outcome) {
      case ExtInstallOutcome.installed:
        return '已安装扩展「${pkg.name}」v${pkg.version}';
      case ExtInstallOutcome.upgraded:
        return '已将「${pkg.name}」从 v${result.previousVersion} 升级至 v${pkg.version}';
      case ExtInstallOutcome.downgraded:
        return '已将「${pkg.name}」从 v${result.previousVersion} 覆盖为 v${pkg.version}';
      case ExtInstallOutcome.reinstalled:
        return '已覆盖安装「${pkg.name}」v${pkg.version}（内容已更新）';
      case ExtInstallOutcome.unchanged:
        return '「${pkg.name}」v${pkg.version} 已是当前版本，无需重复导入';
    }
  }

  Widget _recordTile(AppPalette p, ExtRecord record, String activeSkinId) {
    final pkg = record.package;
    final perms = pkg.isTheme
        ? '主题皮肤（纯声明式配色）'
        : pkg.permissions.isEmpty
        ? '无特殊权限'
        : pkg.permissions.map((e) => e.label).join(' · ');
    final subtitle = pkg.description.isEmpty
        ? 'v${pkg.version} · $perms'
        : '${pkg.description}\nv${pkg.version} · $perms';
    final isThemeActive =
        pkg.isTheme && record.enabled && activeSkinId == extSkinId(record.id);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: <Widget>[
        Expanded(
          child: AppTile(
            icon: pkg.isTheme
                ? Icons.palette_outlined
                : pkg.hasUi
                ? Icons.extension_outlined
                : Icons.settings_ethernet,
            iconColor: record.enabled ? p.usstRedText : p.textMuted,
            title: pkg.name,
            subtitle: subtitle,
            trailing: isThemeActive
                ? AppTag(
                    '使用中',
                    dense: true,
                    emphasis: true,
                    color: p.usstRedText,
                    background: p.redTintBg,
                  )
                : null,
            onTap: () => unawaited(_openRecord(record)),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.info_outline, size: 20),
          tooltip: '详情与卸载',
          onPressed: () => _showDetails(record),
        ),
        Padding(
          padding: const EdgeInsets.only(right: AppSpace.md),
          child: Switch(
            value: record.enabled,
            onChanged: (value) => unawaited(_toggleEnabled(record, value)),
          ),
        ),
      ],
    );
  }
}
