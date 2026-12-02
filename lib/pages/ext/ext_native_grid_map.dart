import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_native_ui_models.dart';
import '../../widgets/app_pressable.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/async_state.dart';
import 'ext_native_blocks.dart';

/// 原生二维网格选座/点位图积木（对应 `grid_map`）。
class ExtNativeGridMapWidget extends StatefulWidget {
  const ExtNativeGridMapWidget({
    super.key,
    required this.block,
    required this.onAction,
  });

  final ExtNativeGridMapBlock block;
  final ExtNativeActionCallback onAction;

  @override
  State<ExtNativeGridMapWidget> createState() => _ExtNativeGridMapWidgetState();
}

class _ExtNativeGridMapWidgetState extends State<ExtNativeGridMapWidget> {
  static const double _cellSize = 36.0;
  static const double _cellGap = 5.0;
  static const double _cellStep = _cellSize + _cellGap;
  static const double _gridPad = AppSpace.lg;

  final TransformationController _transform = TransformationController();

  Size _viewportSize = Size.zero;
  String _lastBoundsSig = '';
  String? _lastFocusKey;
  String? _localSelectedKey;
  Offset? _pointerDownPos;
  int? _pointerDownId;

  late int _cellsFp;
  late _GridGeometry _geometry;
  ui.Picture? _basePicture;
  String _basePictureKey = '';

  @override
  void initState() {
    super.initState();
    _localSelectedKey = widget.block.selectedKey;
    _cellsFp = _cellsFingerprint(widget.block.cells);
    _geometry = _GridGeometry.fromCells(widget.block.cells);
    _transform.addListener(_clampTransformIfNeeded);
  }

