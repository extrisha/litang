import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../app_tokens.dart';
import 'app_pressable.dart';

/// 二维码纠错等级（对外屏蔽底层 `qr` 包枚举）。
enum AppQrCorrection { low, high }

/// 纯 Dart 本地绘制的消费二维码组件（缓存 [QrImage]，避免父级重建重复算矩阵）。
///
/// 固定使用高对比度黑码 + 纯白静区（不受深色主题影响），确保食堂扫码枪稳定识别。
class AppQrCode extends StatefulWidget {
  const AppQrCode({
    super.key,
    required this.data,
    this.size = 220,
    this.correction = AppQrCorrection.low,
    this.onTap,
  });

  final String data;
  final double size;
  final AppQrCorrection correction;
  final VoidCallback? onTap;

  @override
  State<AppQrCode> createState() => _AppQrCodeState();
}

class _AppQrCodeState extends State<AppQrCode> {
  late QrImage _qrImage;

  @override
  void initState() {
    super.initState();
    _qrImage = _buildQrImage();
  }

  @override
  void didUpdateWidget(covariant AppQrCode oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data != widget.data ||
        oldWidget.correction != widget.correction) {
      _qrImage = _buildQrImage();
    }
  }

  QrImage _buildQrImage() {
    final level = widget.correction == AppQrCorrection.low
        ? QrErrorCorrectLevel.L
        : QrErrorCorrectLevel.H;
    final qrCode = QrCode.fromData(data: widget.data, errorCorrectLevel: level);
    return QrImage(qrCode);
  }

  @override
  Widget build(BuildContext context) {
    final painted = ClipRRect(
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: ColoredBox(
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.md),
          child: CustomPaint(
            size: Size.square(widget.size),
            painter: _QrPainter(_qrImage),
          ),
        ),
      ),
    );

    if (widget.onTap == null) {
      return Semantics(label: '校园卡消费二维码', image: true, child: painted);
    }

    return Semantics(
      label: '校园卡消费二维码，点击刷新',
      button: true,
      child: AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        onTap: widget.onTap,
        child: painted,
      ),
    );
  }
}

class _QrPainter extends CustomPainter {
  const _QrPainter(this.qrImage);

  final QrImage qrImage;

  @override
  void paint(Canvas canvas, Size size) {
    final count = qrImage.moduleCount;
    if (count <= 0) return;

    final paint = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.fill
      ..isAntiAlias = false;

    const quietModules = 2;
    final totalModules = count + quietModules * 2;
    final cell = size.width / totalModules;

    for (var row = 0; row < count; row++) {
      for (var col = 0; col < count; col++) {
        if (!qrImage.isDark(row, col)) continue;
        final left = ((col + quietModules) * cell).floorToDouble();
        final top = ((row + quietModules) * cell).floorToDouble();
        final right = ((col + quietModules + 1) * cell).ceilToDouble();
        final bottom = ((row + quietModules + 1) * cell).ceilToDouble();
        canvas.drawRect(Rect.fromLTRB(left, top, right, bottom), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) =>
      oldDelegate.qrImage != qrImage;
}
