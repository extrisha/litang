import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_spinner.dart';

/// 未登录时的占位：说明 + 唯一的登录入口。
///
/// 从 `today_page._unloggedPlaceholder` 抽出。登录动作本身（`openAuthLogin`
/// + 登录成功后重载）留在页面，这里只接一个回调。
class TodayUnloggedPlaceholder extends StatelessWidget {
  const TodayUnloggedPlaceholder({super.key, required this.onLogin});

  final VoidCallback onLogin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpace.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              padding: const EdgeInsets.all(AppSpace.xl),
              decoration: BoxDecoration(color: p.card, shape: BoxShape.circle),
              child: Icon(
                PhosphorIconsRegular.calendarDots,
                size: 48,
                color: p.usstRedText,
              ),
            ),
            const SizedBox(height: AppSpace.lg),
            Text(
              '登录教务，一键同步课表',
              style: TextStyle(
                fontSize: AppType.headline,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: AppSpace.xl),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: p.usstRed,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.xxl,
                  vertical: AppSpace.md,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
              ),
              onPressed: onLogin,
              icon: const Icon(PhosphorIconsRegular.signIn, size: 18),
              label: const Text('立即登录教务'),
            ),
          ],
        ),
      ),
    );
  }
}

/// 已登录但还没有课表时的占位。
///
/// **要区分「真的没课」和「同步失败」**——原来两者都显示「暂无课表数据」，
/// 同步失败被读成"这学期没课"。
class TodayEmptyPlaceholder extends StatelessWidget {
  const TodayEmptyPlaceholder({
    super.key,
    required this.failed,
    required this.syncing,
    required this.onRetry,
  });

  final bool failed;

  /// 正在同步：按钮位置换成菊花
  final bool syncing;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            failed
                ? PhosphorIconsRegular.cloudSlash
                : PhosphorIconsRegular.calendarX,
            size: 48,
            color: p.textSecondary,
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            failed ? '课表同步失败，请检查网络后重试' : '暂无课表数据',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: AppType.callout, color: p.textSecondary),
          ),
          const SizedBox(height: AppSpace.lg),
          if (syncing)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpace.sm),
              child: AppSpinner(),
            )
          else
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(PhosphorIconsRegular.arrowClockwise, size: 16),
              label: Text(failed ? '重新同步' : '重新获取'),
            ),
        ],
      ),
    );
  }
}