  @override
  void didUpdateWidget(covariant ExtNativeGridMapWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.block.selectedKey != oldWidget.block.selectedKey) {
      _localSelectedKey = widget.block.selectedKey;
    }
    final nextFp = _cellsFingerprint(widget.block.cells);
    if (nextFp != _cellsFp) {
      _cellsFp = nextFp;
      _geometry = _GridGeometry.fromCells(widget.block.cells);
      _disposeBasePicture();
    }
    if (widget.block.focusKey != _lastFocusKey) {
      _lastFocusKey = widget.block.focusKey;
      final fk = widget.block.focusKey;
      if (fk != null && fk.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _focusOnKey(fk);
        });
      }
    }
  }

  @override
  void dispose() {
    _transform.removeListener(_clampTransformIfNeeded);
    _disposeBasePicture();
    _transform.dispose();
    super.dispose();
  }

  void _disposeBasePicture() {
    _basePicture?.dispose();
    _basePicture = null;
    _basePictureKey = '';
  }

  static int _cellsFingerprint(List<ExtNativeGridMapCell> cells) {
    var h = cells.length;
    for (final c in cells) {
      h = Object.hash(h, c.x, c.y, c.kind, c.status, c.key, c.label);
    }
    return h;
  }

  Size get _canvasSize {
    final cols = math.max(1, _geometry.maxX - _geometry.minX + 1);
    final rows = math.max(1, _geometry.maxY - _geometry.minY + 1);
    return Size(
      cols * _cellStep - _cellGap + _gridPad * 2,
      rows * _cellStep - _cellGap + _gridPad * 2,
    );
  }

  ui.Picture _ensureBasePicture(
    AppPalette palette,
    Color onAccentColor,
    bool onlyAvailable,
    Size canvasSize,
  ) {
    final key =
        '$_cellsFp:${onlyAvailable ? 1 : 0}:${palette.card.toARGB32()}:${palette.usstRed.toARGB32()}:${onAccentColor.toARGB32()}';
    if (_basePicture != null && _basePictureKey == key) {
      return _basePicture!;
    }
    _disposeBasePicture();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(
      recorder,
      Rect.fromLTWH(0, 0, canvasSize.width, canvasSize.height),
    );
    _paintStaticGrid(
      canvas: canvas,
      palette: palette,
      onAccentColor: onAccentColor,
      geometry: _geometry,
      onlyAvailable: onlyAvailable,
      cellSize: _cellSize,
      cellStep: _cellStep,
      gridPad: _gridPad,
    );
    _basePicture = recorder.endRecording();
    _basePictureKey = key;
    return _basePicture!;
  }

  double _fitScaleFor(Size viewport, Size canvas) {
    if (viewport.isEmpty || canvas.isEmpty) return 1.0;
    final availW = math.max(1.0, viewport.width - AppSpace.lg);
    final availH = math.max(1.0, viewport.height - AppSpace.lg);
    return math
        .min(availW / canvas.width, availH / canvas.height)
        .clamp(0.18, 1.4);
  }

  double _minScaleFor(Size viewport, Size canvas) {
    return math
        .min(_fitScaleFor(viewport, canvas) * 0.85, 0.5)
        .clamp(0.15, 1.0);
  }

  void _clampTransformIfNeeded() {
    if (_viewportSize.isEmpty || widget.block.cells.isEmpty) return;
    final m = _transform.value;
    final scale = m.getMaxScaleOnAxis();
    if (scale <= 0) return;
    final tx = m.storage[12];
    final ty = m.storage[13];
    final canvas = _canvasSize;
    final sw = canvas.width * scale;
    final sh = canvas.height * scale;
    final vw = _viewportSize.width;
    final vh = _viewportSize.height;
    const pad = AppSpace.xxl;

    final double minTx;
    final double maxTx;
    if (sw + 2 * pad <= vw) {
      minTx = pad;
      maxTx = vw - sw - pad;
    } else {
      minTx = vw - sw - pad;
      maxTx = pad;
    }

    final double minTy;
    final double maxTy;
    if (sh + 2 * pad <= vh) {
      minTy = pad;
      maxTy = vh - sh - pad;
    } else {
      minTy = vh - sh - pad;
      maxTy = pad;
    }

    final clampedX = tx.clamp(minTx, maxTx);
    final clampedY = ty.clamp(minTy, maxTy);
    if ((clampedX - tx).abs() > 0.001 || (clampedY - ty).abs() > 0.001) {
      m.storage[12] = clampedX;
      m.storage[13] = clampedY;
    }
  }

  void _fitToViewport() {
    if (_viewportSize.isEmpty || widget.block.cells.isEmpty) return;
    final canvas = _canvasSize;
    final scale = _fitScaleFor(_viewportSize, canvas);
    final dx = (_viewportSize.width - canvas.width * scale) / 2;
    final dy = (_viewportSize.height - canvas.height * scale) / 2;
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
  }

  void _focusOnKey(String key) {
    if (_viewportSize.isEmpty) return;
    final target = _geometry.cellByKey(key);
    if (target == null) return;
    const scale = 1.1;
    final cx =
        _gridPad + (target.x - _geometry.minX) * _cellStep + _cellSize / 2;
    final cy =
        _gridPad + (target.y - _geometry.minY) * _cellStep + _cellSize / 2;
    final dx = _viewportSize.width / 2 - cx * scale;
    final dy = _viewportSize.height / 2 - cy * scale;
    _transform.value = Matrix4.identity()
      ..translateByDouble(dx, dy, 0.0, 1.0)
      ..scaleByDouble(scale, scale, 1.0, 1.0);
    _clampTransformIfNeeded();
  }

  void _handleTap(Offset localPosition) {
    final actionId = widget.block.selectActionId;
    if (actionId == null || actionId.isEmpty) return;
    final gx =
        ((localPosition.dx - _gridPad) / _cellStep).floor() + _geometry.minX;
    final gy =
        ((localPosition.dy - _gridPad) / _cellStep).floor() + _geometry.minY;
    final cell = _geometry.cellAt(gx, gy);
    if (cell == null || cell.kind != 1) return;
    final cellLeft = _gridPad + (cell.x - _geometry.minX) * _cellStep;
    final cellTop = _gridPad + (cell.y - _geometry.minY) * _cellStep;
    if (localPosition.dx < cellLeft ||
        localPosition.dx > cellLeft + _cellSize ||
        localPosition.dy < cellTop ||
        localPosition.dy > cellTop + _cellSize) {
      return;
    }
    if (_localSelectedKey != cell.key) {
      setState(() => _localSelectedKey = cell.key);
    }
    widget.onAction(
      actionId,
      payload: <String, dynamic>{
        'key': cell.key,
        'label': cell.label,
        'status': cell.status,
        'available': cell.status == 'available',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final onAccentColor = Theme.of(context).colorScheme.onPrimary;
    final block = widget.block;

    if (block.cells.isEmpty) {
      return AppCard(
        padding: const EdgeInsets.all(AppSpace.lg),
        child: block.loading
            ? const AsyncStateView(loading: true, loadingText: '正在加载座位图…')
            : AsyncStateView(emptyText: block.emptyText ?? '暂无数据'),
      );
    }

    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          final sig =
              '${_geometry.minX}:${_geometry.maxX}:${_geometry.minY}:${_geometry.maxY}:$_cellsFp';
          if (size != _viewportSize || sig != _lastBoundsSig) {
            final boundsChanged = sig != _lastBoundsSig;
            _viewportSize = size;
            _lastBoundsSig = sig;
            if (boundsChanged) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                final fk = widget.block.focusKey;
                if (fk != null && fk.isNotEmpty) {
                  _focusOnKey(fk);
                } else {
                  _fitToViewport();
                }
              });
            } else {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _clampTransformIfNeeded();
              });
            }
          }

          final canvasSize = _canvasSize;
          final basePicture = _ensureBasePicture(
            p,
            onAccentColor,
            block.onlyAvailable,
            canvasSize,
          );
          final selectedKey = _localSelectedKey ?? block.selectedKey;
          final selectedCell = selectedKey == null
              ? null
              : _geometry.cellByKey(selectedKey);

          return Stack(
            children: <Widget>[
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: _transform,
                  minScale: _minScaleFor(size, canvasSize),
                  maxScale: 3.5,
                  panAxis: PanAxis.free,
                  boundaryMargin: const EdgeInsets.all(double.infinity),
                  constrained: false,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (d) {
                      _pointerDownId = d.pointer;
                      _pointerDownPos = d.localPosition;
                    },
                    onPointerCancel: (_) {
                      _pointerDownId = null;
                      _pointerDownPos = null;
                    },
                    onPointerUp: (d) {
                      final downPos = _pointerDownPos;
                      final samePointer = _pointerDownId == d.pointer;
                      _pointerDownId = null;
                      _pointerDownPos = null;
                      if (samePointer &&
                          downPos != null &&
                          (d.localPosition - downPos).distance < 10.0) {
                        _handleTap(d.localPosition);
                      }
                    },
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: canvasSize,
                        painter: _GridMapPainter(
                          basePicture: basePicture,
                          pictureKey: _basePictureKey,
                          palette: p,
                          onAccentColor: onAccentColor,
                          geometry: _geometry,
                          selectedCell: selectedCell,
                          cellSize: _cellSize,
                          cellStep: _cellStep,
                          gridPad: _gridPad,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: AppSpace.sm,
                top: AppSpace.sm,
                child: _LegendPill(palette: p, statsText: block.statsText),
              ),
              Positioned(
                right: AppSpace.sm,
                bottom: AppSpace.sm,
                child: AppPressable(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  onTap: _fitToViewport,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.sm,
                      vertical: AppSpace.xs,
                    ),
                    decoration: BoxDecoration(
                      color: p.card.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      border: Border.all(color: p.border, width: 0.8),
                    ),
                    child: Text(
                      '适中视图',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

void _paintStaticGrid({
  required Canvas canvas,
  required AppPalette palette,
  required Color onAccentColor,
  required _GridGeometry geometry,
  required bool onlyAvailable,
  required double cellSize,
  required double cellStep,
  required double gridPad,
}) {
  final tableFill = Paint()..color = palette.surfaceSubtle;
  final tableBorder = Paint()
    ..color = palette.border
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;

  for (final t in geometry.tables) {
    final left = gridPad + (t.x1 - geometry.minX) * cellStep;
    final top = gridPad + (t.y1 - geometry.minY) * cellStep;
    final width = (t.x2 - t.x1) * cellStep + cellSize;
    final height = (t.y2 - t.y1) * cellStep + cellSize;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, width, height),
      const Radius.circular(AppRadius.xs),
    );
    canvas.drawRRect(rrect, tableFill);
    canvas.drawRRect(rrect, tableBorder);
  }

  final fillPaint = Paint();
  final strokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.0;

  for (final cell in geometry.interactiveCells) {
    final isMine = cell.status == 'mine';
    final isAvailable = cell.status == 'available';
    final dimmed = onlyAvailable && !isAvailable && !isMine;

    final Color bg;
    final Color border;
    final Color fg;
    if (isMine) {
      bg = palette.info;
      border = palette.info;
      fg = onAccentColor;
    } else if (isAvailable) {
      bg = palette.successFaint;
      border = palette.successBorderSoft;
      fg = palette.successText;
    } else {
      bg = palette.surfaceMuted;
      border = palette.border;
      fg = palette.textMuted;
    }

    final alpha = dimmed ? 0.28 : 1.0;
    fillPaint.color = bg.withValues(alpha: alpha);
    strokePaint.color = border.withValues(alpha: alpha);

    final left = gridPad + (cell.x - geometry.minX) * cellStep;
    final top = gridPad + (cell.y - geometry.minY) * cellStep;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, cellSize, cellSize),
      const Radius.circular(AppRadius.xs),
    );
    canvas.drawRRect(rrect, fillPaint);
    canvas.drawRRect(rrect, strokePaint);

    if (cell.label.isNotEmpty) {
      _paintCellLabel(
        canvas: canvas,
        label: cell.label,
        left: left,
        top: top,
        cellSize: cellSize,
        color: fg.withValues(alpha: alpha),
        bold: isMine,
      );
    }
  }
}

