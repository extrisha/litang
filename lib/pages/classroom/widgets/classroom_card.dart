import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/jwc/classroom_api.dart';

/// 单个教室状态卡片
class ClassroomCard extends StatelessWidget {
  const ClassroomCard({super.key, required this.room});

  final ClassroomInfo room;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!room.isKnown) {
      return Card(
        child: ListTile(
          leading: Icon(Icons.help_outline, color: p.textSecondary),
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
        color: p.card,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(
          color: room.isFree ? p.successBorderSoft : p.border,
          width: room.isFree ? 1 : 0.8,
        ),
        boxShadow: AppShadow.tile,
      ),
      child: Row(
        children: <Widget>[
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: room.isFree ? p.successFaint : p.redTintBg,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: Icon(
              room.isFree
                  ? Icons.meeting_room_outlined
                  : Icons.lock_clock_outlined,
              size: 20,
              color: room.isFree ? p.successText : p.usstRed,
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
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.bold,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.micro),
                      ),
                      child: Text(
                        room.building,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                if (room.isFree)
                  Text(
                    '当前时段空闲 · 可自习',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.successText,
                      fontWeight: FontWeight.w500,
                    ),
                  )
                else
                  Text(
                    '占用：${room.occupiedCourse} (${room.occupiedTeacher}) · ${room.timeRange}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.usstRed,
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: room.isFree ? p.successBg : p.dangerBg,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Text(
              room.isFree ? '可自习' : '有课',
              style: TextStyle(
                fontSize: AppType.caption1,
                fontWeight: FontWeight.bold,
                color: room.isFree ? p.successText : p.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
