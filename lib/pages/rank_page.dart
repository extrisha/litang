import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../app_palette.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';
import '../data/async_controller.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/jwgl_session_runner.dart';
import '../data/date_format.dart';
import '../data/jwc/rank_api.dart';
import '../data/jwc/rank_repository.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_toast.dart';
import '../widgets/async_state.dart';
import '../widgets/app_scroll_list.dart';

/// 专业排名：从教务「专业排名证明」PDF 里解析出的名次。
class RankPage extends StatefulWidget {
  const RankPage({super.key});

  @override
  State<RankPage> createState() => _RankPageState();
}

class _RankPageState extends State<RankPage> {
  /// 数据 / loading / error 三件套 + 去重 + 代次守卫都在这一层
  final AsyncController<RankInfo> _rank = AsyncController<RankInfo>();

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  @override
  void dispose() {
    _rank.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() => JwglSessionRunner.bootstrap(
    _rank,
    loadCache: RankRepository.loadCache,
    fetch: RankRepository.refresh,
    isMounted: () => mounted,
    // 登录态不在 controller 里：它决定空态文案（「登录后自动同步排名」）
    onAuthRestored: () => setState(() {}),
    expiredMessage: AuthGate.jwgl.expiredMessage,
  );

  Future<void> _refresh({bool silent = false}) => JwglSessionRunner.refresh(
    _rank,
    fetch: RankRepository.refresh,
    silent: silent,
    onUnauthenticated: _toast,
    // 静默刷新失败不打扰用户；error 仍然留在 controller 里，
    // 所以界面不会把「取不到」显示成「还没有排名数据」
    onFailure: _toast,
    unauthenticatedMessage: AuthGate.jwgl.message,
    expiredMessage: AuthGate.jwgl.expiredMessage,
  );

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      // 刷新统一走页面下拉：AppBar 上不再挂刷新按钮和它的转圈
      appBar: AppBar(title: const Text('专业排名')),
      body: ListenableBuilder(
        listenable: _rank,
        builder: (context, _) {
          final info = _rank.data;
          return AppRefreshView(
            onRefresh: () => _refresh(),
            child: AppScrollList.children(
              maxContentWidth: AppContentWidth.standard,
              physics: kAppListPhysics,
              padding: const EdgeInsets.fromLTRB(
                AppSpace.pageH,
                AppSpace.lg,
                AppSpace.pageH,
                AppSpace.xxl,
              ),
              children: <Widget>[
                if (info == null) ...<Widget>[
                  // 空/错态也要可滚动，否则下拉拉不动、没法重试
                  SizedBox(height: MediaQuery.sizeOf(context).height * 0.16),
                  AsyncStateView(
                    loading: _rank.loading,
                    error: _rank.error,
                    emptyText: JwglAuth.instance.isLoggedIn
                        ? '还没有排名数据，下拉刷新试试'
                        : '登录后自动同步排名',
                    onRetry: () => _refresh(),
                  ),
                ] else ...<Widget>[_rankCard(info)],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _rankCard(RankInfo info) {
    final p = context.palette;
    final percent = info.percentile.clamp(0.0, 100.0);
    return AppCard(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpace.xxl,
        horizontal: AppSpace.xl,
      ),
      child: Column(
        children: <Widget>[
          if (info.major.isNotEmpty)
            Text(
              info.major,
              style: TextStyle(
                fontSize: AppType.subhead,
                color: p.textSecondary,
              ),
            ),
          const SizedBox(height: AppSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '${info.rank}',
                style: TextStyle(
                  fontSize: AppType.hero,
                  height: AppType.lineSingle,
                  fontWeight: FontWeight.w700,
                  fontFeatures: AppType.numeric,
                  color: p.usstRedText,
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Text(
                  '/ ${info.total} 名',
                  style: TextStyle(
                    fontSize: AppType.headline,
                    color: p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.lg),
          // 「超过 x%」原来只有一行小字，读不出量感；配一条细条更直观
          Row(
            children: <Widget>[
              Text(
                '超过 ${percent.toStringAsFixed(1)}% 的同学',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          AppProgressBar(
            value: percent / 100,
            minHeight: 6,
            radius: AppRadius.micro,
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            '更新于 ${DateFmt.mdHm(info.updatedAt)}',
            style: TextStyle(fontSize: AppType.caption2, color: p.textMuted),
          ),
        ],
      ),
    );
  }
}