void _paintCellLabel({
  required Canvas canvas,
  required String label,
  required double left,
  required double top,
  required double cellSize,
  required Color color,
  bool bold = false,
}) {
  final text = label.length > 6 ? label.substring(label.length - 6) : label;
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontSize: AppType.caption2,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
        fontFeatures: AppType.numeric,
        color: color,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  final maxW = cellSize - 4.0;
  if (tp.width <= maxW) {
    tp.paint(
      canvas,
      Offset(
        left + (cellSize - tp.width) / 2,
        top + (cellSize - tp.height) / 2,
      ),
    );
    return;
  }
  final scale = maxW / tp.width;
  canvas.save();
  canvas.translate(left + cellSize / 2, top + cellSize / 2);
  canvas.scale(scale, scale);
  tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
  canvas.restore();
}

class _LegendPill extends StatelessWidget {
  const _LegendPill({required this.palette, this.statsText});

  final AppPalette palette;
  final String? statsText;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.sm,
        vertical: AppSpace.xs,
      ),
      decoration: BoxDecoration(
        color: palette.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: palette.border, width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _LegendDot(color: palette.successText, label: '空座', p: palette),
          const SizedBox(width: AppSpace.sm),
          _LegendDot(color: palette.textMuted, label: '已占', p: palette),
          const SizedBox(width: AppSpace.sm),
          _LegendDot(color: palette.usstRed, label: '已选', p: palette),
          if (statsText != null && statsText!.isNotEmpty) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            Text(
              statsText!,
              style: TextStyle(
                fontSize: AppType.caption2,
                fontFeatures: AppType.numeric,
                color: palette.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label, required this.p});

  final Color color;
  final String label;
  final AppPalette p;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(AppRadius.hairline),
          ),
        ),
        const SizedBox(width: AppSpace.xxs),
        Text(
          label,
          style: TextStyle(fontSize: AppType.caption2, color: p.textSecondary),
        ),
      ],
    );
  }
}

