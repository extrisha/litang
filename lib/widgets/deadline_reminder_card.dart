import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/request_guard.dart';
import '../services/reminder_service.dart';
import 'app_surfaces.dart';
import 'app_toast.dart';

/// 作业/考试详情共用的提醒开关卡片（一网畅学 / 学习通 / 教务考试共用）。
///
/// 加载中（`_on == null`）时开关保持关闭且禁用，避免未读出真实状态前误显示为「已开启」。
class DeadlineReminderCard extends StatefulWidget {
  const DeadlineReminderCard({
    super.key,
    required this.reminderKey,
    required this.subtitle,
    required this.onSchedule,
    this.title = '截止前提醒我',
    this.enabledToast = '已开启截止提醒',
    this.disabledToast = '已关闭截止提醒',
    this.bordered = false,
    this.flat = false,
    this.loadEnabled,
    this.saveEnabled,
  });

  final String reminderKey;
  final String subtitle;
  final Future<void> Function() onSchedule;
  final String title;
  final String enabledToast;
  final String disabledToast;
  final bool bordered;
  final bool flat;
  final Future<bool> Function(String key)? loadEnabled;
  final Future<void> Function(String key, bool value)? saveEnabled;

  @override
  State<DeadlineReminderCard> createState() => _DeadlineReminderCardState();
}

class _DeadlineReminderCardState extends State<DeadlineReminderCard> {
  final RequestGuard _toggleGuard = RequestGuard();
  bool? _on;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant DeadlineReminderCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reminderKey != widget.reminderKey) {
      _toggleGuard.invalidate();
      setState(() => _on = null);
      _load();
    }
  }

  @override
  void dispose() {
    _toggleGuard.invalidate();
    super.dispose();
  }

  Future<void> _load() async {
    final key = widget.reminderKey;
    final loader =
        widget.loadEnabled ?? ReminderService.instance.isReminderEnabled;
    final on = await loader(key);
    if (!mounted || widget.reminderKey != key) return;
    setState(() => _on = on);
  }

  Future<void> _toggle(bool value) async {
    final token = _toggleGuard.begin();
    final previous = _on;
    setState(() => _on = value);
    try {
      final saver =
          widget.saveEnabled ?? ReminderService.instance.setReminderEnabled;
      await saver(widget.reminderKey, value);
      if (!mounted || !_toggleGuard.isCurrent(token)) return;
      if (value) {
        await widget.onSchedule();
      }
    } catch (e) {
      debugPrint('[reminder] 提醒设置失败: $e');
      if (!mounted || !_toggleGuard.isCurrent(token)) return;
      setState(() => _on = previous ?? !value);
      AppToast.show(context, '提醒设置失败，请检查通知权限后重试');
      return;
    }
    if (!mounted || !_toggleGuard.isCurrent(token)) return;
    AppToast.show(context, value ? widget.enabledToast : widget.disabledToast);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final on = _on;
    final tile = SwitchListTile.adaptive(
      value: on ?? false,
      onChanged: on == null ? null : _toggle,
      contentPadding: widget.flat ? EdgeInsets.zero : null,
      shape: widget.flat
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadius.card),
            ),
      title: Text(
        widget.title,
        style: const TextStyle(fontSize: AppType.subhead),
      ),
      subtitle: Text(
        widget.subtitle,
        style: TextStyle(fontSize: AppType.caption2, color: p.textSecondary),
      ),
    );
    if (widget.flat) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[const AppInsetDivider(indent: 0), tile],
      );
    }
    return AppCard(
      bordered: widget.bordered,
      // SwitchListTile 自带行内边距，卡片再给 16 会双重内缩
      padding: EdgeInsets.zero,
      child: tile,
    );
  }
}
