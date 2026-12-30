import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart'
    show compute, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app_palette.dart';
import '../../app_skin.dart';
import '../../app_tokens.dart';
import '../../data/app_appearance.dart';
import '../../data/app_exception.dart';
import '../../data/ext/ext_models.dart';
import '../../data/ext/ext_verifier.dart';
import '../../data/file_size.dart';
import '../../services/ext/ext_host.dart';
import '../../widgets/app_alert.dart';
import '../../widgets/app_layout.dart';
import '../../widgets/app_overlays.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_tile.dart';
import '../../widgets/app_toast.dart';
import 'ext_plugin_icon.dart';
import 'ext_view_page.dart';

/// 扩展管理页：导入 `.ltplug` 或 JSON 扩展包、查看权限、启停与卸载。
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
      final fileSize = await file.length();
      if (fileSize > kExtMaxArchiveBytes) {
        throw const ExtException.parse('扩展包体积超出 64 MB 上限');
      }
      if (file.path.isNotEmpty) {
        await _confirmInstallFile(File(file.path));
      } else {
        final bytes = await file.readAsBytes();
        await _confirmInstallBytes(bytes);
      }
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
      final raw = data?.text ?? '';
      if (raw.trim().isEmpty) {
        if (mounted) AppToast.show(context, '剪贴板为空，请先复制扩展包 JSON 内容');
        return;
      }
      await _confirmInstall(raw);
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

  static const _disclaimer = '第三方或自定义扩展由来源方与使用者自行负责，理堂开发者不对其内容、安全性或合规性背书。';

  Future<void> _showHelp() async {
    final open = await showAppDialog<bool>(
      context: context,
      builder: (_) => AppAlertDialog<bool>(
        title: '扩展说明与开发文档',
        message:
            '可从文件导入无签名 .ltplug（支持单文件 JSON 或最大 64 MB 的多文件归档包），也可从剪贴板导入纯 JSON 扩展包。请先核实来源。\n\n'
            '沙箱网页在离线隔离环境中运行，原生声明式扩展由理堂绘制界面，主题皮肤只调整配色。\n\n'
            '高敏权限默认关闭，可在详情中逐项开启或撤销。更新时保留仍声明的授权，新增权限默认关闭。\n\n'
            '$_disclaimer',
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '关闭', result: false),
          AppAlertAction<bool>(label: '开发文档', result: true),
        ],
      ),
    );
    if (open != true) return;
    try {
      if (await launchUrl(
        Uri.parse(kExtDocsUrl),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {
      // 系统可能没有可用的外部浏览器。
    }
    if (mounted) AppToast.show(context, '无法打开开发文档，请访问 $kExtDocsUrl');
  }

  Widget _helpButton() =>
      TextButton(onPressed: _showHelp, child: const Text('查看扩展说明与开发文档'));

  Future<void> _confirmInstall(String raw) =>
      _confirmInstallBytes(Uint8List.fromList(utf8.encode(raw)));

  Future<void> _confirmInstallFile(File sourceFile) async {
    final pkg = await ExtVerifier.inspectFileForPreview(sourceFile);
    await _confirmInstallParsed(
      pkg,
      performInstall: (selected) => ExtHost.instance.installFromFileWithResult(
        sourceFile,
        grantedHighRiskPermissions: selected,
        preverifiedPreview: pkg,
      ),
    );
  }

  Future<void> _confirmInstallBytes(Uint8List bytes) async {
    final pkg = (bytes.length > 64 * 1024 || ExtVerifier.isZipBytes(bytes))
        ? await compute(ExtVerifier.verifyAndParseBytes, bytes)
        : ExtVerifier.verifyAndParseBytes(bytes);
    await _confirmInstallParsed(
      pkg,
      performInstall: (selected) => ExtHost.instance.installFromBytesWithResult(
        bytes,
        grantedHighRiskPermissions: selected,
        preverifiedPreview: pkg,
      ),
    );
  }

  Future<void> _confirmInstallParsed(
    ExtPackage pkg, {
    required Future<ExtInstallResult> Function(Set<ExtPermission> selected)
    performInstall,
  }) async {
    final host = ExtHost.instance;
    await host.bootstrap();
    if (!mounted) return;
    final previous = host.findRecord(pkg.id);
    final requireRegrant =
        previous != null &&
        pkg.sha256Fingerprint != previous.package.sha256Fingerprint &&
        (compareExtVersions(pkg.version, previous.package.version) <= 0 ||
            !previous.package.allowedHosts.containsAll(pkg.allowedHosts));
    final selected = requireRegrant
        ? <ExtPermission>{}
        : pkg.highRiskPermissions.intersection(
            previous?.grantedHighRiskPermissions ?? const <ExtPermission>{},
          );
    final confirmed = await _packageDialog(
      pkg,
      selected,
      confirmLabel: previous == null ? '确认安装' : '确认更新',
    );
    if (confirmed != true || !mounted) return;
    final result = await performInstall(selected);
    if (mounted) AppToast.show(context, _installToastMessage(result));
  }

  Future<bool?> _packageDialog(
    ExtPackage pkg,
    Set<ExtPermission> selected, {
    String? confirmLabel,
  }) {
    final details = confirmLabel == null;
    final ordinary = pkg.permissions.where((p) => !p.isHighRisk);
    final mode = pkg.isTheme ? '主题皮肤' : (pkg.isNativeUi ? '原生声明式' : '沙箱网页');
    final sensitive = pkg.highRiskPermissions;
    var saving = false;
    return showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refresh) {
          final p = context.palette;
          Future<void> toggle(ExtPermission permission, bool value) async {
            if (details) {
              refresh(() => saving = true);
              try {
                await ExtHost.instance.setHighRiskPermission(
                  pkg.id,
                  permission,
                  value,
                );
              } catch (_) {
                if (context.mounted) AppToast.show(context, '保存权限失败');
                return;
              } finally {
                if (context.mounted) refresh(() => saving = false);
              }
              if (!context.mounted) return;
            }
            refresh(() {
              if (value) {
                selected.add(permission);
              } else {
                selected.remove(permission);
              }
            });
          }

          return Dialog(
            backgroundColor: p.card,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.lg),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: <Widget>[
                      ExtPluginIcon(package: pkg, size: 36),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Text(
                          '${pkg.name} v${pkg.version}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.headline,
                            color: p.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpace.md),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('标识：${pkg.id}\n渲染模式：$mode'),
                          if (pkg.isArchive)
                            Text(
                              '包格式：多文件归档（${pkg.assetEntries.length} 个文件'
                              '${pkg.packageByteLength > 0 ? ' · ${FileSizeFmt.format(pkg.packageByteLength)}' : ''}）',
                            ),
                          Text(
                            pkg.description.isEmpty ? '无描述信息' : pkg.description,
                          ),
                          if (pkg.allowedHosts.isNotEmpty)
                            Text('允许域名：${pkg.allowedHosts.join('、')}'),
                          const SizedBox(height: AppSpace.md),
                          Text(ordinary.isEmpty ? '普通权限：无' : '普通权限'),
                          for (final permission in ordinary)
                            Text('• ${permission.label}（${permission.code}）'),
                          if (sensitive.isNotEmpty) ...[
                            const SizedBox(height: AppSpace.md),
                            Text(
                              '高敏权限默认关闭。开启后可能共享身份、网络数据或位置，请仅授权可信扩展。',
                              style: TextStyle(
                                color: p.usstRedText,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            for (final permission in sensitive)
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  '${permission.label}（${permission.code}）',
                                ),
                                subtitle: Text(permission.description),
                                value: selected.contains(permission),
                                onChanged: saving
                                    ? null
                                    : (v) => toggle(permission, v),
                              ),
                          ],
                          if (!details) ...[
                            const SizedBox(height: AppSpace.md),
                            Text(
                              _disclaimer,
                              style: TextStyle(
                                fontSize: AppType.footnote,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpace.sm),
                  Wrap(
                    alignment: WrapAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogContext).pop(false),
                        child: Text(details ? '关闭' : '取消'),
                      ),
                      TextButton(
                        onPressed: saving
                            ? null
                            : () => Navigator.of(dialogContext).pop(true),
                        child: Text(
                          confirmLabel ?? '卸载',
                          style: TextStyle(color: p.usstRedText),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showDetails(ExtRecord record) async {
    final pkg = record.package;
    final remove = await _packageDialog(
      pkg,
      record.grantedHighRiskPermissions.toSet(),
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
            icon: const Icon(Icons.help_outline_rounded),
            tooltip: '扩展说明与开发文档',
            onPressed: _showHelp,
          ),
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
                        '点击详情可单独管理高敏权限。右侧开关可停用整个扩展。',
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                          height: AppType.lineNormal,
                        ),
                      ),
                    ),
                    _helpButton(),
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
                  '可导入 .ltplug 扩展包或纯 JSON。请核实来源，高敏权限默认关闭。',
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
                _helpButton(),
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
        return '「${pkg.name}」v${pkg.version} 已是当前版本，权限设置已保存';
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
            leading: ExtPluginIcon(
              package: pkg,
              enabled: record.enabled,
              size: 36,
            ),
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
