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
import '../../widgets/app_pressable.dart';
import '../../widgets/app_refresh.dart';
import '../../widgets/app_routes.dart';
import '../../widgets/app_scroll_list.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/async_state.dart';
import 'ecard_oauth_web_page.dart';
import 'widgets/ecard_transaction_cards.dart';

/// 一卡通月度消费流水页：支持按月切换查询收支明细。
class EcardTransactionsPage extends StatefulWidget {
  const EcardTransactionsPage({super.key, this.api});

  final EcardApi? api;

  @override
  State<EcardTransactionsPage> createState() => _EcardTransactionsPageState();
}

class _EcardTransactionsPageState extends State<EcardTransactionsPage> {
  final AsyncController<EcardMonthlyTransactions> _c =
      AsyncController<EcardMonthlyTransactions>(
        fallbackError: '消费流水获取失败，请稍后重试',
      );

  late DateTime _selectedMonth;
  late final DateTime _currentMonth;
  bool _openingWebAuth = false;
  bool _pickingMonth = false;

  EcardApi get _api => widget.api ?? EcardApi.instance;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _currentMonth = DateTime(now.year, now.month);
    _selectedMonth = _currentMonth;
    unawaited(_load());
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _formatMonthTitle(DateTime d) => '${d.year}年${d.month}月';

  bool get _canGoNext => _selectedMonth.isBefore(_currentMonth);

  DateTime get _minMonth =>
      DateTime(_currentMonth.year - 3, _currentMonth.month);

  bool get _canGoPrev => _selectedMonth.isAfter(_minMonth);

  Future<void> _load({bool preempt = false}) async {
    final ym = DateFmt.ym(_selectedMonth);
    await _c.run(
      () => _api.fetchMonthlyTransactions(ym),
      preempt: preempt,
      onFailure: !_c.hasData
          ? null
          : (msg) {
              if (mounted) AppToast.show(context, msg);
            },
    );
  }

  void _shiftMonth(int delta) {
    final target = DateTime(_selectedMonth.year, _selectedMonth.month + delta);
    if (target.isAfter(_currentMonth) || target.isBefore(_minMonth)) return;
    if (target == _selectedMonth) return;
    setState(() => _selectedMonth = target);
    _c.clear();
    unawaited(_load(preempt: true));
  }

  Future<void> _pickMonth() async {
    if (_pickingMonth) return;
    _pickingMonth = true;
    try {
      final months = <DateTime>[];
      var cursor = _currentMonth;
      while (!cursor.isBefore(_minMonth)) {
        months.add(cursor);
        cursor = DateTime(cursor.year, cursor.month - 1);
      }
      final picked = await showEcardMonthPicker(
        context: context,
        months: months,
        selectedMonth: _selectedMonth,
      );
      if (picked != null && picked != _selectedMonth && mounted) {
        setState(() => _selectedMonth = picked);
        _c.clear();
        unawaited(_load(preempt: true));
      }
    } finally {
      _pickingMonth = false;
    }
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
        unawaited(_load(preempt: true));
      }
    } finally {
      _openingWebAuth = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('月度消费流水')),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = desktopHorizontalInset(
              constraints.maxWidth,
              maxContentWidth: 720,
              minHorizontal: AppSpace.pageH,
            );
            return Column(
              children: <Widget>[
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: hPad,
                    vertical: AppSpace.sm,
                  ),
                  child: AppCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.sm,
                      vertical: AppSpace.xs,
                    ),
                    child: Row(
                      children: <Widget>[
                        IconButton(
                          icon: const Icon(Icons.chevron_left),
                          tooltip: '上个月',
                          onPressed: _canGoPrev ? () => _shiftMonth(-1) : null,
                        ),
                        Expanded(
                          child: AppPressable(
                            borderRadius: BorderRadius.circular(AppRadius.sm),
                            onTap: _pickMonth,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: AppSpace.sm,
                              ),
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  Text(
                                    _formatMonthTitle(_selectedMonth),
                                    style: TextStyle(
                                      fontSize: AppType.callout,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: AppSpace.xs),
                                  Icon(
                                    Icons.expand_more,
                                    size: 18,
                                    color: p.textSecondary,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right),
                          tooltip: '下个月',
                          onPressed: _canGoNext ? () => _shiftMonth(1) : null,
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListenableBuilder(
                    listenable: _c,
                    builder: (context, _) {
                      final data = _c.data;
                      final needsWeb = _c.failure == AppFailure.auth;

                      if (_c.loading && data == null) {
                        return const AsyncStateView(loading: true);
                      }
                      if (_c.error != null && data == null) {
                        return AsyncStateView(
                          loading: false,
                          error: _c.error,
                          retryLabel: needsWeb ? '统一认证登录' : '重试',
                          onRetry: needsWeb
                              ? _openWebAuth
                              : () => _load(preempt: true),
                          secondaryLabel: needsWeb ? '重试' : null,
                          onSecondary: needsWeb
                              ? () => _load(preempt: true)
                              : null,
                        );
                      }
                      if (data == null || data.items.isEmpty) {
                        final hasAuthErr = _c.error != null && needsWeb;
                        return AsyncStateView(
                          loading: false,
                          error: _c.error,
                          emptyText: '本月暂无消费记录',
                          retryLabel: hasAuthErr ? '统一认证登录' : '重试',
                          onRetry: hasAuthErr
                              ? _openWebAuth
                              : () => _load(preempt: true),
                          secondaryLabel: hasAuthErr ? '重试' : null,
                          onSecondary: hasAuthErr
                              ? () => _load(preempt: true)
                              : null,
                        );
                      }

                      return AppRefreshView(
                        onRefresh: () => _load(preempt: true),
                        child: AppScrollList(
                          physics: kAppListPhysics,
                          padding: EdgeInsets.only(
                            left: hPad,
                            right: hPad,
                            top: AppSpace.xs,
                            bottom: AppSpace.xxl,
                          ),
                          itemCount: data.items.length + 1,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpace.md,
                                ),
                                child: EcardMonthlySummaryCard(data: data),
                              );
                            }
                            return Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSpace.sm,
                              ),
                              child: EcardTransactionItemCard(
                                item: data.items[index - 1],
                              ),
                            );
                          },
                        ),
                      );
                    },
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
