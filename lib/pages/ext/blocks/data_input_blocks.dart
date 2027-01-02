part of '../ext_native_blocks.dart';

class _MetricGridWidget extends StatelessWidget {
  const _MetricGridWidget({required this.block, required this.inSheet});

  final ExtNativeMetricGridBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: LayoutBuilder(
        builder: (context, constraints) {
          var cols = block.columns;
          if (textScale >= 1.25 && cols > 2) cols = 2;
          if (constraints.maxWidth < 260 && cols > 2) cols = 2;
          final maxW = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : 320.0;
          final cellWidth = (maxW - (cols - 1) * AppSpace.md) / cols;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (block.title != null) ...<Widget>[
                Text(
                  block.title!,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: AppSpace.md),
              ],
              Wrap(
                spacing: AppSpace.md,
                runSpacing: AppSpace.md,
                children: <Widget>[
                  for (final metric in block.items)
                    SizedBox(
                      width: cellWidth > 0 ? cellWidth : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.xs,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                metric.value,
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: AppType.title3,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                  fontFeatures: AppType.numeric,
                                  height: AppType.lineTight,
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSpace.xxs),
                            Text(
                              metric.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _ProgressCardWidget extends StatelessWidget {
  const _ProgressCardWidget({required this.block, required this.inSheet});

  final ExtNativeProgressCardBlock block;
  final bool inSheet;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (fg, _, _) = extNativeToneColors(p, block.tone);
    final pct = (block.value * 100).round();
    final valueLabel = block.valueLabel ?? '$pct%';
    return Semantics(
      label: '${block.title}，$valueLabel',
      value: '$pct%',
      child: AppCard(
        bordered: inSheet,
        padding: const EdgeInsets.all(AppSpace.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        block.title,
                        style: TextStyle(
                          fontSize: AppType.callout,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      if (block.subtitle != null) ...<Widget>[
                        const SizedBox(height: AppSpace.xxs),
                        Text(
                          block.subtitle!,
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpace.md),
                Text(
                  valueLabel,
                  style: TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    fontFeatures: AppType.numeric,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.md),
            AppProgressBar(value: block.value, minHeight: 6, color: fg),
            if (block.footnote != null) ...<Widget>[
              const SizedBox(height: AppSpace.sm),
              Text(
                block.footnote!,
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textMuted,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TextFieldBlockWidget extends StatelessWidget {
  const _TextFieldBlockWidget({
    required this.block,
    required this.inSheet,
    this.inPanel = false,
    this.controller,
    this.focusNode,
    this.onChanged,
    this.onAction,
  });

  final ExtNativeTextFieldBlock block;
  final bool inSheet;
  final bool inPanel;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final ExtNativeTextFieldChangedCallback? onChanged;
  final ExtNativeActionCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final borderRadius = BorderRadius.circular(AppRadius.md);
    final border = OutlineInputBorder(
      borderRadius: borderRadius,
      borderSide: BorderSide(color: p.border),
    );
    final Widget inputField;
    if (block.searchStyle && controller != null) {
      inputField = AppSearchField(
        controller: controller!,
        focusNode: focusNode,
        hintText: block.placeholder.isEmpty ? '搜索' : block.placeholder,
        autofocus: block.autofocus,
        onChanged: (value) => onChanged?.call(block.id, value),
        onClear: () => onChanged?.call(block.id, ''),
      );
    } else {
      inputField = TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: block.autofocus,
        maxLines: block.maxLines,
        cursorColor: p.usstRedText,
        style: TextStyle(fontSize: AppType.body, color: p.textPrimary),
        decoration: InputDecoration(
          hintText: block.placeholder,
          hintStyle: TextStyle(fontSize: AppType.footnote, color: p.textMuted),
          filled: true,
          fillColor: p.surfaceSubtle,
          contentPadding: _insetPanelPadding,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: BorderSide(color: p.usstRed),
          ),
        ),
        onChanged: (value) => onChanged?.call(block.id, value),
      );
    }

    final trailing = block.trailingAction;
    final inputRow = trailing == null
        ? inputField
        : Row(
            children: <Widget>[
              Expanded(child: inputField),
              const SizedBox(width: AppSpace.sm),
              AppPressable(
                highlight: false,
                tooltip:
                    trailing.tooltip ??
                    (trailing.label.isNotEmpty ? trailing.label : trailing.id),
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: onAction == null
                    ? null
                    : _actionOnTap(trailing, onAction!),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: block.trailingActive ? p.redTintBg : p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: Center(
                    child: trailing.loading
                        ? const AppSpinner.inline()
                        : Icon(
                            extNativeIcon(trailing.icon),
                            size: 20,
                            color: block.trailingActive
                                ? p.usstRedText
                                : p.textSecondary,
                          ),
                  ),
                ),
              ),
            ],
          );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (block.label != null) ...<Widget>[
          Text(
            block.label!,
            style: TextStyle(
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w600,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
        inputRow,
      ],
    );
    if (inPanel) return body;
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.md),
      child: body,
    );
  }
}

class _ImageBlockWidget extends StatelessWidget {
  const _ImageBlockWidget({
    required this.block,
    required this.onAction,
    required this.inSheet,
    this.pluginId,
    this.inPanel = false,
  });

  final ExtNativeImageBlock block;
  final String? pluginId;
  final ExtNativeActionCallback onAction;
  final bool inSheet;
  final bool inPanel;

  static const double _maxFullWidthHeight = 520.0;
  static const int _maxBase64Length = 384 * 1024;
  static const int _maxDecodedDataUriCache = 64;
  static final RegExp _whitespacePattern = RegExp(r'\s+');
  static final LinkedHashMap<String, Uint8List> _decodedDataUriCache =
      LinkedHashMap<String, Uint8List>();

  ({File file, String cacheKey})? _resolveAssetFile() {
    final asset = block.asset;
    final id = pluginId;
    if (asset == null || id == null || id.isEmpty) return null;
    final pkg = ExtHost.instance.findRecord(id)?.package;
    if (pkg == null) return null;
    final file = ExtAssetResolver.resolveNativeImageFile(pkg, asset);
    if (file == null) return null;
    return (file: file, cacheKey: '${pkg.id}|${pkg.sha256Fingerprint}|$asset');
  }

  static Uint8List? _decodeDataUri(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.length > _maxBase64Length) return null;
    final cached = _decodedDataUriCache.remove(trimmed);
    if (cached != null) {
      _decodedDataUriCache[trimmed] = cached;
      return cached;
    }
    if (!trimmed.startsWith('data:image/png;base64,') &&
        !trimmed.startsWith('data:image/webp;base64,') &&
        !trimmed.startsWith('data:image/jpeg;base64,') &&
        !trimmed.startsWith('data:image/jpg;base64,') &&
        !trimmed.startsWith('data:image/gif;base64,')) {
      return null;
    }
    final comma = trimmed.indexOf(',');
    final b64 = trimmed.substring(comma + 1).replaceAll(_whitespacePattern, '');
    if (b64.isEmpty) return null;
    try {
      final bytes = base64Decode(b64);
      if (bytes.isEmpty) return null;
      if (_decodedDataUriCache.length >= _maxDecodedDataUriCache) {
        _decodedDataUriCache.remove(_decodedDataUriCache.keys.first);
      }
      _decodedDataUriCache[trimmed] = bytes;
      return bytes;
    } catch (_) {
      return null;
    }
  }

  Widget _buildErrorPlaceholder(AppPalette p, {double? width, double? height}) {
    return SizedBox(
      width: width ?? block.size,
      height: height ?? (block.fullWidth ? 160.0 : block.size),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              PhosphorIconsRegular.imageBroken,
              size: 28,
              color: p.textMuted,
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              '图片加载失败',
              style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnhancedImage(BuildContext context, AppPalette p) {
    final resolved = _resolveAssetFile();
    final file = resolved?.file;
    final bytes = file == null ? _decodeDataUri(block.dataUri) : null;
    final boxFit = block.fit == ExtNativeImageFit.cover
        ? BoxFit.cover
        : BoxFit.contain;
    final hasFixedBg = block.background != ExtNativeImageBackground.auto;
    final pad = hasFixedBg ? AppSpace.md : 0.0;
    final bgColor = (file == null && bytes == null)
        ? p.surfaceSubtle
        : switch (block.background) {
            ExtNativeImageBackground.light => AppPalette.light.card,
            ExtNativeImageBackground.dark => p.hud,
            ExtNativeImageBackground.auto => p.surfaceSubtle,
          };

    final dpr = MediaQuery.devicePixelRatioOf(context);
    int? computeCacheDim(double logicalDim) {
      if (!logicalDim.isFinite || logicalDim <= 0) return null;
      return (logicalDim * dpr).round().clamp(64, 2048);
    }

    ImageProvider<Object> resizeIfNeeded(
      ImageProvider<Object> provider,
      int? cacheWidth,
      int? cacheHeight,
    ) {
      if (cacheWidth == null && cacheHeight == null) return provider;
      return ResizeImage(
        provider,
        width: cacheWidth,
        height: cacheHeight,
        policy: ResizeImagePolicy.fit,
      );
    }

    Widget buildImageWidget({
      double? width,
      double? height,
      int? cacheWidth,
      int? cacheHeight,
    }) {
      if (file != null) {
        return Image(
          key: ValueKey<String>(resolved!.cacheKey),
          image: resizeIfNeeded(FileImage(file), cacheWidth, cacheHeight),
          width: width,
          height: height,
          fit: boxFit,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) =>
              _buildErrorPlaceholder(p, width: width, height: height),
        );
      }
      if (bytes != null) {
        return Image(
          image: resizeIfNeeded(MemoryImage(bytes), cacheWidth, cacheHeight),
          width: width,
          height: height,
          fit: boxFit,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) =>
              _buildErrorPlaceholder(p, width: width, height: height),
        );
      }
      return _buildErrorPlaceholder(p, width: width, height: height);
    }

    Widget imageBody;
    if (block.fullWidth) {
      final aspect = block.aspectRatio;
      final maxCacheH = computeCacheDim(_maxFullWidthHeight);
      imageBody = LayoutBuilder(
        builder: (_, constraints) {
          final cw = computeCacheDim(constraints.maxWidth);
          return aspect != null
              ? AspectRatio(
                  aspectRatio: aspect,
                  child: buildImageWidget(
                    width: double.infinity,
                    height: double.infinity,
                    cacheWidth: cw,
                  ),
                )
              : ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxHeight: _maxFullWidthHeight,
                  ),
                  child: buildImageWidget(
                    width: double.infinity,
                    cacheWidth: cw,
                    cacheHeight: maxCacheH,
                  ),
                );
        },
      );
    } else {
      final dim = computeCacheDim(block.size);
      imageBody = buildImageWidget(
        width: block.size,
        height: block.size,
        cacheWidth: dim,
        cacheHeight: dim,
      );
    }

    Widget framed = ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: ColoredBox(
        color: bgColor,
        child: Padding(padding: EdgeInsets.all(pad), child: imageBody),
      ),
    );

    if (block.actionId != null) {
      framed = AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: () => onAction(block.actionId!, payload: block.payload),
        child: framed,
      );
    }

    final semantic = Semantics(
      image: true,
      label: block.tooltip ?? block.caption ?? '图片',
      child: framed,
    );
    return block.fullWidth ? semantic : Center(child: semantic);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final useLegacyDataImage =
        block.asset == null && !block.fullWidth && block.dataUri != null;
    final img = useLegacyDataImage
        ? Center(
            child: AppDataImage(
              dataUri: block.dataUri!,
              size: block.size,
              background: _mapImageBackground(block.background),
              semanticLabel: block.tooltip ?? block.caption ?? '图片',
              onTap: block.actionId == null
                  ? null
                  : () => onAction(block.actionId!, payload: block.payload),
            ),
          )
        : _buildEnhancedImage(context, p);

    if (block.caption == null) {
      return img;
    }
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: block.fullWidth
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.center,
      children: <Widget>[
        img,
        const SizedBox(height: AppSpace.md),
        Text(
          block.caption!,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
        ),
      ],
    );
    if (inPanel) return inner;
    return AppCard(
      bordered: inSheet,
      padding: const EdgeInsets.all(AppSpace.lg),
      child: inner,
    );
  }
}
