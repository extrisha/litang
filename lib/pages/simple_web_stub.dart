import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';

/// 网页版不支持 WebView。
class SimpleWebPage extends StatelessWidget {
  const SimpleWebPage({
    super.key,
    required this.title,
    required this.url,
    this.cookies = const <CasCookie>[],
  });

  final String title;
  final String url;
  final List<CasCookie> cookies;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: Text(title)),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(
            '该页面只能在手机 App 内打开。',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
          ),
        ),
      ),
    );
  }
}
