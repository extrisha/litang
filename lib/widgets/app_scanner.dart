import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_spinner.dart';
import 'app_toast.dart';

/// 全 App 唯一的扫码/取景界面。
///
/// 原来有两套：`qr_scan_page`（扫码签到）和 `qr_diagnostic_page`（内部诊断），
/// 都是黑底 + `MobileScanner`，但取景框、底部条、按钮各不相同，而且都带手电筒。
/// 现在统一成这一份：黑底、矩形取景框、底部一条半透明操作栏（提示 + 缩放 +
/// 相册），**不提供手电筒**（实际使用中几乎没人开，还占一个按钮位）。
///
/// 相册入口：`MobileScannerController.analyzeImage` 能直接对本地图片做识别，
/// 所以「老师把二维码发到群里、现场又拍不清」时，可以从相册选图。
class AppScannerView extends StatefulWidget {
  const AppScannerView({
    super.key,
    required this.onDetected,
    this.hint = '将二维码放入取景框内',
    this.continuous = false,
    this.formats = const <BarcodeFormat>[
      BarcodeFormat.qrCode,
      BarcodeFormat.dataMatrix,
    ],
  });

  /// 识别到内容时回调（已 trim）。
  final ValueChanged<String> onDetected;

  final String hint;

  /// 诊断页那种"连着扫"的模式：识别后不退出，1.2 秒后可以继续扫。
  final bool continuous;

  final List<BarcodeFormat> formats;

  /// 对数缩放映射：放大（scale: 1→2）与缩小（scale: 1→0.5）对称，
  /// 从满倍率 1.0 一次自然捏合即可回到 0.0。
  static double computeZoomUi(double startZoom, double scale) {
    if (scale <= 0 || !scale.isFinite) return startZoom.clamp(0.0, 1.0);
    final delta = (math.log(scale) / math.ln2) * 0.85;
    return (startZoom + delta).clamp(0.0, 1.0);
  }

  @override
  State<AppScannerView> createState() => _AppScannerViewState();
}

