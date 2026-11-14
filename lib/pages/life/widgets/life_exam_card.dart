import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/lms/todo_api.dart';
import '../../../widgets/app_surfaces.dart';

/// 考试安排列表卡片
class LifeExamCard extends StatelessWidget {
  const LifeExamCard({super.key, required this.exams});

  final List<LmsExam> exams;

  @override
  Widget build(BuildContext context) {
    if (exams.isEmpty) {
      return const SizedBox.shrink();
    }
    final p = context.palette;
    return AppCard(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.event_note_outlined, size: 18, color: p.usstRed),
              const SizedBox(width: AppSpace.sm),
              Text(
                '考试安排',
                style: TextStyle(
                  fontSize: AppType.callout,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                  height: AppType.lineSnug,
                ),
              ),
              const Spacer(),
              Text(
                '${exams.length} 场',
                style: TextStyle(
                  fontSize: AppType.caption1,
                  color: p.textSecondary,
                ),
              ),
            ],
          ),
          SizedBox(
            height: 150,
            child: ListView.separated(
              padding: const EdgeInsets.only(top: AppSpace.sm),
              itemCount: exams.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpace.sm),
              itemBuilder: (context, i) => _examTile(context, exams[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _examTile(BuildContext context, LmsExam exam) {
    final p = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            exam.courseName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.body,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
              height: AppType.lineSnug,
            ),
          ),
          const SizedBox(height: AppSpace.xxs),
          Text(
            <String>[
              if (exam.termLabel.isNotEmpty) exam.termLabel,
              exam.timePending ? '时间待公布' : exam.timeText,
              if (exam.location.isNotEmpty) exam.location,
            ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: AppType.caption2,
              color: p.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
