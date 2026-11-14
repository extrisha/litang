import 'package:flutter/material.dart';

import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/date_format.dart';
import '../data/jwc/rank_api.dart';
import '../data/jwc/rank_repository.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_toast.dart';
import '../widgets/async_state.dart';

/// 专业排名：从教务「专业排名证明」PDF 里解析出的名次。
class RankPage extends StatefulWidget {
  const RankPage({super.key});

  @override
  State<RankPage> createState() => _RankPageState();
}

class _RankPageState extends State<RankPage> {
  RankInfo? _info;
  bool _loading = false;

  /// 失败原因。之前没有这个字段，请求失败会和「还没有排名数据」长得一模一样。
  String? _error;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final cached = await RankRepository.loadCache();
    if (!mounted) {
      return;
    }
    setState(() => _info = cached);

    final auth = JwglAuth.instance;
    if (!auth.isLoggedIn) {
      await auth.restore();
      if (!mounted) {
        return;
      }
      setState(() {});
    }
    if (auth.isLoggedIn) {
      await _refresh(silent: true);
    }
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) {
      return;
    }
    final auth = JwglAuth.instance;
    if (!auth.isLoggedIn) {
      if (!silent) {
        _toast('请先登录教务系统');
      }
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final ok = await auth.ensureSession();
      if (!ok) {
        if (mounted) {
          const message = '登录已过期，请回「我的」重新登录';
          setState(() => _error = message);
          if (!silent) {
            _toast(message);
          }
        }
        return;
      }
      final info = await RankRepository.refresh(auth.client!);
      if (!mounted) {
        return;
      }
      setState(() {
        _info = info;
        _error = null;
      });
    } on RankException catch (error) {
      if (mounted) {
        // 静默刷新失败也必须留下错误状态，否则界面会显示成「还没有排名数据」
        setState(() => _error = error.message);
        if (!silent) {
          _toast(error.message);
        }
      }
    } catch (_) {
      if (mounted) {
        const message = '获取排名失败，请稍后重试';
        setState(() => _error = message);
        if (!silent) {
          _toast(message);
        }
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  void _toast(String message) => AppToast.show(context, message);

  @override
  Widget build(BuildContext context) {
    final info = _info;
    return Scaffold(
      backgroundColor: AppColors.bg,
      // 刷新统一走页面下拉：AppBar 上不再挂刷新按钮和它的转圈
      appBar: AppBar(title: const Text('专业排名')),
      body: AppRefreshView(
        onRefresh: () => _refresh(),
        child: ListView(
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
                loading: _loading,
                error: _error,
                emptyText: JwglAuth.instance.isLoggedIn
                    ? '还没有排名数据，下拉刷新试试'
                    : '登录后自动同步排名',
                onRetry: () => _refresh(),
              ),
            ] else ...<Widget>[
              _rankCard(info),
            ],
          ],
        ),
      ),
    );
  }

  Widget _rankCard(RankInfo info) {
    final percent = info.percentile.clamp(0.0, 100.0);
    return Container(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpace.xxl,
        horizontal: AppSpace.xl,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        children: <Widget>[
          if (info.major.isNotEmpty)
            Text(
              info.major,
              style: const TextStyle(
                fontSize: AppType.subhead,
                color: AppColors.textSecondary,
              ),
            ),
          const SizedBox(height: AppSpace.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '${info.rank}',
                style: const TextStyle(
                  fontSize: AppType.hero,
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: AppColors.usstRed,
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.sm),
                child: Text(
                  '/ ${info.total} 名',
                  style: const TextStyle(
                    fontSize: AppType.headline,
                    color: AppColors.textSecondary,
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
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.micro),
            child: LinearProgressIndicator(
              value: percent / 100,
              minHeight: 6,
              backgroundColor: AppColors.surfaceMuted,
              valueColor: const AlwaysStoppedAnimation<Color>(
                AppColors.usstRed,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          Text(
            '更新于 ${_formatTime(info.updatedAt)}',
            style: const TextStyle(
              fontSize: AppType.caption2,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  String _formatTime(DateTime time) => DateFmt.mdHm(time);
}