class _AppScannerViewState extends State<AppScannerView>
    with SingleTickerProviderStateMixin {
  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  MobileScannerController? _controller;

  @override
  void initState() {
    super.initState();
    if (_supported) {
      _controller = MobileScannerController(
        detectionSpeed: DetectionSpeed.noDuplicates,
        formats: widget.formats,
        // 关掉自动缩放：它会在识别到远处的码时自己拉近，和用户手动调的值打架，
        // 表现就是"滑杆自己弹回去 / 偶尔闪一下最小倍率"
        autoZoom: false,
      );
    }
  }

  bool _handled = false;

  /// 滑杆/捏合的位置，0..1，**只用于界面**
  double _zoomUi = 0;
  double _scaleStart = 0;
  DateTime _lastZoomApplied = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _zoomTimer;
  Timer? _cooldownTimer;
  bool _analyzing = false;

  /// 取景框里的扫描光带：0 = 框顶，1 = 框底，往返循环。
  ///
  /// 之前取景框是**完全静止**的白框——相机预览本身会动，但静态框给不出
  /// "正在扫"的信号，用户会怀疑是不是没启动。系统开了「移除动画」时不启动。
  late final AnimationController _sweep = AnimationController(
    vsync: this,
    duration: AppMotion.scanSweep,
  );

  /// `MobileScannerController.setZoomScale` 收的是 **0~1 的归一化值**，
  /// 不是相机倍率。之前按倍率算（1 + ui×3，即 1~4），传进去全被夹到 1.0，
  /// 表现就是"一点就放到最大、之后怎么调都不变"。
  double get _zoomScale => _zoomUi.clamp(0.0, 1.0);

  @override
  void dispose() {
    _zoomTimer?.cancel();
    _cooldownTimer?.cancel();
    _sweep.dispose();
    _controller?.dispose();
    super.dispose();
  }

  void _emit(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return;
    if (!widget.continuous) {
      if (_handled) return;
      _handled = true;
      unawaited(HapticFeedback.mediumImpact());
      widget.onDetected(value);
      return;
    }
    // 连续模式：防抖一下，否则一次取景会连着回调好几次
    if (_handled) return;
    _handled = true;
    unawaited(HapticFeedback.mediumImpact());
    widget.onDetected(value);
    _cooldownTimer?.cancel();
    _cooldownTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _handled = false);
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (_analyzing) return;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw != null && raw.trim().isNotEmpty) {
        _emit(raw);
        return;
      }
    }
  }

  /// 更新滑杆位置。界面立即跟手，相机端节流 60ms 一次。
  void _setZoomUi(double value) {
    final next = value.clamp(0.0, 1.0);
    if ((next - _zoomUi).abs() < 0.002) return;
    setState(() => _zoomUi = next);
    _scheduleZoomApply();
  }

  /// 相机缩放是硬件操作，每帧都调会抖；拖得越快越明显。节流到 ~16fps。
  void _scheduleZoomApply() {
    final elapsed = DateTime.now().difference(_lastZoomApplied).inMilliseconds;
    if (elapsed >= 60) {
      _applyZoom();
      return;
    }
    _zoomTimer?.cancel();
    _zoomTimer = Timer(Duration(milliseconds: 60 - elapsed), _applyZoom);
  }

  void _applyZoom() {
    final controller = _controller;
    if (controller == null) return;
    _lastZoomApplied = DateTime.now();
    unawaited(
      controller.setZoomScale(_zoomScale).catchError((Object _) {
        // 相机还没初始化时忽略，等下一帧用户再拖即可
      }),
    );
  }

  /// 从相册选一张图做识别（不会真的拍照，只是把图喂给扫描器）
  Future<void> _pickFromGallery() async {
    final controller = _controller;
    if (_analyzing || controller == null) return;
    setState(() => _analyzing = true);
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) return;
      final capture = await controller.analyzeImage(file.path);
      final raw = capture?.barcodes
          .map((barcode) => barcode.rawValue)
          .whereType<String>()
          .map((value) => value.trim())
          .firstWhere((value) => value.isNotEmpty, orElse: () => '');
      if (!mounted) return;
      if (raw == null || raw.isEmpty) {
        AppToast.show(context, '这张图里没找到二维码');
        return;
      }
      _emit(raw);
    } catch (error) {
      if (mounted) {
        AppToast.show(context, '读取图片失败，换一张试试');
        debugPrint('[scan] 相册识别失败: $error');
      }
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) {
      final p = context.palette;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpace.xxl),
          child: Text(
            '桌面端暂不支持摄像头扫码',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textSecondary, fontSize: AppType.subhead),
          ),
        ),
      );
    }
    final reduce = AppMotion.reduce(context);
    // 移除动画时不跑光带；跑起来之后不再重复调用 repeat（否则每帧重启）
    if (reduce) {
      if (_sweep.isAnimating) _sweep.stop();
    } else if (!_sweep.isAnimating) {
      _sweep.repeat(reverse: true);
    }

    return Stack(
      children: <Widget>[
        MobileScanner(
          controller: controller,
          onDetect: _onDetect,
          // 相机权限被拒 / 没有可用相机时默认是黑屏，用户不知道该怎么办
          errorBuilder: (context, error) => Center(
            child: Padding(
              padding: const EdgeInsets.all(AppSpace.xxl),
              child: Text(
                '无法使用相机：${error.errorCode.name}\n'
                '请到系统设置里允许「理堂」使用相机，或改用相册里的图片。',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: AppType.subhead,
                ),
              ),
            ),
          ),
        ),
        // 取景框
        IgnorePointer(
          child: Center(
            child: SizedBox(
              width: 240,
              height: 240,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white54, width: 2),
                        borderRadius: BorderRadius.circular(AppRadius.lg),
                      ),
                    ),
                  ),
                  // 扫描光带：上下往返的一条柔光，告诉用户"相机在工作"。
                  // 高光在带子中间，两端透明，所以来回都不会看到硬边。
                  if (!reduce)
                    AnimatedBuilder(
                      animation: _sweep,
                      builder: (context, _) {
                        const bandHeight = 44.0;
                        const travel = 240 - 2 * 6 - bandHeight;
                        return Positioned(
                          left: 6,
                          right: 6,
                          top: 6 + travel * _sweep.value,
                          height: bandHeight,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(AppRadius.sm),
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: <Color>[
                                  Colors.white.withValues(alpha: 0),
                                  Colors.white.withValues(alpha: 0.22),
                                  Colors.white.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ),
        // 双指捏合缩放，覆盖在预览上，不影响识别
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onScaleStart: (_) => _scaleStart = _zoomUi,
            onScaleUpdate: (details) {
              if (details.pointerCount < 2) return;
              _setZoomUi(
                AppScannerView.computeZoomUi(_scaleStart, details.scale),
              );
            },
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IgnorePointer(
                  child: AnimatedOpacity(
                    opacity: _zoomUi > 0.01 ? 1 : 0,
                    duration: AppMotion.of(context, AppMotion.quick),
                    curve: AppMotion.standard,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpace.md,
                        vertical: AppSpace.xs,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        '${(1 + _zoomUi * 3).toStringAsFixed(1)}x',
                        style: const TextStyle(
                          fontSize: AppType.caption1,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                          fontFeatures: AppType.numeric,
                        ),
                      ),
                    ),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.all(AppSpace.lg),
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.md,
                    AppSpace.sm,
                    AppSpace.sm,
                    AppSpace.sm,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        widget.hint,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: AppType.footnote,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      // 只留两个动作：从相册选图 / 切换前摄。缩放交给双指捏合，
                      // 滑杆在取景框上又长又难拖，反而挡住画面。
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          _ScanAction(
                            icon: PhosphorIconsRegular.images,
                            label: '相册',
                            busy: _analyzing,
                            onPressed: _analyzing ? null : _pickFromGallery,
                          ),
                          const SizedBox(width: AppSpace.xxl),
                          _ScanAction(
                            icon: PhosphorIconsRegular.cameraRotate,
                            label: '切换镜头',
                            onPressed: () => unawaited(
                              controller
                                  .switchCamera()
                                  .then((_) {
                                    if (mounted && _zoomUi != 0) {
                                      setState(() => _zoomUi = 0);
                                    }
                                  })
                                  .catchError((Object e) {
                                    debugPrint('[scan] 切换摄像头失败: $e');
                                  }),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// 取景界面底部的大图标按钮（图标 26 + 下方小字）
class _ScanAction extends StatelessWidget {
  const _ScanAction({
    required this.icon,
    required this.label,
    this.onPressed,
    this.busy = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return AppPressable(
      onTap: onPressed,
      enabled: onPressed != null,
      pressedColor: Colors.white.withValues(alpha: 0.25),
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.xs,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(
              height: 30,
              child: busy
                  ? const Center(child: AppSpinner.onBrand())
                  : Icon(icon, size: 26, color: Colors.white),
            ),
            const SizedBox(height: AppSpace.xxs),
            Text(
              label,
              style: const TextStyle(
                fontSize: AppType.caption2,
                color: Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
