import 'package:flutter/material.dart';

import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/lms/todo_api.dart';

/// 考试安排列表卡片
class LifeExamCard extends StatelessWidget {
  const LifeExamCard({super.key, required this.exams});

  final List<LmsExam> exams;

  @override
  Widget build(BuildContext context) {
    if (exams.isEmpty) {
      return const SizedBox.shrink();
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.xl),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.event_note_outlined,
                size: 18,
                color: AppColors.usstRed,
              ),
              const SizedBox(width: AppSpace.sm),
              const Text('考试安排', style: AppText.cardTitleStrong),
              const Spacer(),
              Text(
                '${exams.length} 场',
                style: const TextStyle(
                  fontSize: AppType.caption1,
                  color: AppColors.textSecondary,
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
              itemBuilder: (context, i) => _examTile(exams[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _examTile(LmsExam exam) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.md,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            exam.courseName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppText.itemTitle,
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
            style: const TextStyle(
              fontSize: AppType.caption2,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
