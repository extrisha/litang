import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/app_scanner.dart';

/// 扫一扫：识别老师屏幕上的签到二维码，返回原始内容。
///
/// 界面本身在 [AppScannerView]（全 App 统一的取景界面），这里只是一个壳。
class QrScanPage extends StatelessWidget {
  const QrScanPage({super.key, this.title = '扫码签到', this.hint});

  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        title: Text(title),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      body: AppScannerView(
        hint: hint ?? '将二维码放入取景框内，也可以从相册选图',
        onDetected: (raw) {
          unawaited(HapticFeedback.mediumImpact());
          Navigator.of(context).pop(raw);
        },
      ),
    );
  }
}
