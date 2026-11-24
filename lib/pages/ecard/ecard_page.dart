import 'dart:async';

import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_theme.dart';
import '../../app_tokens.dart';
import '../../data/app_exception.dart';
import '../../data/async_controller.dart';
import '../../data/date_format.dart';
import '../../data/ecard/ecard_api.dart';
import '../../data/ecard/ecard_config.dart';
import '../../data/ecard/ecard_models.dart';
import '../../services/screen_control.dart';
import '../../widgets/app_qr_code.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_segmented_control.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/async_state.dart';
import 'ecard_oauth_web_page.dart';
import 'ecard_transactions_page.dart';

/// 校园卡消费码页：支持快速码 / 校园卡码切换、45s 自动刷新、Android 拉亮防截屏及流水入口。
class EcardPage extends StatefulWidget {
  const EcardPage({super.key, this.api});

  final EcardApi? api;

  @override
  State<EcardPage> createState() => _EcardPageState();
}

class _EcardPageState extends State<EcardPage> with WidgetsBindingObserver {
  static const Duration _autoRefreshInterval = Duration(seconds: 45);

  final AsyncController<EcardQrData> _c = AsyncController<EcardQrData>(
    fallbackError: '消费码获取失败，请稍后重试',
  );

  EcardQrMode _mode = EcardQrMode.offline;
  Timer? _refreshTimer;

