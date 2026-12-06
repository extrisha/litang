import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_layout.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../services/update_service.dart';

/// 发现新版本时的提示 + 下载进度。
///
/// [mandatory] 不传时按 [UpdateInfo.mandatory] 处理；显式传值时以调用方为准。
/// 为 true 时弹窗不可关闭、也没有「稍后」——用于云端把
/// `minVersionCode` 抬高、要求旧版本必须升级的场景。
Future<void> showUpdateDialog(
  BuildContext context,
  UpdateInfo info, {
  bool startup = false,
  bool? mandatory,
}) async {
  final p = context.palette;
  final force = mandatory ?? info.mandatory;
  final go = await showAppDialog<bool>(
    context: context,
    barrierDismissible: !force,
    builder: (_) => PopScope(
      canPop: !force,
      child: AppAlertDialog<bool>(
        title: force ? '需要更新后才能继续' : '发现新版本 ${info.version}',
        width: 300,
        body: SingleChildScrollView(
          child: AppCenteredContainer(
            maxWidth: AppContentWidth.reading,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  info.notes.isEmpty ? '建议更新到最新版本。' : info.notes,
                  style: const TextStyle(
                    fontSize: AppType.subhead,
                    height: AppType.lineLoose,
                  ),
                ),
                const SizedBox(height: AppSpace.md),
                Text(
                  _hintFor(info, force),
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(
            label: '手动下载',
            onPressed: () => _openReleasePage(),
          ),
          if (!force)
            AppAlertAction<bool>(label: startup ? '稍后' : '取消', result: false),
          AppAlertAction<bool>(
            label: info.packageKind == UpdatePackageKind.windowsPortable
                ? '下载便携包'
                : '下载并更新',
            result: true,
          ),
        ],
      ),
    ),
  );
  if (go != true || !context.mounted) return;
  await showAppDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateProgressDialog(info: info, mandatory: force),
  );
}

/// 自动下载失败时的兜底：直接开浏览器去 Release 页面下。
Future<void> _openReleasePage() async {
  try {
    await launchUrl(
      Uri.parse(UpdateService.releasePage),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {
    // 打不开就算了，用户还能自己搜
  }
}

String _hintFor(UpdateInfo info, bool force) {
  switch (info.packageKind) {
    case UpdatePackageKind.apk:
      return force
          ? '当前版本已停止支持，更新完成前无法使用。下载后会自动打开系统安装器。'
          : '下载后会自动打开系统安装器；部分手机需要在系统设置里允许「安装未知应用」。';
    case UpdatePackageKind.windowsSetup:
      return force
          ? '当前版本已停止支持，更新完成前无法使用。下载后将请求管理员授权，并自动覆盖更新当前目录后重启。'
          : '下载校验后将请求管理员授权并自动覆盖更新当前安装目录，完成后自动重启；若弹出 SmartScreen 提示请点「仍要运行」。';
    case UpdatePackageKind.windowsPortable:
      return '当前为便携版：下载校验后将自动打开压缩包所在目录，请关闭理堂后解压替换。';
  }
}

class _UpdateProgressDialog extends StatefulWidget {
  const _UpdateProgressDialog({required this.info, this.mandatory = false});

  final UpdateInfo info;
  final bool mandatory;

  @override
  State<_UpdateProgressDialog> createState() => _UpdateProgressDialogState();
}

class _UpdateProgressDialogState extends State<_UpdateProgressDialog> {
  double _progress = 0;
  String? _error;
  CancelToken _cancelToken = CancelToken();

  @override
  void initState() {
    super.initState();
    _run();
  }

  @override
  void dispose() {
    if (!_cancelToken.isCancelled) {
      _cancelToken.cancel('closed');
    }
    super.dispose();
  }

  Future<void> _run() async {
    final token = _cancelToken;
    try {
      final path = await UpdateService.download(
        widget.info,
        cancelToken: token,
        onProgress: (value) {
          if (mounted) setState(() => _progress = value);
        },
      );
      if (!mounted) return;
      final kind = widget.info.packageKind;
      await UpdateService.install(path, kind: kind);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (kind == UpdatePackageKind.windowsPortable) {
        AppToast.show(context, '已打开便携包所在目录，请解压替换');
      }
    } on UpdateCancelledException {
      return;
    } catch (e) {
      debugPrint('[update] 更新失败: $e');
      if (mounted) {
        setState(() {
          _error = AppException.messageOf(e, fallback: '下载或安装失败，请重试或改用手动下载');
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PopScope(
      canPop: !widget.mandatory,
      child: AppAlertDialog<void>(
        title: '正在下载更新',
        width: 300,
        body: _error != null
            ? Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: AppType.subhead, color: p.danger),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  AppProgressBar(
                    value: _progress <= 0 ? null : _progress,
                    minHeight: 4,
                    radius: AppRadius.micro,
                  ),
                  const SizedBox(height: AppSpace.snug),
                  Text(
                    '${(_progress * 100).clamp(0, 100).toStringAsFixed(0)}%',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
        actions: <AppAlertAction<void>>[
          if (_error == null && !widget.mandatory)
            AppAlertAction<void>(
              label: '取消',
              onPressed: () {
                if (!_cancelToken.isCancelled) {
                  _cancelToken.cancel('user');
                }
              },
            ),
          if (_error != null) ...<AppAlertAction<void>>[
            AppAlertAction<void>(
              label: '手动下载',
              dismiss: false,
              onPressed: _openReleasePage,
            ),
            AppAlertAction<void>(
              label: '重试',
              dismiss: false,
              onPressed: () {
                setState(() {
                  _error = null;
                  _progress = 0;
                  _cancelToken = CancelToken();
                });
                _run();
              },
            ),
            if (!widget.mandatory) const AppAlertAction<void>(label: '关闭'),
          ],
        ],
      ),
    );
  }
}
