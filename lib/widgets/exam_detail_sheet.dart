import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import '../data/campus_places.dart';
import '../data/jwc/exam_schedule.dart';
import '../data/lms/todo_api.dart';
import '../services/reminder_service.dart';
import 'app_overlays.dart';
import 'app_scroll_list.dart';
import 'app_surfaces.dart';
import 'deadline_reminder_card.dart';

/// 校园页与课表页共用的考试详情弹窗。
void showExamDetailModal(
  BuildContext context, {
  required LmsExam exam,
  VoidCallback? onLocateOnMap,
  DateTime Function()? now,
}) {
  final currentNow = now?.call() ?? DateTime.now();
  final place = placeForRoom(exam.room);
  final countdown = examCountdownOf(exam, now: currentNow);

  showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (modalContext) {
      final p = modalContext.palette;
      final role = modalContext.skin.roleOf(AppAccentRole.exam);
      final dotColor = switch (countdown.urgency) {
        ExamUrgency.ongoing || ExamUrgency.today => p.danger,
        ExamUrgency.tomorrow || ExamUrgency.soon => p.warning,
        ExamUrgency.finished => p.textMuted,
        _ => role?.fg ?? p.usstRed,
      };
      final (tagColor, tagBg) = switch (countdown.urgency) {
        ExamUrgency.ongoing || ExamUrgency.today => (p.danger, p.dangerBg),
        ExamUrgency.tomorrow ||
        ExamUrgency.soon => (p.warningText, p.warningBg),
        ExamUrgency.finished => (p.textSecondary, p.surfaceSubtle),
        ExamUrgency.pending => (p.warningText, p.warningBg),
        ExamUrgency.upcoming => (
          role?.fg ?? p.usstRedText,
          role?.bg ?? p.redTintBg,
        ),
      };

      final placeParts = <String>[
        if (exam.campus.isNotEmpty) exam.campus,
        if (exam.room.isNotEmpty) exam.room,
        if (exam.seatNumber.isNotEmpty) '${exam.seatNumber}号座',
      ];
      final locationText = placeParts.isEmpty ? '待定' : placeParts.join(' · ');
      final showReminder =
          !exam.timePending &&
          exam.hasClockTime &&
          !exam.isFinished(now: currentNow);

      return AppScrollList.children(
        shrinkWrap: true,
        padding: const EdgeInsets.only(
          left: AppSpace.xl,
          top: AppSpace.md,
          right: AppSpace.xl,
          bottom: AppSpace.xxl,
        ),
        children: <Widget>[
          SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: AppSpace.md,
                      height: AppSpace.md,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    Expanded(
                      child: Text(
                        exam.courseName,
                        style: TextStyle(
                          fontSize: AppType.title3,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    AppTag(countdown.label, color: tagColor, background: tagBg),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                if (exam.examName.isNotEmpty)
                  _buildDetailTile(
                    modalContext,
                    icon: PhosphorIconsRegular.exam,
                    title: '考试名称',
                    content: exam.examName,
                  ),
                _buildDetailTile(
                  modalContext,
                  icon: PhosphorIconsRegular.clock,
                  title: '考试时间',
                  content: exam.timePending ? '时间待公布' : exam.timeText,
                ),
                _buildDetailTile(
                  modalContext,
                  icon: PhosphorIconsRegular.mapPin,
                  title: '考场地点',
                  content: locationText,
                  subtitle: place != null ? '属于【${place.name}】' : null,
                ),
                if (exam.teacher.isNotEmpty)
                  _buildDetailTile(
                    modalContext,
                    icon: PhosphorIconsRegular.user,
                    title: '任课教师',
                    content: exam.teacher,
                  ),
                if (exam.examMode.isNotEmpty)
                  _buildDetailTile(
                    modalContext,
                    icon: PhosphorIconsRegular.clipboardText,
                    title: '考试方式',
                    content: exam.examMode,
                  ),
                if (showReminder) ...<Widget>[
                  const SizedBox(height: AppSpace.md),
                  DeadlineReminderCard(
                    reminderKey: ReminderService.examKey(exam),
                    title: '考前提醒我',
                    subtitle: '将在考前 1 天与考前 1 小时提醒',
                    enabledToast: '已开启考试提醒',
                    disabledToast: '已关闭考试提醒',
                    flat: true,
                    onSchedule: () =>
                        ReminderService.instance.scheduleExamOne(exam),
                  ),
                ],
                if (onLocateOnMap != null &&
                    (place != null || exam.room.isNotEmpty)) ...<Widget>[
                  const SizedBox(height: AppSpace.lg),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: p.usstRed,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              vertical: AppSpace.md,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(AppRadius.md),
                            ),
                          ),
                          onPressed: () {
                            Navigator.of(modalContext).pop();
                            onLocateOnMap();
                          },
                          icon: const Icon(
                            PhosphorIconsRegular.mapTrifold,
                            size: 18,
                          ),
                          label: const Text('在地图中定位考场'),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}

Widget _buildDetailTile(
  BuildContext context, {
  required IconData icon,
  required String title,
  required String content,
  String? subtitle,
}) {
  final p = context.palette;
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 18, color: p.textSecondary),
        const SizedBox(width: AppSpace.md),
        SizedBox(
          width: 72,
          child: Text(
            title,
            style: TextStyle(fontSize: AppType.subhead, color: p.textSecondary),
          ),
        ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                content,
                style: TextStyle(
                  fontSize: AppType.subhead,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: AppSpace.xxs),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: p.usstRedText,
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
