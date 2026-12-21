import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_pressable.dart';

/// 本地 Base64 Data URI 图片的背景模式（用于适配深浅色模式下的透明或高对比图像）。
enum AppDataImageBackground { auto, light, dark }

/// 本地 Base64 Data URI 图片渲染组件。
class AppDataImage extends StatefulWidget {
  const AppDataImage({
    super.key,
    required this.dataUri,
    this.size = 220,
    this.background = AppDataImageBackground.auto,
    this.semanticLabel = '图片',
    this.errorText = '图片加载失败',
    this.onTap,
  });

  final String dataUri;
  final double size;
  final AppDataImageBackground background;
  final String semanticLabel;
  final String errorText;
  final VoidCallback? onTap;

  @override
  State<AppDataImage> createState() => _AppDataImageState();
}

class _AppDataImageState extends State<AppDataImage> {
  static const int _maxBase64Length = 384 * 1024;

  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = _decodeDataUri(widget.dataUri);
  }

  @override
  void didUpdateWidget(covariant AppDataImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dataUri != widget.dataUri) {
      _bytes = _decodeDataUri(widget.dataUri);
    }
  }

  static Uint8List? _decodeDataUri(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > _maxBase64Length) return null;
    if (!trimmed.startsWith('data:image/')) return null;
    final comma = trimmed.indexOf(',');
    if (comma <= 0 || !trimmed.substring(0, comma).contains(';base64')) {
      return null;
    }
    final b64 = trimmed.substring(comma + 1).replaceAll(RegExp(r'\s+'), '');
    if (b64.isEmpty) return null;
    try {
      final bytes = base64Decode(b64);
      return bytes.isEmpty ? null : bytes;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bytes = _bytes;
    final hasFixedBg = widget.background != AppDataImageBackground.auto;
    final pad = hasFixedBg ? AppSpace.md : 0.0;
    final bgColor = bytes == null
        ? p.surfaceSubtle
        : switch (widget.background) {
            AppDataImageBackground.light => Colors.white,
            AppDataImageBackground.dark => p.hud,
            AppDataImageBackground.auto => p.surfaceSubtle,
          };

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.maxWidth.isFinite
            ? constraints.maxWidth - pad * 2
            : widget.size;
        final availH = constraints.maxHeight.isFinite
            ? constraints.maxHeight - pad * 2
            : widget.size;
        final maxAvail = math.min(availW, availH);
        final renderSize = maxAvail.clamp(0.0, widget.size).toDouble();

        final inner = bytes != null && renderSize > 0
            ? Image.memory(
                bytes,
                width: renderSize,
                height: renderSize,
                fit: BoxFit.contain,
                filterQuality: FilterQuality.none,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _buildErrorBox(p, renderSize),
              )
            : _buildErrorBox(p, renderSize);

        return ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.md),
          child: ColoredBox(
            color: bgColor,
            child: Padding(padding: EdgeInsets.all(pad), child: inner),
          ),
        );
      },
    );

    final label = bytes != null ? widget.semanticLabel : widget.errorText;
    if (widget.onTap == null) {
      return Semantics(label: label, image: bytes != null, child: content);
    }
    return Semantics(
      label: label,
      button: true,
      child: AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: widget.onTap,
        child: content,
      ),
    );
  }

  Widget _buildErrorBox(AppPalette p, double renderSize) {
    final boxSize = renderSize > 0 ? renderSize : widget.size;
    return SizedBox(
      width: boxSize,
      height: boxSize,
      child: Center(
        child: Text(
          widget.errorText,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.footnote, color: p.textSecondary),
        ),
      ),
    );
  }
}
