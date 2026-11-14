import 'package:flutter/material.dart';

import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/classroom_api.dart';

/// 单个教室状态卡片
class ClassroomCard extends StatelessWidget {
  const ClassroomCard({super.key, required this.room});

  final ClassroomInfo room;

  @override
  Widget build(BuildContext context) {
    if (!room.isKnown) {
      return Card(
        child: ListTile(
          leading: const Icon(
            Icons.help_outline,
            color: AppColors.textSecondary,
          ),
          title: Text('${room.name} · ${room.building}'),
          subtitle: const Text('尚未取得排课数据，无法确认是否空闲'),
          trailing: const Text('待确认'),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: room.isFree ? AppColors.successBorderSoft : AppColors.border,
          width: room.isFree ? 1 : 0.8,
        ),
        boxShadow: const <BoxShadow>[
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 4,
            offset: Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: room.isFree ? AppColors.successFaint : AppColors.redTintBg,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              room.isFree
                  ? Icons.meeting_room_outlined
                  : Icons.lock_clock_outlined,
              size: 20,
              color: room.isFree ? const Color(0xFF16A34A) : AppColors.usstRed,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text(
                      room.name,
                      style: const TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.micro),
                      ),
                      child: Text(
                        room.building,
                        style: const TextStyle(
                          fontSize: AppType.caption1,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (room.isFree)
                  const Text(
                    '当前时段空闲 · 可自习',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: Color(0xFF16A34A),
                      fontWeight: FontWeight.w500,
                    ),
                  )
                else
                  Text(
                    '占用：${room.occupiedCourse} (${room.occupiedTeacher}) · ${room.timeRange}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.footnote,
                      color: AppColors.usstRed,
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: room.isFree ? AppColors.successBg : AppColors.dangerBg,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Text(
              room.isFree ? '可自习' : '有课',
              style: TextStyle(
                fontSize: AppType.caption1,
                fontWeight: FontWeight.bold,
                color: room.isFree
                    ? AppColors.successText
                    : const Color(0xFFB91C1C),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
