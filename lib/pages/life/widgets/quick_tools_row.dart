import 'package:flutter/material.dart';

import '../../../data/auth/jwgl_auth.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/auth_gate.dart';

import '../../../app_palette.dart';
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
    final p = context.palette;
    return Row(
      children: <Widget>[
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.event_seat_outlined,
            title: '空间预约',
            color: p.info,
            bgColor: p.infoBg,
            onTap: () => _pushIfLoggedIn(context, const SpaceBookingPage()),
          ),
        ),
        const SizedBox(width: AppSpace.snug),
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.meeting_room_outlined,
            title: '教室与排课',
            color: p.usstRedText,
            bgColor: p.redTintBg,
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
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    final p = context.palette;
    // 底色/描边留在外层（按下时不缩），只缩内容：缩整块会把页面底色从
    // 两侧露出来，看着像卡片忽然变窄了。
    return PressableCard(
      borderRadius: AppRadius.card,
      color: p.card,
      borderColor: p.divider,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(AppSpace.sm),
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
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
