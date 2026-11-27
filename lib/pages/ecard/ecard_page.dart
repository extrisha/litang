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
import '../../widgets/app_refresh.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/async_state.dart';
import 'ecard_oauth_web_page.dart';
import 'ecard_transactions_page.dart';

/// 校园卡消费码页：支持下拉/点击刷新、45s 自动刷新、栈顶可见时自动拉亮及流水入口。
class EcardPage extends StatefulWidget {
  const EcardPage({super.key, this.api});

  final EcardApi? api;

  @override
  State<EcardPage> createState() => _EcardPageState();
}

class _EcardPageState extends State<EcardPage>
    with WidgetsBindingObserver, RouteAware {
  static const Duration _autoRefreshInterval = Duration(seconds: 45);

  final AsyncController<EcardQrData> _c = AsyncController<EcardQrData>(
    fallbackError: '消费码获取失败，请稍后重试',
  );

  Timer? _refreshTimer;
  PageRoute<dynamic>? _subscribedRoute;
  RouteObserver<PageRoute<dynamic>>? _subscribedObserver;
  bool _isRouteVisible = true;
  bool _isAppResumed = true;
  bool _openingWebAuth = false;

  EcardApi get _api => widget.api ?? EcardApi.instance;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _isAppResumed = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    _syncBrightness();
    unawaited(_refreshQr());
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    final observer = routeObserverFor(context);
    if (route is PageRoute<dynamic> &&
        (route != _subscribedRoute || observer != _subscribedObserver)) {
      _subscribedObserver?.unsubscribe(this);
      _subscribedRoute = route;
      _subscribedObserver = observer;
      observer.subscribe(this, route);
      _isRouteVisible = route.isCurrent;
      _syncBrightness();
      if (_isRouteVisible) {
        _startTimer();
      } else {
        _stopTimer();
      }
    }
  }

  @override
  void dispose() {
    _stopTimer();
    (_subscribedObserver ?? appRouteObserver).unsubscribe(this);
    _subscribedObserver = null;
    WidgetsBinding.instance.removeObserver(this);
    _isRouteVisible = false;
    unawaited(ScreenControl.setMaxBrightness(false));
    _c.dispose();
    super.dispose();
  }

  @override
  void didPush() {
    _isRouteVisible = true;
    _syncBrightness();
    _startTimer();
  }

  @override
  void didPushNext() {
    _isRouteVisible = false;
    _stopTimer();
    _syncBrightness();
  }

  @override
  void didPopNext() {
    _isRouteVisible = true;
    _syncBrightness();
    _startTimer();
    unawaited(_refreshQr(silent: true, preempt: true));
  }

  @override
  void didPop() {
    _isRouteVisible = false;
    _stopTimer();
    _syncBrightness();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppResumed = true;
      _syncBrightness();
      if (mounted && _isRouteVisible && isPageRouteTopmost(context)) {
        _startTimer();
        unawaited(_refreshQr(silent: true, preempt: true));
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _isAppResumed = false;
      _stopTimer();
      _syncBrightness();
    }
  }

  void _syncBrightness() {
    unawaited(
      ScreenControl.setMaxBrightness(
        mounted && _isRouteVisible && _isAppResumed,
      ),
    );
  }

  void _startTimer() {
    _stopTimer();
    if (!mounted || !_isRouteVisible || !_isAppResumed) return;
    _refreshTimer = Timer.periodic(_autoRefreshInterval, (_) {
      if (mounted && _isRouteVisible && _isAppResumed) {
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
      _api.fetchQrCode,
      preempt: preempt,
      onFailure: silent || !_c.hasData
          ? null
          : (msg) {
              if (mounted) AppToast.show(context, msg);
            },
    );
  }

  Future<void> _openWebAuth() async {
    if (_openingWebAuth) return;
    _openingWebAuth = true;
    try {
      final config = await EcardConfigService.instance.resolve();
      if (!mounted) return;
      final ok = await Navigator.of(context)
          .push<bool>(appRoute<bool>((_) => EcardOAuthWebPage(config: config)));
      if (ok == true && mounted) {
        unawaited(_refreshQr(preempt: true));
      }
    } finally {
      _openingWebAuth = false;
    }
  }

  Future<void> _openTransactions() async {
    await Navigator.of(
      context,
    ).push<void>(appRoute<void>((_) => EcardTransactionsPage(api: widget.api)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('校园卡消费码')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = desktopHorizontalInset(
              constraints.maxWidth,
              maxContentWidth: 480,
              minHorizontal: AppSpace.pageH,
            );
            return AppRefreshView(
              onRefresh: () {
                _startTimer();
                return _refreshQr(preempt: true);
              },
              child: AppScrollList.children(
                physics: kAppListPhysics,
                padding: EdgeInsets.only(
                  left: hPad,
                  right: hPad,
                  top: AppSpace.lg,
                  bottom: AppSpace.xxl,
                ),
                children: <Widget>[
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
                            secondaryLabel: '重新获取',
                            onSecondary: () => _refreshQr(preempt: true),
                          ),
                        );
                      }

                      return AppCard(
                        padding: const EdgeInsets.all(AppSpace.xl),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Opacity(
                              opacity: (_c.error != null && needsWeb)
                                  ? 0.35
                                  : 1.0,
                              child: AppQrCode(
                                data: data.qrcode,
                                correction: AppQrCorrection.low,
                                onTap: () {
                                  _startTimer();
                                  unawaited(_refreshQr(preempt: true));
                                },
                              ),
                            ),
                            const SizedBox(height: AppSpace.lg),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                if (_c.loading) ...<Widget>[
                                  const AppSpinner.tiny(),
                                  const SizedBox(width: AppSpace.xs),
                                ],
                                Flexible(
                                  child: Text(
                                    '已更新 ${DateFmt.hms(data.fetchedAt)} · 下拉或点击刷新',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: AppType.footnote,
                                      color: p.textSecondary,
                                      fontFeatures: AppType.numeric,
                                    ),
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
                              if (needsWeb) ...<Widget>[
                                const SizedBox(height: AppSpace.sm),
                                OutlinedButton(
                                  onPressed: _openWebAuth,
                                  child: const Text('统一认证登录'),
                                ),
                              ],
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
                        const AppIconBadge(icon: Icons.receipt_long_outlined),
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
                        Icon(Icons.chevron_right, size: 18, color: p.textMuted),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
