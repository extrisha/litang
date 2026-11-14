import 'package:flutter/material.dart';

import '../../../widgets/app_motion.dart';
import '../../../widgets/app_routes.dart';

import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../classroom_query_page.dart';
import '../../space_booking_page.dart';

/// 校园生活服务快捷入口行（空间预约 + 教室与排课）
class QuickToolsRow extends StatelessWidget {
  const QuickToolsRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.event_seat_outlined,
            title: '空间预约',
            desc: '图书馆 · 研讨间/静音舱',
            color: const Color(0xFF1E88E5),
            bgColor: const Color(0xFFE8F3FC),
            onTap: () {
              Navigator.of(context)
                  .push(appRoute<void>((_) => const SpaceBookingPage()));
            },
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _quickToolTile(
            context: context,
            icon: Icons.meeting_room_outlined,
            title: '教室与排课',
            desc: '空教室 · 全校课表',
            color: AppColors.usstRed,
            bgColor: const Color(0xFFFDE8E8),
            onTap: () {
              Navigator.of(context)
                  .push(appRoute<void>((_) => const ClassroomQueryPage()));
            },
          ),
        ),
      ],
    );
  }

  Widget _quickToolTile({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String desc,
    required Color color,
    required Color bgColor,
    required VoidCallback onTap,
  }) {
    return PressableScale(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.card),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.md,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(AppRadius.card),
            border: Border.all(color: AppColors.divider, width: 0.8),
          ),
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
                      style: const TextStyle(
                        fontSize: AppType.subhead,
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      desc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppType.caption2,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