class _TableRect {
  const _TableRect(this.x1, this.y1, this.x2, this.y2);

  final int x1;
  final int y1;
  final int x2;
  final int y2;
}

class _GridGeometry {
  _GridGeometry({
    required this.minX,
    required this.maxX,
    required this.minY,
    required this.maxY,
    required this.tables,
    required this.interactiveCells,
    required this._cellMap,
    required this._keyMap,
  });

  final int minX;
  final int maxX;
  final int minY;
  final int maxY;
  final List<_TableRect> tables;
  final List<ExtNativeGridMapCell> interactiveCells;
  final Map<(int, int), ExtNativeGridMapCell> _cellMap;
  final Map<String, ExtNativeGridMapCell> _keyMap;

  ExtNativeGridMapCell? cellAt(int x, int y) => _cellMap[(x, y)];
  ExtNativeGridMapCell? cellByKey(String key) => _keyMap[key];

  static _GridGeometry fromCells(List<ExtNativeGridMapCell> cells) {
    if (cells.isEmpty) {
      return _GridGeometry(
        minX: 0,
        maxX: 1,
        minY: 0,
        maxY: 1,
        tables: const <_TableRect>[],
        interactiveCells: const <ExtNativeGridMapCell>[],
        cellMap: const <(int, int), ExtNativeGridMapCell>{},
        keyMap: const <String, ExtNativeGridMapCell>{},
      );
    }

    var minX = cells.first.x;
    var maxX = cells.first.x;
    var minY = cells.first.y;
    var maxY = cells.first.y;
    final byRow = <int, List<int>>{};
    final interactive = <ExtNativeGridMapCell>[];
    final cellMap = <(int, int), ExtNativeGridMapCell>{};
    final keyMap = <String, ExtNativeGridMapCell>{};

    for (final c in cells) {
      if (c.x < minX) minX = c.x;
      if (c.x > maxX) maxX = c.x;
      if (c.y < minY) minY = c.y;
      if (c.y > maxY) maxY = c.y;
      if (c.kind == 2) {
        (byRow[c.y] ??= <int>[]).add(c.x);
      } else if (c.kind == 1) {
        interactive.add(c);
        cellMap[(c.x, c.y)] = c;
        if (c.key.isNotEmpty) keyMap[c.key] = c;
      }
    }

    final tables = _mergeTables(byRow);
    return _GridGeometry(
      minX: minX,
      maxX: maxX,
      minY: minY,
      maxY: maxY,
      tables: List<_TableRect>.unmodifiable(tables),
      interactiveCells: List<ExtNativeGridMapCell>.unmodifiable(interactive),
      cellMap: cellMap,
      keyMap: keyMap,
    );
  }

