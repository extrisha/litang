import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_client.dart';
import '../../../data/lms/rollcall_api.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_surfaces.dart';

/// 进行中的签到卡片（支持一网畅学 / 学习通签到展示与触发）
///
/// 没有自己的刷新按钮：刷新交给页面级下拉（签到本来就在整页刷新里），
/// 只有失败态保留「重试」——那是最短的重试路径，不该被藏起来。
class RollcallCard extends StatelessWidget {
  const RollcallCard({
    super.key,
    required this.rollcalls,
    required this.cxActivities,
    required this.error,
    required this.refreshing,
    required this.onRetry,
    required this.onSignRollcall,
    required this.onSignChaoxing,
  });

  final List<Rollcall> rollcalls;
  final List<ChaoxingActivity> cxActivities;
  final String? error;
  final bool refreshing;
  final VoidCallback onRetry;
  final void Function(Rollcall rollcall) onSignRollcall;
  final void Function(ChaoxingActivity activity) onSignChaoxing;

  VoidCallback? _signAction(Rollcall rollcall) {
    if (!rollcall.isSignable) {
      return null;
    }
    return () => onSignRollcall(rollcall);
  }

  String _signLabel(Rollcall rollcall) {
    if (rollcall.isSigned) {
      return '已签到';
    }
    if (rollcall.isExpired) {
      return '已结束';
    }
    if (rollcall.isNumberRollcall) {
      return '输入口令';
    }
    if (rollcall.isRadarRollcall) {
      return '雷达签到';
    }
    if (rollcall.isQrRollcall) {
      return '扫码签到';
    }
    return '去签到';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.how_to_reg_outlined, size: 18, color: p.usstRed),
              const SizedBox(width: AppSpace.sm),
              Text(
                '进行中的签到',
                style: TextStyle(
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const Spacer(),
              if (rollcalls.isNotEmpty || cxActivities.isNotEmpty) ...<Widget>[
                Text(
                  '${rollcalls.length + cxActivities.length} 个',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(width: AppSpace.xs),
              ],
              if (refreshing) const AppSpinner(),
            ],
          ),
          const SizedBox(height: 10),
          if (error != null && rollcalls.isEmpty && cxActivities.isEmpty)
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    error!,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('重试')),
              ],
            )
          else if (rollcalls.isEmpty && cxActivities.isEmpty)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '暂无进行中的签到',
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    color: p.textSecondary,
                  ),
                ),
              ],
            )
          else
            Column(
              children: <Widget>[
                for (final rollcall in rollcalls)
                  _buildRollcallTile(context, rollcall),
                for (final activity in cxActivities)
                  _buildCxActivityTile(context, activity),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildRollcallTile(BuildContext context, Rollcall rollcall) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: p.infoBg,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppRadius.xs,
              vertical: AppSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: p.infoBg,
              borderRadius: BorderRadius.circular(AppRadius.micro),
            ),
            child: Text(
              '一网畅学',
              style: TextStyle(fontSize: AppType.caption2, color: p.info),
            ),
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  rollcall.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '${rollcall.typeLabel}'
                  '${rollcall.timeText.isEmpty ? '' : ' · ${rollcall.timeText}'}',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          FilledButton(
            onPressed: _signAction(rollcall),
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              minimumSize: const Size(0, 32),
            ),
            child: Text(
              _signLabel(rollcall),
              style: const TextStyle(fontSize: AppType.footnote),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCxActivityTile(BuildContext context, ChaoxingActivity activity) {
    final p = context.palette;
    return Container(
      margin: const EdgeInsets.only(bottom: AppSpace.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: p.redTintBg,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppRadius.xs,
              vertical: AppSpace.xxs,
            ),
            decoration: BoxDecoration(
              color: p.redTint,
              borderRadius: BorderRadius.circular(AppRadius.micro),
            ),
            child: Text(
              '学习通',
              style: TextStyle(fontSize: AppType.caption2, color: p.usstRed),
            ),
          ),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  activity.courseName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.body,
                    fontWeight: FontWeight.w600,
                    color: p.textPrimary,
                    height: AppType.lineSnug,
                  ),
                ),
                const SizedBox(height: AppSpace.xs),
                Text(
                  '${activity.typeLabel} · ${activity.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          ElevatedButton(
            onPressed: () => onSignChaoxing(activity),
            style: ElevatedButton.styleFrom(
              backgroundColor: p.usstRed,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 28),
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.xs),
              ),
            ),
            child: const Text(
              '去签到',
              style: TextStyle(
                fontSize: AppType.footnote,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