  EcardApi get _api => widget.api ?? EcardApi.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_enterProtection());
    unawaited(_refreshQr());
    _startTimer();
  }

  @override
  void dispose() {
    _stopTimer();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_leaveProtection());
    _c.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_enterProtection());
      unawaited(_refreshQr(silent: true, preempt: true));
      _startTimer();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _stopTimer();
      unawaited(ScreenControl.resetBrightness());
    }
  }

  Future<void> _enterProtection() async {
    await ScreenControl.setSecure(true);
    await ScreenControl.setMaxBrightness();
  }

  Future<void> _leaveProtection() async {
    await ScreenControl.resetBrightness();
    await ScreenControl.setSecure(false);
  }

  void _startTimer() {
    _stopTimer();
    _refreshTimer = Timer.periodic(_autoRefreshInterval, (_) {
      if (mounted) {
        unawaited(_refreshQr(silent: true));
      }
    });
  }

  void _stopTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  Future<void> _refreshQr({bool silent = false, bool preempt = false}) async {
    await _c.run(
      () => _api.fetchQrCode(mode: _mode),
      preempt: preempt,
      onFailure: silent || !_c.hasData
          ? null
          : (msg) {
              if (mounted) AppToast.show(context, msg);
            },
    );
  }

  void _switchMode(EcardQrMode next) {
    if (_mode == next) return;
    setState(() => _mode = next);
    _startTimer();
    unawaited(_refreshQr(preempt: true));
  }

  Future<void> _openWebAuth() async {
    final config = await EcardConfigService.instance.resolve();
    if (!mounted) return;
    _stopTimer();
    unawaited(_leaveProtection());
    final ok = await Navigator.of(context)
        .push<bool>(appRoute<bool>((_) => EcardOAuthWebPage(config: config)));
    if (!mounted) return;
    await _enterProtection();
    _startTimer();
    if (ok == true) {
      unawaited(_refreshQr(preempt: true));
    }
  }

  Future<void> _openTransactions() async {
    _stopTimer();
    unawaited(ScreenControl.resetBrightness());
    await Navigator.of(
      context,
    ).push<void>(appRoute<void>((_) => EcardTransactionsPage(api: widget.api)));
    if (!mounted) return;
    await _enterProtection();
    _startTimer();
    unawaited(_refreshQr(silent: true, preempt: true));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('校园卡消费码'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: '刷新消费码',
            onPressed: () {
              _startTimer();
              unawaited(_refreshQr(preempt: true));
            },
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = desktopHorizontalInset(
              constraints.maxWidth,
              maxContentWidth: 480,
              minHorizontal: AppSpace.pageH,
            );
            return AppScrollList.children(
              physics: kAppListPhysics,
              padding: EdgeInsets.only(
                left: hPad,
                right: hPad,
                top: AppSpace.lg,
                bottom: AppSpace.xxl,
              ),
              children: <Widget>[
                Center(
                  child: AppSegmentedControl<EcardQrMode>(
                    segments: const <({EcardQrMode value, String label})>[
                      (value: EcardQrMode.offline, label: '快速码'),
                      (value: EcardQrMode.h5, label: '校园卡码'),
                    ],
                    selected: _mode,
                    onChanged: _switchMode,
                  ),
                ),
                const SizedBox(height: AppSpace.lg),
                ListenableBuilder(
                  listenable: _c,
                  builder: (context, _) {
                    final data = _c.data;
                    final needsWeb = _c.failure == AppFailure.auth;

                    if (_c.loading && data == null) {
                      return const AppCard(
                        padding: EdgeInsets.symmetric(
                          horizontal: AppSpace.lg,
                          vertical: AppSpace.xxxl,
                        ),
                        child: AsyncStateView(loading: true, compact: true),
                      );
                    }

                    if (_c.error != null && data == null) {
                      return AppCard(
                        child: AsyncStateView(
                          loading: false,
                          compact: true,
                          error: _c.error,
                          retryLabel: needsWeb ? '统一认证登录' : '重试',
                          onRetry: needsWeb
                              ? _openWebAuth
                              : () => _refreshQr(preempt: true),
                          secondaryLabel: needsWeb ? '重试' : '网页认证',
                          onSecondary: needsWeb
                              ? () => _refreshQr(preempt: true)
                              : _openWebAuth,
                        ),
                      );
                    }

                    if (data == null) {
                      return AppCard(
                        child: AsyncStateView(
                          loading: false,
                          compact: true,
                          emptyText: '暂未获取到消费码',
                          onRetry: () => _refreshQr(preempt: true),
                        ),
                      );
                    }

                    final correction = data.mode == EcardQrMode.offline
                        ? AppQrCorrection.low
                        : AppQrCorrection.high;

                    return AppCard(
                      padding: const EdgeInsets.all(AppSpace.xl),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          AppQrCode(
                            data: data.qrcode,
                            correction: correction,
                            onTap: () {
                              _startTimer();
                              unawaited(_refreshQr(preempt: true));
                            },
                          ),
                          const SizedBox(height: AppSpace.lg),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              if (_c.loading) ...<Widget>[
                                const AppSpinner.tiny(),
                                const SizedBox(width: AppSpace.xs),
                              ],
                              Text(
                                '已更新 ${DateFmt.hms(data.fetchedAt)} · 点击二维码刷新',
                                style: TextStyle(
                                  fontSize: AppType.footnote,
                                  color: p.textSecondary,
                                  fontFeatures: AppType.numeric,
                                ),
                              ),
                            ],
                          ),
                          if (_c.error != null) ...<Widget>[
                            const SizedBox(height: AppSpace.xs),
                            Text(
                              _c.error!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.danger,
                              ),
                            ),
                          ],
                          const SizedBox(height: AppSpace.sm),
                          Text(
                            '45 秒自动更新 · 请勿截图发送他人',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: AppType.caption1,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppSpace.lg),
                AppCard(
                  onTap: _openTransactions,
                  child: Row(
                    children: <Widget>[
                      Container(
                        padding: const EdgeInsets.all(AppSpace.sm),
                        decoration: BoxDecoration(
                          color: p.redTintBg,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                        ),
                        child: Icon(
                          Icons.receipt_long_outlined,
                          color: p.usstRedText,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              '查看月度消费流水',
                              style: TextStyle(
                                fontSize: AppType.callout,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(height: AppSpace.xxs),
                            Text(
                              '按月统计食堂、超市消费与充值记录',
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: p.iconMuted),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
