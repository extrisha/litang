import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../../widgets/app_alert.dart';
import '../../widgets/app_scanner.dart';

import 'package:flutter/services.dart';

import '../../widgets/app_toast.dart';
import '../../widgets/app_overlays.dart';
import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/cache_store.dart';
import '../../data/lms/qr_diagnosis.dart';

/// 二维码「诊断模式」：只解剖，不发请求。
///
/// 设计约束（重要）：
///   - **全程零网络**。不调用 `answer_qr_rollcall`、不读花名册、不探会话。
///   - 目的是在一次真实签到**之前**把二维码载荷拆开看：格式、时间戳、
///     渠道 id、以及和设备时钟的偏差。
///   - 为什么必须先于签到：一旦自己已经 `on_call_fine`，再用同一枚 token
///     去提交，服务端会先回「已签」一类的结果，哈希校验的结果就被盖住了，
///     所以「签完再测」拿不到有效信息。诊断必须发生在提交之前、且不产生提交。
class QrDiagnosticPage extends StatefulWidget {
  const QrDiagnosticPage({super.key});

  @override
  State<QrDiagnosticPage> createState() => _QrDiagnosticPageState();
}

class _QrDiagnosticPageState extends State<QrDiagnosticPage> {
  static const String _storeKey = 'usst_qr_diag_v1';
  static const int _keep = 60;

