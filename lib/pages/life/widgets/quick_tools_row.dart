import 'package:flutter/material.dart';

import '../../../data/auth/jwgl_auth.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/auth_gate.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../classroom_query_page.dart';
import '../../space/space_booking_page.dart';

/// 校园生活服务快捷入口行（空间预约 + 教室与排课）
class QuickToolsRow extends StatelessWidget {
  const QuickToolsRow({super.key});

  void _pushIfLoggedIn(BuildContext context, Widget page) {
    if (!JwglAuth.instance.isLoggedIn) {
      AppToast.show(context, AuthGate.jwgl.message);
      return;
    }
    Navigator.of(context).push(appRoute<void>((_) => page));
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.event_seat_outlined,
            title: '空间预约',
            tone: AppIconTone.brand,
            role: AppAccentRole.space,
            onTap: () => _pushIfLoggedIn(context, const SpaceBookingPage()),
          ),
        ),
        const SizedBox(width: AppSpace.snug),
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.meeting_room_outlined,
            title: '教室与排课',
            tone: AppIconTone.brand,
            role: AppAccentRole.classroom,
            onTap: () => _pushIfLoggedIn(context, const ClassroomQueryPage()),
          ),
        ),
      ],
    );
  }

  Widget _quickToolTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    String? desc,
    required AppIconTone tone,
    AppAccentRole? role,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    final roleColors = context.skin.roleOf(role);
    // 底色/描边留在外层（按下时不缩），只缩内容：缩整块会把页面底色从
    // 两侧露出来，看着像卡片忽然变窄了。
    return PressableCard(
      borderRadius: AppRadius.card,
      color: p.card,
      borderColor: roleColors?.border,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          AppIconBadge(icon: icon, tone: tone, role: role, size: 36),
          const SizedBox(width: AppSpace.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                if (desc != null && desc.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpace.xxs),
                  Text(
                    desc,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.caption2,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
