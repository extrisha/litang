import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';

import '../data/app_exception.dart';
import '../data/attachment_cache.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/lms/homework_api.dart';
import '../data/lms/tronclass_auth.dart';
import '../pages/docx_text_page.dart';
import '../pages/image_preview_page.dart';
import '../pages/pdf_preview_page.dart';
import 'app_alert.dart';
import 'app_overlays.dart';
import 'app_routes.dart';
import 'app_toast.dart';
import 'auth_gate.dart';

/// 本地附件预览与打开分发：图片 / PDF / DOCX 内置预览，其余格式交给系统应用。
class AttachmentPreview {
  AttachmentPreview._();

  /// Windows 端直接交给系统默认软件打开，不走内置预览页。
  static bool get useSystemOpener =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static bool canPreviewInApp(String name, {bool forcePdf = false}) {
    final lower = name.toLowerCase();
    return forcePdf ||
        isImageName(name) ||
        lower.endsWith('.pdf') ||
        lower.endsWith('.docx');
  }

  static Future<void> openLocal(
    BuildContext context, {
    required String name,
    required String path,
    bool forcePdf = false,
    bool openOtherDirectly = false,
    String externalMessageSuffix = '建议使用 WPS Office 或 Microsoft Office 打开。',
  }) async {
    if (useSystemOpener) {
      await openWithSystem(context, path: path, name: name);
      return;
    }
    final lower = name.toLowerCase();
    if (isImageName(name)) {
      await Navigator.of(
        context,
      ).push(appRoute<void>((_) => ImagePreviewPage(title: name, path: path)));
      return;
    }
    if (forcePdf || lower.endsWith('.pdf')) {
      await Navigator.of(context)
          .push(appRoute<void>((_) => PdfPreviewPage(title: name, path: path)));
      return;
    }
    if (lower.endsWith('.docx')) {
      await Navigator.of(context)
          .push(appRoute<void>((_) => DocxTextPage(title: name, path: path)));
      return;
    }
    if (openOtherDirectly) {
      await openWithSystem(context, path: path, name: name);
      return;
    }
    await showAppDialog<void>(
      context: context,
      builder: (_) => AppAlertDialog<void>(
        title: '下载完成',
        message: '$name 已保存。\n$externalMessageSuffix',
        actions: <AppAlertAction<void>>[
          AppAlertAction<void>(
            label: '打开',
            onPressed: () => unawaited(OpenFilex.open(path)),
          ),
          const AppAlertAction<void>(label: '关闭'),
        ],
      ),
    );
  }

  static Future<void> openWithSystem(
    BuildContext context, {
    required String path,
    String? name,
  }) async {
    final result = await OpenFilex.open(path);
    if (result.type != ResultType.done && context.mounted) {
      final fallback = name == null || name.isEmpty
          ? '没有可打开该附件的应用'
          : '已保存到下载目录：$name';
      AppToast.show(
        context,
        result.message.isEmpty ? fallback : result.message,
      );
    }
  }
}

/// 一网畅学附件下载、取消与预览状态控制器（`course_detail` / `homework` / `tron_content` 共用）。
class TronAttachmentRunner extends ChangeNotifier {
  int? _openingId;
  String? _downloadKey;
  bool _cancelled = false;
  bool _disposed = false;

  int? get openingId => _openingId;

  bool isOpening(int id) => _openingId == id;

  void cancel() {
    final key = _downloadKey;
    if (key == null) return;
    _cancelled = true;
    AttachmentCache.cancel(key);
  }

  Future<void> open(
    BuildContext context, {
    required int id,
    required String name,
    required int size,
    String? sizeLabel,
    bool ensureTronLogin = true,
    bool confirmBeforeExternal = false,
  }) async {
    if (_openingId != null) return;
    final canPreview = AttachmentPreview.canPreviewInApp(name);
    if (confirmBeforeExternal &&
        !AttachmentPreview.useSystemOpener &&
        !canPreview) {
      final ok = await showAppDialog<bool>(
        context: context,
        builder: (_) => AppAlertDialog<bool>(
          title: '下载附件',
          message:
              '$name'
              '${sizeLabel == null || sizeLabel.isEmpty ? '' : '（$sizeLabel）'}'
              '\n\n需要下载后用其他应用打开。',
          actions: const <AppAlertAction<bool>>[
            AppAlertAction<bool>(label: '取消', result: false),
            AppAlertAction<bool>(label: '下载', result: true),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;
      if (_disposed || _openingId != null) return;
    }

    _cancelled = false;
    _openingId = id;
    _notify();
    try {
      if (ensureTronLogin) {
        await TronclassAuth.instance.ensureLoggedIn();
        if (_disposed) return;
      }
      final client = JwglAuth.instance.client;
      if (client == null) {
        throw AppException(AppFailure.auth, AuthGate.tron.expiredMessage);
      }
      final api = HomeworkApi(client);
      _downloadKey = api.attachmentKey(id, size: size);
      final path = await api.cachedAttachment(id, name, size: size);
      _downloadKey = null;
      if (_disposed || !context.mounted) return;
      await AttachmentPreview.openLocal(
        context,
        name: name,
        path: path,
        openOtherDirectly: confirmBeforeExternal,
      );
    } catch (e) {
      if (!_cancelled && !_disposed && context.mounted) {
        AppToast.show(context, e is AppException ? e.message : '附件下载失败，请稍后重试');
      }
    } finally {
      _downloadKey = null;
      _cancelled = false;
      _openingId = null;
      _notify();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