  final List<QrSample> _samples = <QrSample>[];
  QrSample? _current;
  String? _lastRaw;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadHistory());
  }

  Future<void> _loadHistory() async {
    try {
      final entry = await CacheStore.read(_storeKey, secure: true);
      final data = entry?.data;
      if (data is List) {
        final restored = <QrSample>[];
        for (final row in data) {
          if (row is! Map) continue;
          try {
            final sample = QrSample.fromJson(<String, dynamic>{
              for (final e in row.entries)
                if (e.key is String) e.key as String: e.value,
            });
            if (sample != null) restored.add(sample);
          } catch (e) {
            debugPrint('[qr-diag] 跳过损坏历史样本: ${e.runtimeType}');
          }
        }
        if (!mounted) return;
        final hadNewDuringLoad = _samples.isNotEmpty;
        setState(() {
          // 若加载期间已有新扫码样本进入，保留新样本在前，避免被历史覆盖
          final merged = <QrSample>[..._samples, ...restored];
          if (merged.length > _keep) {
            merged.removeRange(_keep, merged.length);
          }
          _samples
            ..clear()
            ..addAll(merged);
          _current = _samples.isEmpty ? null : _samples.first;
          _loaded = true;
        });
        if (hadNewDuringLoad) unawaited(_persist());
        return;
      }
    } catch (e) {
      // 读不出来就当没历史
      debugPrint('[qr-diag] 读取历史失败: ${e.runtimeType}');
    }
    if (!mounted) return;
    final hadNewDuringLoad = _samples.isNotEmpty;
    setState(() => _loaded = true);
    if (hadNewDuringLoad) unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      await CacheStore.write(
        _storeKey,
        _samples.map((sample) => sample.toJson()).toList(),
        secure: true,
      );
    } catch (e) {
      // 落盘失败只影响下次打开，不影响本次诊断
      debugPrint('[qr-diag] 保存历史失败: ${e.runtimeType}');
    }
  }

  void _absorb(String raw) {
    if (raw == _lastRaw) return;
    _lastRaw = raw;
    final sample = QrSample.analyze(raw, DateTime.now());
    setState(() {
      _samples.insert(0, sample);
      if (_samples.length > _keep) {
        _samples.removeRange(_keep, _samples.length);
      }
      _current = sample;
    });
    HapticFeedback.selectionClick();
    if (_loaded) unawaited(_persist());
  }

  Future<void> _pasteRaw() async {
    final raw = await showAppDialog<String>(
      context: context,
      builder: (_) => const _PasteQrDialog(),
    );
    if (!mounted || raw == null || raw.isEmpty) return;
    _absorb(raw);
  }

  Future<void> _export() async {
    if (_samples.isEmpty) {
      _toast('还没有样本');
      return;
    }
    final text = const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
      'exported_at': DateTime.now().toIso8601String(),
      'count': _samples.length,
      'samples': _samples.map((sample) => sample.toJson()).toList(),
    });
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    _toast('已复制 ${_samples.length} 枚样本的 JSON');
  }

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text('二维码诊断'),
        actions: <Widget>[
          IconButton(
            tooltip: '粘贴内容',
            onPressed: _pasteRaw,
            icon: const Icon(Icons.content_paste),
          ),
          IconButton(
            tooltip: '导出样本',
            onPressed: _export,
            icon: const Icon(Icons.ios_share),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          AppScannerView(
            continuous: true,
            hint: '对准签到二维码，也可以从相册选图',
            onDetected: _absorb,
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 340),
              color: Colors.black.withValues(alpha: 0.78),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  14,
                  AppSpace.lg,
                  22,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.visibility_off,
                          size: 14,
                          color: AppPalette.dark.successText,
                        ),
                        const SizedBox(width: AppSpace.tight),
                        Expanded(
                          child: Text(
                            '只读诊断：本页不发送任何请求',
                            style: TextStyle(
                              color: AppPalette.dark.successText,
                              fontSize: AppType.caption1,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${_samples.length} 枚',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: AppType.caption1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpace.snug),
                    if (!_loaded)
                      const Text(
                        '正在读取历史…',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: AppType.footnote,
                        ),
                      )
                    else if (current == null)
                      const Text(
                        '对准签到二维码，或点右上角粘贴。',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: AppType.footnote,
                        ),
                      )
                    else
                      _DiagnosisCard(
                        sample: current,
                        previous: _previousOf(current),
                      ),
                    if (_samples.length > 1) ...<Widget>[
                      const SizedBox(height: AppSpace.md),
                      const Text(
                        '最近样本',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: AppType.caption1,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      for (final sample in _samples.take(4))
                        Padding(
                          padding: const EdgeInsets.only(bottom: AppSpace.xxs),
                          child: Text(
                            sample.summaryLine,
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: AppType.caption2,
                              fontFeatures: AppType.numeric,
                            ),
                          ),
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  QrSample? _previousOf(QrSample sample) {
    final index = _samples.indexOf(sample);
    if (index < 0 || index + 1 >= _samples.length) return null;
    return _samples[index + 1];
  }
}

class _DiagnosisCard extends StatelessWidget {
  const _DiagnosisCard({required this.sample, this.previous});

  final QrSample sample;
  final QrSample? previous;

  @override
  Widget build(BuildContext context) {
    final rows = sample.rows(previous: previous);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                SizedBox(
                  width: 72,
                  child: Text(
                    row.$1,
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: AppType.caption2,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    row.$2,
                    style: TextStyle(
                      color: row.$3 ? AppPalette.dark.danger : Colors.white,
                      fontSize: AppType.caption1,
                      fontFeatures: AppType.numeric,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// 持有并销毁自己的 [TextEditingController]，避免弹窗关闭后泄漏或弹出错路栈。
class _PasteQrDialog extends StatefulWidget {
  const _PasteQrDialog();

  @override
  State<_PasteQrDialog> createState() => _PasteQrDialogState();
}

class _PasteQrDialogState extends State<_PasteQrDialog> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppAlertDialog<String>(
      title: '粘贴二维码内容',
      width: 300,
      body: TextField(
        controller: _controller,
        maxLines: 3,
        autofocus: true,
        style: const TextStyle(fontSize: AppType.footnote),
        decoration: const InputDecoration(
          hintText: '/j?p=0~...!3~<校验串>!4~...',
          hintStyle: TextStyle(fontSize: AppType.caption1),
        ),
      ),
      actions: <AppAlertAction<String>>[
        const AppAlertAction<String>(label: '取消'),
        AppAlertAction<String>(
          label: '诊断',
          onPressed: () => Navigator.of(context).pop(_controller.text.trim()),
          dismiss: false,
        ),
      ],
    );
  }
}
