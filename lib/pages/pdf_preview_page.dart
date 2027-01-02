import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:open_filex/open_filex.dart';
import 'package:pdfx/pdfx.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_toast.dart';

/// 本地 PDF 预览（支持双指缩放）。
class PdfPreviewPage extends StatefulWidget {
  const PdfPreviewPage({
    super.key,
    required this.title,
    required this.path,
    this.trimBanner,
    this.onOpenFull,
  });

  final String title;
  final String path;
  final String? trimBanner;
  final VoidCallback? onOpenFull;

  @override
  State<PdfPreviewPage> createState() => _PdfPreviewPageState();
}

class _PdfPreviewPageState extends State<PdfPreviewPage> {
  PdfControllerPinch? _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final document = await PdfDocument.openFile(widget.path);
      if (!mounted) {
        await document.close();
        return;
      }
      _controller = PdfControllerPinch(document: Future.value(document));
      if (mounted) {
        setState(() {});
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'PDF 打开失败，请尝试用右上角其他应用打开');
      }
    }
  }

  Future<void> _openExternal() async {
    final result = await OpenFilex.open(widget.path);
    if (result.type != ResultType.done && mounted) {
      AppToast.show(
        context,
        result.message.isEmpty ? '没有可打开 PDF 的应用' : result.message,
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text(widget.title),
        actions: <Widget>[
          IconButton(
            tooltip: '下载 / 用其他应用打开',
            icon: const Icon(PhosphorIconsRegular.downloadSimple, size: 20),
            onPressed: _openExternal,
          ),
        ],
      ),
      body: _error != null
          ? Center(
              child: Text(_error!, style: TextStyle(color: p.textSecondary)),
            )
          : _controller == null
          ? const Center(child: AppSpinner())
          : Column(
              children: <Widget>[
                if (widget.trimBanner != null)
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                      vertical: AppSpace.sm,
                    ),
                    decoration: BoxDecoration(
                      color: p.card,
                      border: Border(bottom: BorderSide(color: p.divider)),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          PhosphorIconsRegular.scissors,
                          size: 16,
                          color: p.usstRedText,
                        ),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text(
                            widget.trimBanner!,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        if (widget.onOpenFull != null)
                          TextButton(
                            onPressed: widget.onOpenFull,
                            child: const Text('查看完整原件'),
                          ),
                      ],
                    ),
                  ),
                Expanded(child: PdfViewPinch(controller: _controller!)),
              ],
            ),
    );
  }
}
