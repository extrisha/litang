import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/sign/sign_target.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';
import '../../../widgets/auth_gate.dart';

/// 进行中的签到卡片（一网畅学 + 学习通，外观与入口统一）。
///
/// 卡片现在**不认识** `Rollcall` / `ChaoxingActivity`：页面把它们转成
/// [SignTarget] 再传进来，所以来源、类型、文案、能不能签都只有一处定义
/// （`data/sign/sign_target.dart`）。
///
/// 高度只留**一条**签到：同一时段通常只有一门课在签到，铺两条会把整页
/// 往下顶一大截。真有多条时右侧出一根常显的滚动条（见 [_ScrollableSignList]），
/// 滑一下就能看到剩下的。
///
/// 没有自己的刷新按钮：刷新交给页面级下拉（签到本来就在整页刷新里），
/// 只有失败态保留「重试」——那是最短的重试路径，不该被藏起来。
class RollcallCard extends StatelessWidget {
  const RollcallCard({
    super.key,
    required this.targets,
    required this.error,
    required this.refreshing,
    required this.onRetry,
    required this.onSign,
  });

  final List<SignTarget> targets;
  final String? error;
  final bool refreshing;
  final VoidCallback onRetry;

  /// 唯一的签到入口：点哪一条就交给页面按 [SignTarget.kind] 分发
  final ValueChanged<SignTarget> onSign;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          AppCardTitle(
            '进行中的签到',
            icon: PhosphorIconsRegular.userCheck,
            iconRole: AppAccentRole.rollcall,
            padding: EdgeInsets.only(
              left: AppSpace.lg,
              top: AppSpace.lg,
              right: AppSpace.lg,
              bottom: targets.isEmpty ? AppSpace.md : AppSpace.snug,
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (targets.isNotEmpty) ...<Widget>[
                  Text(
                    '${targets.length} 个',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: context.palette.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpace.xs),
                ],
                if (refreshing) const AppSpinner(),
              ],
            ),
          ),
          if (error != null && targets.isEmpty)
            // 「取不到」不能和「没有」长得一样：未登录直接给「去登录」，其余保留「重试」
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpace.lg,
                right: AppSpace.lg,
                bottom: AppSpace.lg,
              ),
              child: Center(
                child: AuthAwareErrorState(
                  compact: true,
                  message: error!,
                  onRetry: onRetry,
                ),
              ),
            )
          else if (targets.isEmpty)
            const Padding(
              padding: EdgeInsets.only(
                left: AppSpace.lg,
                right: AppSpace.lg,
                bottom: AppSpace.lg,
              ),
              child: Center(
                child: AsyncStateView(compact: true, emptyText: '暂无进行中的签到'),
              ),
            )
          else ...<Widget>[
            const AppInsetDivider(indent: AppSpace.lg, endIndent: AppSpace.lg),
            _ScrollableSignList(
              itemCount: targets.length,
              itemBuilder: (i) => _signTile(context, targets[i]),
            ),
          ],
        ],
      ),
    );
  }

  /// 一条签到 = 来源徽标 + 课程 + 说明 + 签到按钮。
  ///
  /// 整行**不做**成可点：签到是不可撤销的动作，误触代价大，入口只留右侧按钮。
  Widget _signTile(BuildContext context, SignTarget target) {
    final p = context.palette;
    final fromChaoxing = target.source == SignSource.chaoxing;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      child: Row(
        children: <Widget>[
          AppTag(
            target.sourceLabel,
            dense: true,
            color: fromChaoxing ? p.usstRedText : p.info,
            background: fromChaoxing ? p.redTintBg : p.infoBg,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  target.courseName,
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
                  target.detail,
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
          const SizedBox(width: AppSpace.sm),
          FilledButton(
            // 已签到 / 已结束 → onPressed 为 null，按钮自己变灰
            onPressed: target.canSign ? () => onSign(target) : null,
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(0, 32),
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.sm),
              ),
            ),
            child: Text(
              target.actionLabel,
              style: const TextStyle(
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

/// 只露一条的签到列表：超出的部分滚动看，右侧出常显滑条。
///
/// 高度上限 84 = 一行（66）+ 第二条露一小截，作为"还有一条"的提示；
/// 只有真的能滚时才把滑条常显——一条签到挂根滑条是纯噪音。
class _ScrollableSignList extends StatefulWidget {
  const _ScrollableSignList({
    required this.itemCount,
    required this.itemBuilder,
  });

  final int itemCount;
  final Widget Function(int index) itemBuilder;

  @override
  State<_ScrollableSignList> createState() => _ScrollableSignListState();
}

class _ScrollableSignListState extends State<_ScrollableSignList> {
  static const double _maxHeight = 84;

  final ScrollController _controller = ScrollController();
  bool _overflowing = false;

  /// 外层页面那个滚动视图的交接会话（见 [AppPageScrollHandoff]）。
  final AppPageScrollHandoff _handoff = AppPageScrollHandoff();

  late final AppBoundedBouncePhysics _mobilePhysics = AppBoundedBouncePhysics(
    handoff: _handoff.forwardDelta,
    flingHandoff: _handoff.forwardFling,
    onHandoffEnd: _handoff.endDrag,
  );

  late final AppBoundedBouncePhysics _desktopPhysics = AppBoundedBouncePhysics(
    handoff: _handoff.forwardDelta,
    flingHandoff: _handoff.forwardFling,
    onHandoffEnd: _handoff.endDrag,
    allowOverscroll: false,
  );

  /// 上次量溢出时的字号。字号一变，同一行就换个高度——2x 下"一条"可能就超过
  /// 84 的视口，那时滑条必须出现，不能只认 `itemCount` 变化。
  TextScaler? _measuredScale;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scale = MediaQuery.textScalerOf(context);
    if (_measuredScale == scale) return;
    _measuredScale = scale;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(covariant _ScrollableSignList oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.itemCount != widget.itemCount) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  void _measure() {
    if (!mounted || !_controller.hasClients) return;
    final overflow = _controller.position.maxScrollExtent > 0.5;
    if (overflow != _overflowing) setState(() => _overflowing = overflow);
  }

  @override
  void dispose() {
    _handoff.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _handoff.attach(pageScrollableOf(context));
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: _maxHeight),
      // 和待办模块同一套：高度上限 + 统一滚动壳。滑条**常显**（溢出时才显），
      // 因为这块面板本来就只有一两行高，"还有一条"要一眼看得见。
      child: AppScrollList(
        controller: _controller,
        padding: EdgeInsets.zero,
        separator: const AppInsetDivider(
          indent: AppSpace.lg,
          endIndent: AppSpace.lg,
        ),
        showBar: _overflowing,
        dragStartBehavior: DragStartBehavior.down,
        physics: AppMotion.isDesktop ? _desktopPhysics : _mobilePhysics,
        itemCount: widget.itemCount,
        itemBuilder: (context, i) => widget.itemBuilder(i),
      ),
    );
  }
}
