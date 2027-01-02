import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:image_picker/image_picker.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/app_exception.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_toast.dart';
import 'simple_web_page.dart';

/// 学习通拍照签到原生页：拍照/选图 → 上传云盘拿 `objectId` → `stuSignajax` 提交。
class ChaoxingPhotoSignPage extends StatefulWidget {
  const ChaoxingPhotoSignPage({
    super.key,
    required this.activity,
    required this.client,
    required this.fallbackUrl,
  });

  final ChaoxingActivity activity;
  final ChaoxingClient client;
  final String fallbackUrl;

  @override
  State<ChaoxingPhotoSignPage> createState() => _ChaoxingPhotoSignPageState();
}

class _ChaoxingPhotoSignPageState extends State<ChaoxingPhotoSignPage> {
  final ImagePicker _picker = ImagePicker();
  Uint8List? _bytes;
  String _filename = 'sign.jpg';
  bool _submitting = false;
  bool _picking = false;

  Future<void> _pick(ImageSource source) async {
    if (_submitting || _picking) return;
    _picking = true;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 85,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _filename = file.name.isNotEmpty ? file.name : 'sign.jpg';
      });
    } catch (e) {
      debugPrint('[sign] 获取图片失败: $e');
      if (mounted) {
        AppToast.show(context, '获取图片失败，请重新选择图片后重试');
      }
    } finally {
      _picking = false;
    }
  }

  Future<void> _submit() async {
    final bytes = _bytes;
    if (bytes == null || _submitting) return;
    setState(() => _submitting = true);
    try {
      final objectId = await widget.client.uploadSignPhoto(bytes, _filename);
      final result = await widget.client.submitGeneralSign(
        activeId: widget.activity.id,
        objectId: objectId,
      );
      if (!mounted) return;
      AppToast.show(context, result.message);
      if (result.success) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      debugPrint('[sign] 学习通拍照签到失败: $e');
      if (mounted) {
        AppToast.show(
          context,
          AppException.messageOf(e, fallback: '签到失败，请检查网络后重试'),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openWebFallback() async {
    await Navigator.of(context).pushReplacement(
      appRoute<void>(
        (_) => SimpleWebPage(
          title: '${widget.activity.courseName} · 签到',
          url: widget.fallbackUrl,
          cookies: widget.client.jar.cookies,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bytes = _bytes;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: Text('${widget.activity.courseName} · 拍照签到'),
        actions: <Widget>[
          TextButton(
            onPressed: _submitting ? null : _openWebFallback,
            child: const Text('网页签'),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                widget.activity.name,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Expanded(
                child: AppCard(
                  padding: EdgeInsets.zero,
                  clipBehavior: Clip.antiAlias,
                  onTap: bytes == null
                      ? () => _pick(
                          AppMotion.isDesktop
                              ? ImageSource.gallery
                              : ImageSource.camera,
                        )
                      : null,
                  child: bytes == null
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              Icon(
                                AppMotion.isDesktop
                                    ? PhosphorIconsRegular.images
                                    : PhosphorIconsRegular.camera,
                                size: 44,
                                color: p.textMuted,
                              ),
                              const SizedBox(height: AppSpace.sm),
                              Text(
                                AppMotion.isDesktop ? '点击选择图片' : '点击拍照',
                                style: TextStyle(
                                  fontSize: AppType.footnote,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Image.memory(bytes, fit: BoxFit.contain),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              if (!AppMotion.isDesktop || bytes != null) ...<Widget>[
                Row(
                  children: <Widget>[
                    if (!AppMotion.isDesktop && bytes != null) ...<Widget>[
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _submitting
                              ? null
                              : () => _pick(ImageSource.camera),
                          icon: const Icon(
                            PhosphorIconsRegular.camera,
                            size: 18,
                          ),
                          label: const Text('重拍'),
                        ),
                      ),
                      const SizedBox(width: AppSpace.sm),
                    ],
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _submitting
                            ? null
                            : () => _pick(ImageSource.gallery),
                        icon: const Icon(PhosphorIconsRegular.images, size: 18),
                        label: Text(
                          AppMotion.isDesktop
                              ? '重新选择图片'
                              : (bytes == null ? '从相册选择' : '相册'),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.sm),
              ],
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: p.usstRed,
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                ),
                onPressed: bytes != null && !_submitting ? _submit : null,
                child: _submitting
                    ? const AppSpinner.onBrand()
                    : const Text('上传并签到'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
