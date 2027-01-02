import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../data/models.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';

/// 首页信息流里的一条通知。
///
/// 外观沿用原来的设计：白底、圆角、**左侧 3px 类型色条**、右侧时间与箭头；
/// 点击反馈走全站那套——整块叠跟手柔光、内容缩到 0.97。
///
/// 两个容易写错的点（都是踩过的）：
///   * 色条画在**内层** Container 上、由外层 `clipBehavior` 按圆角裁掉。
///     如果让卡片表面去裁而色条在外，左上/左下会露出两个直角；
///   * 缩放只套在内容 Row 上，色条不跟着缩。否则按下时色条会内缩一两像素，
///     左边露出一条白缝（看起来像"按下去卡片裂了"）。
class NoticeRow extends StatelessWidget {
  const NoticeRow({
    super.key,
    required this.notice,
    required this.onTap,
    this.onSecondaryTapPosition,
  });

  final Notice notice;
  final VoidCallback onTap;
  final ValueChanged<Offset>? onSecondaryTapPosition;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final color = p.noticeKind[notice.kind] ?? p.textMuted;
    final radius = BorderRadius.circular(AppRadius.card);
    final row = Padding(
      padding: const EdgeInsets.only(bottom: AppSpace.sm),
      child: AppPressable(
        borderRadius: radius,
        onTap: onTap,
        builder: (context, pressed) => Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: p.card,
            borderRadius: radius,
            border: skin.cardBordered
                ? Border.all(color: p.border, width: 0.8)
                : null,
          ),
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 3)),
            ),
            padding: const EdgeInsets.fromLTRB(
              AppSpace.sm,
              AppSpace.md,
              AppSpace.sm,
              AppSpace.md,
            ),
            child: PressScaleContent(
              pressed: pressed,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            // 类型色取自当前主题的 noticeKind，底色按它派生成
                            // 12%；标签本体的内边距/字号/圆角仍走 AppTag 的紧凑档
                            AppTag(
                              notice.kind,
                              color: color,
                              background: color.withValues(alpha: 0.12),
                              dense: true,
                              emphasis: true,
                            ),
                            const SizedBox(width: AppSpace.tight),
                            Flexible(
                              child: Text(
                                notice.dept,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.caption2,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpace.xs),
                        Text(
                          notice.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppType.subhead,
                            height: AppType.lineSnug,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Column(
                    children: <Widget>[
                      Text(
                        notice.timeLabel,
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Icon(
                        PhosphorIconsRegular.caretRight,
                        size: 16,
                        color: p.textSecondary,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    if (!AppMotion.isDesktop || onSecondaryTapPosition == null) return row;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind == PointerDeviceKind.mouse &&
            (event.buttons & kSecondaryMouseButton) != 0) {
          onSecondaryTapPosition!(event.position);
        }
      },
      child: row,
    );
  }
}