  static List<_TableRect> _mergeTables(Map<int, List<int>> byRow) {
    if (byRow.isEmpty) return const <_TableRect>[];
    final ys = byRow.keys.toList()..sort();
    final rowRuns = <int, List<(int, int)>>{};
    for (final y in ys) {
      final xs = byRow[y]!..sort();
      final runs = <(int, int)>[];
      var s = xs.first;
      var e = s;
      for (var i = 1; i < xs.length; i++) {
        if (xs[i] == e + 1) {
          e = xs[i];
        } else if (xs[i] > e + 1) {
          runs.add((s, e));
          s = xs[i];
          e = s;
        }
      }
      runs.add((s, e));
      rowRuns[y] = runs;
    }

    final merged = <_TableRect>[];
    var active = <String, _TableRect>{};
    for (final y in ys) {
      final next = <String, _TableRect>{};
      for (final (x1, x2) in rowRuns[y]!) {
        final key = '$x1:$x2';
        final prev = active[key];
        if (prev != null && prev.y2 == y - 1) {
          next[key] = _TableRect(x1, prev.y1, x2, y);
        } else {
          next[key] = _TableRect(x1, y, x2, y);
        }
      }
      for (final entry in active.entries) {
        if (!next.containsKey(entry.key)) {
          merged.add(entry.value);
        }
      }
      active = next;
    }
    merged.addAll(active.values);
    return merged;
  }
}

class _GridMapPainter extends CustomPainter {
  _GridMapPainter({
    required this.basePicture,
    required this.pictureKey,
    required this.palette,
    required this.onAccentColor,
    required this.geometry,
    required this.selectedCell,
    required this.cellSize,
    required this.cellStep,
    required this.gridPad,
  });

  final ui.Picture basePicture;
  final String pictureKey;
  final AppPalette palette;
  final Color onAccentColor;
  final _GridGeometry geometry;
  final ExtNativeGridMapCell? selectedCell;
  final double cellSize;
  final double cellStep;
  final double gridPad;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPicture(basePicture);
    final sel = selectedCell;
    if (sel == null) return;

    final left = gridPad + (sel.x - geometry.minX) * cellStep;
    final top = gridPad + (sel.y - geometry.minY) * cellStep;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(left, top, cellSize, cellSize),
      const Radius.circular(AppRadius.xs),
    );
    canvas.drawRRect(rrect, Paint()..color = palette.usstRed);
    if (sel.label.isNotEmpty) {
      _paintCellLabel(
        canvas: canvas,
        label: sel.label,
        left: left,
        top: top,
        cellSize: cellSize,
        color: onAccentColor,
        bold: true,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _GridMapPainter oldDelegate) {
    return oldDelegate.pictureKey != pictureKey ||
        oldDelegate.selectedCell?.key != selectedCell?.key ||
        oldDelegate.palette != palette;
  }
}
