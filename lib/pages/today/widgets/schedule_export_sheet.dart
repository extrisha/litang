import 'dart:async';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/app_exception.dart';
import '../../../data/calendar/schedule_export.dart';
import '../../../data/ext/ext_models.dart';
import '../../../services/ext/ext_host.dart';
import '../../../services/schedule_export_service.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_segmented_control.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_tile.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/blocking_progress.dart';
import '../../ext/ext_view_page.dart';

/// 「今日」页右上角日程导出弹窗。
Future<void> showScheduleExportSheet(
  BuildContext context, {
  bool isViewingHistoryTerm = false,
  ScheduleExportService? service,
  List<ExtRecord>? syncExtensions,
}) {
  final targetService = service ?? ScheduleExportService.instance;
  final extRecords = syncExtensions ?? ExtHost.instance.scheduleSyncRecords();
  return showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => _ScheduleExportSheetBody(
      service: targetService,
      isViewingHistoryTerm: isViewingHistoryTerm,
      syncExtensions: extRecords,
    ),
  );
}

class _ScheduleExportSheetBody extends StatefulWidget {
  const _ScheduleExportSheetBody({
    required this.service,
    required this.isViewingHistoryTerm,
    required this.syncExtensions,
  });

  final ScheduleExportService service;
  final bool isViewingHistoryTerm;
  final List<ExtRecord> syncExtensions;

  @override
  State<_ScheduleExportSheetBody> createState() =>
      _ScheduleExportSheetBodyState();
}

class _ScheduleExportSheetBodyState extends State<_ScheduleExportSheetBody> {
  ScheduleExportGroup _selectedGroup = ScheduleExportGroup.academic;
  ScheduleExportBundle? _bundle;
  String? _loadError;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSummary());
  }

  Future<void> _loadSummary() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await widget.service.reloadPrefs();
      final snapshot = await widget.service.collectCurrentTerm();
      if (!mounted) return;
      setState(() {
        _bundle = snapshot.bundle;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError = e is AppException ? e.message : '读取当前学期日程失败，请重试';
        _loading = false;
      });
    }
  }

  Future<void> _refreshBundleSilently() async {
    try {
      final snapshot = await widget.service.collectCurrentTerm();
      if (!mounted) return;
      setState(() {
        _bundle = snapshot.bundle;
        _loadError = null;
      });
    } catch (_) {
      // 仅刷新内存提醒快照，失败时保持原摘要不变
    }
  }

  Future<ScheduleExportBundle?> _ensureBundle() async {
    if (_bundle != null) return _bundle;
    try {
      final snapshot = await widget.service.collectCurrentTerm();
      if (mounted) {
        setState(() {
          _bundle = snapshot.bundle;
          _loadError = null;
        });
      }
      return snapshot.bundle;
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          e is AppException ? e.message : '读取当前学期日程失败，请重试',
        );
      }
      return null;
    }
  }

  Future<bool> _ensureCalendarPermission() async {
    final current = await widget.service.checkCalendarPermission();
    if (current.granted) return true;
    final req = await widget.service.requestCalendarPermission();
    if (req.granted) return true;
    if (!mounted) return false;
    if (req.permanentlyDenied) {
      await showAppDialog<void>(
        context: context,
        builder: (dialogContext) => const AppAlertDialog<void>(
          title: '需要系统日历权限',
          message: '系统日历读写权限已被拒绝，请前往系统设置 → 应用管理 → 理堂 中开启日历权限后再试。',
          actions: <AppAlertAction<void>>[
            AppAlertAction<void>(label: '知道了', isCancel: true),
          ],
        ),
      );
    } else {
      AppToast.show(context, '未授予系统日历权限，无法写入日程');
    }
    return false;
  }

  Future<DeviceCalendarAccount?> _pickTargetCalendar(
    ScheduleExportGroup group,
  ) async {
    final calendars =
        await runWithBlockingProgress<List<DeviceCalendarAccount>>(
          context,
          '正在读取系统日历…',
          () => widget.service.listWritableCalendars(),
        );
    if (!mounted) return null;
    final hasLocalLitang = calendars.any((c) => c.isLitangLocal);

    return showAppSheet<DeviceCalendarAccount>(
      context: context,
      isScrollControlled: true,
      builder: (pickerContext) {
        final p = pickerContext.palette;
        return AppScrollList.children(
          shrinkWrap: true,
          padding: const EdgeInsets.only(
            left: AppSpace.xl,
            right: AppSpace.xl,
            top: AppSpace.md,
            bottom: AppSpace.xxl,
          ),
          children: <Widget>[
            SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '选择「${group.label}」目标日历',
                    style: TextStyle(
                      fontSize: AppType.title3,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      height: AppType.lineSnug,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '「课表与考试」和「作业 DDL」可绑定不同 Google 子日历，也可共用同一个日历（同步与清理均按分类隔离）。',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.lg),
                  AppListGroup(
                    flat: true,
                    children: <Widget>[
                      for (final cal in calendars)
                        AppTile(
                          leading: AppIconBadge(
                            icon: cal.isLitangLocal
                                ? PhosphorIconsRegular.graduationCap
                                : (cal.isGoogle
                                      ? PhosphorIconsRegular.cloudArrowUp
                                      : PhosphorIconsRegular.calendarBlank),
                            tone: cal.isLitangLocal
                                ? AppIconTone.brand
                                : (cal.isGoogle
                                      ? AppIconTone.info
                                      : AppIconTone.neutral),
                          ),
                          title: cal.displayName,
                          subtitle: cal.subtitle,
                          trailing: Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                            color: p.textMuted,
                          ),
                          onTap: () => Navigator.of(pickerContext).pop(cal),
                        ),
                      if (!hasLocalLitang)
                        AppTile(
                          leading: const AppIconBadge(
                            icon: PhosphorIconsRegular.plusCircle,
                            tone: AppIconTone.brand,
                          ),
                          title: '新建「理堂日程」本地日历',
                          subtitle: '独立存放理堂日程，方便单独隐藏或清理',
                          onTap: () async {
                            try {
                              final created = await widget.service
                                  .createLocalLitangCalendar();
                              if (pickerContext.mounted) {
                                Navigator.of(pickerContext).pop(created);
                              }
                            } catch (e) {
                              if (pickerContext.mounted) {
                                AppToast.show(
                                  pickerContext,
                                  e is AppException ? e.message : '创建本地日历失败',
                                );
                              }
                            }
                          },
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _exportToSystemCalendar({bool forcePickCalendar = false}) async {
    if (_busy) return;
    final group = _selectedGroup;
    final bundle = await _ensureBundle();
    if (bundle == null || !mounted) return;
    final groupBundle = bundle.forGroup(group);
    final currentGroupPrefs = widget.service.prefs.value.group(group);
    if (groupBundle.isEmpty && !currentGroupPrefs.hasSyncedHistory) {
      AppToast.show(
        context,
        group == ScheduleExportGroup.academic
            ? '当前学期暂无可同步的课程或考试'
            : '当前暂无未完成的作业 DDL',
      );
      return;
    }

    setState(() => _busy = true);
    try {
      if (!await _ensureCalendarPermission()) return;
      if (!mounted) return;

      int? targetId = currentGroupPrefs.calendarId;
      String targetName = currentGroupPrefs.calendarName;

      if (forcePickCalendar || !currentGroupPrefs.hasCalendar) {
        final picked = await _pickTargetCalendar(group);
        if (picked == null || !mounted) return;
        targetId = picked.id;
        targetName = picked.displayName;
        await widget.service.selectTargetCalendar(group, picked);
      }

      if (targetId == null || !mounted) return;
      final syncResult = await runWithBlockingProgress<CalendarSyncResult>(
        context,
        '正在同步${group.label}至系统日历…',
        () => widget.service.syncToSystemCalendar(
          bundle,
          group: group,
          calendarId: targetId!,
          calendarName: targetName,
          restoreMissing: true,
        ),
      );
      if (!mounted) return;
      AppToast.show(context, syncResult.summaryText);
    } catch (e) {
      if (mounted) {
        AppToast.show(context, e is AppException ? e.message : '同步至系统日历失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAutoSync(bool enabled) async {
    if (_busy) return;
    final group = _selectedGroup;
    if (enabled && !await _ensureCalendarPermission()) return;
    await widget.service.setAutoSyncEnabled(group, enabled);
    if (!mounted) return;
    AppToast.show(
      context,
      enabled ? '已开启「${group.label}」自动静默同步' : '已关闭「${group.label}」自动静默同步',
    );
  }

  Future<void> _pickReminderConfig(ExportEventKind kind) async {
    if (_busy) return;
    final presets = switch (kind) {
      ExportEventKind.course => ScheduleReminderPrefs.coursePresets,
      ExportEventKind.exam => ScheduleReminderPrefs.examPresets,
      ExportEventKind.deadline => ScheduleReminderPrefs.deadlinePresets,
    };
    final title = switch (kind) {
      ExportEventKind.course => '课程默认提醒',
      ExportEventKind.exam => '考试默认提醒',
      ExportEventKind.deadline => '作业 DDL 默认提醒',
    };

    var current = widget.service.prefs.value.reminders.configFor(kind);
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (pickerContext) {
        final p = pickerContext.palette;
        return StatefulBuilder(
          builder: (context, setModalState) {
            Future<void> apply(EventReminderConfig next) async {
              setModalState(() => current = next);
              await widget.service.setReminderConfig(kind, next);
              unawaited(_refreshBundleSilently());
            }

            final useDefault = current.isCalendarDefault;
            final selectedSet = current.effectiveMinutes.toSet();

            return AppScrollList.children(
              shrinkWrap: true,
              padding: const EdgeInsets.only(
                left: AppSpace.xl,
                right: AppSpace.xl,
                top: AppSpace.md,
                bottom: AppSpace.xxl,
              ),
              children: <Widget>[
                SafeArea(
                  top: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: AppType.title3,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        '默认仅对后续新建日程生效，不会覆盖你在 Google 日历或 Gemini 中已修改过的提醒。',
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                      const SizedBox(height: AppSpace.lg),
                      Wrap(
                        spacing: AppSpace.sm,
                        runSpacing: AppSpace.sm,
                        children: <Widget>[
                          AppChoiceChip(
                            label: '跟随日历默认',
                            icon: PhosphorIconsRegular.bell,
                            tone: AppChoiceTone.success,
                            dense: true,
                            selected: useDefault,
                            onTap: () => apply(
                              const EventReminderConfig(
                                useCalendarDefault: true,
                              ),
                            ),
                          ),
                          for (final mins in presets)
                            AppChoiceChip(
                              label: formatReminderMinutes(mins),
                              dense: true,
                              selected:
                                  !useDefault && selectedSet.contains(mins),
                              onTap: () {
                                final nextSet = <int>{...selectedSet};
                                if (useDefault) {
                                  nextSet
                                    ..clear()
                                    ..add(mins);
                                } else if (!nextSet.add(mins)) {
                                  nextSet.remove(mins);
                                }
                                if (nextSet.isEmpty) {
                                  apply(
                                    const EventReminderConfig(
                                      useCalendarDefault: true,
                                    ),
                                  );
                                } else {
                                  final sorted = nextSet.toList()..sort();
                                  apply(
                                    EventReminderConfig(
                                      useCalendarDefault: false,
                                      minutes: sorted,
                                    ),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _applyRemindersToSyncedEvents() async {
    if (_busy) return;
    final group = _selectedGroup;
    final groupPrefs = widget.service.prefs.value.group(group);
    if (!groupPrefs.hasCalendar) return;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AppAlertDialog<bool>(
        title: '应用提醒到已同步${group.label}？',
        message:
            '会把「${groupPrefs.calendarName.isEmpty ? '目标日历' : groupPrefs.calendarName}」中已同步的${group.label}提醒全部更新为当前默认设置，并覆盖你在外部改过的该类提醒。',
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false, isCancel: true),
          AppAlertAction<bool>(label: '确认应用', result: true),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      if (!await _ensureCalendarPermission() || !mounted) return;
      final snapshot = await widget.service.collectCurrentTerm();
      if (!mounted) return;
      setState(() => _bundle = snapshot.bundle);
      final updated = await runWithBlockingProgress<int>(
        context,
        '正在更新已同步事件提醒…',
        () => widget.service.applyRemindersToSystemCalendar(
          snapshot.bundle,
          group: group,
        ),
      );
      if (!mounted) return;
      AppToast.show(
        context,
        updated > 0
            ? '已更新 $updated 条${group.label}的提醒设置'
            : '未在目标日历中找到已同步的${group.label}',
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          e is AppException ? e.message : '更新已同步事件提醒失败，请重试',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _clearSystemCalendar() async {
    if (_busy) return;
    final group = _selectedGroup;
    final groupPrefs = widget.service.prefs.value.group(group);
    final targetId = groupPrefs.calendarId;
    if (targetId == null) return;
    final otherLabel = group == ScheduleExportGroup.academic
        ? ScheduleExportGroup.deadline.label
        : ScheduleExportGroup.academic.label;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AppAlertDialog<bool>(
        title: '清除已导入${group.label}？',
        message:
            '仅会删除「${groupPrefs.calendarName.isEmpty ? '目标日历' : groupPrefs.calendarName}」中由理堂导入的${group.label}，不会影响你的$otherLabel与个人日程。',
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false, isCancel: true),
          AppAlertAction<bool>(label: '清除', result: true, destructive: true),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _busy = true);
    try {
      if (!await _ensureCalendarPermission() || !mounted) return;
      final deleted = await runWithBlockingProgress<int>(
        context,
        '正在清除已导入${group.label}…',
        () => widget.service.clearSyncedEvents(
          group: group,
          calendarId: targetId,
        ),
      );
      if (!mounted) return;
      AppToast.show(
        context,
        deleted > 0
            ? '已清除 $deleted 条理堂导入的${group.label}'
            : '目标日历中没有理堂导入的${group.label}',
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, e is AppException ? e.message : '清除已导入日程失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportIcs({ScheduleExportGroup? group}) async {
    if (_busy) return;
    final bundle = await _ensureBundle();
    if (bundle == null || !mounted) return;
    final targetBundle = group == null ? bundle : bundle.forGroup(group);
    if (targetBundle.isEmpty) {
      final msg = switch (group) {
        ScheduleExportGroup.academic => '当前学期暂无可导出的课程或考试',
        ScheduleExportGroup.deadline => '当前暂无未完成的作业 DDL',
        null => '当前学期暂无可导出的课程、考试或待办',
      };
      AppToast.show(context, msg);
      return;
    }

    setState(() => _busy = true);
    try {
      final result = await runWithBlockingProgress<IcsExportResult>(
        context,
        '正在生成 .ics 日历文件…',
        () => widget.service.exportIcs(bundle, group: group),
      );
      if (!mounted || result.cancelled) return;

      if (widget.service.supportsSystemCalendar) {
        final openNow = await showAppDialog<bool>(
          context: context,
          builder: (dialogContext) => AppAlertDialog<bool>(
            title: '已生成 .ics 日历文件',
            message: result.exportedToDownloads
                ? '已保存至系统下载目录「Download/理堂/${result.fileName}」，可直接用日历应用（如 Google 日历）打开导入。'
                : '日历文件已就绪，可直接用系统日历应用打开导入。',
            actions: const <AppAlertAction<bool>>[
              AppAlertAction<bool>(label: '完成', result: false, isCancel: true),
              AppAlertAction<bool>(label: '用日历打开', result: true),
            ],
          ),
        );
        if (openNow == true && mounted) {
          final openResult = await widget.service.openIcsFile(result.filePath);
          if (openResult.type != ResultType.done && mounted) {
            AppToast.show(context, '未找到可打开 .ics 文件的日历应用，文件已保存在下载目录');
          }
        }
      } else {
        AppToast.show(context, '已保存 ${result.fileName}');
      }
    } catch (e) {
      if (mounted) {
        AppToast.show(
          context,
          e is AppException ? e.message : '导出 .ics 文件失败，请重试',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _formatLastSync(DateTime dt) {
    String two(int n) => n < 10 ? '0$n' : '$n';
    return '${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final systemCalSupported = widget.service.supportsSystemCalendar;

    return ValueListenableBuilder<ScheduleSyncPrefs>(
      valueListenable: widget.service.prefs,
      builder: (context, syncPrefs, _) {
        final group = _selectedGroup;
        final groupPrefs = syncPrefs.group(group);
        final reminders = syncPrefs.reminders;

        final String systemCalSubtitle;
        if (!systemCalSupported) {
          systemCalSubtitle = '桌面端暂不支持直写系统日历，请导出 .ics 文件导入';
        } else if (groupPrefs.hasCalendar) {
          final calName = groupPrefs.calendarName.isEmpty
              ? '已选日历'
              : groupPrefs.calendarName;
          final lastText = groupPrefs.lastSyncedAt == null
              ? '点击立即同步'
              : '上次同步 ${_formatLastSync(groupPrefs.lastSyncedAt!)}';
          systemCalSubtitle = '目标：$calName · $lastText';
        } else {
          systemCalSubtitle = '写入本机或 Google 账号日历，支持增量同步与外部修改保护';
        }

        final autoSyncSubtitle = group == ScheduleExportGroup.academic
            ? '课表或考试变动时增量对齐，不覆盖你在外部改过的提醒与手动删除'
            : '作业刷新后自动增量同步，已提交或已截止项自动移除';

        return AppScrollList.children(
          shrinkWrap: true,
          padding: const EdgeInsets.only(
            left: AppSpace.xl,
            right: AppSpace.xl,
            top: AppSpace.md,
            bottom: AppSpace.xxl,
          ),
          children: <Widget>[
            SafeArea(
              top: false,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '导出日程',
                    style: TextStyle(
                      fontSize: AppType.title3,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      height: AppType.lineSnug,
                    ),
                  ),
                  const SizedBox(height: AppSpace.md),
                  AppSegmentedControl<ScheduleExportGroup>(
                    expanded: true,
                    selected: group,
                    segments:
                        const <({ScheduleExportGroup value, String label})>[
                          (value: ScheduleExportGroup.academic, label: '课表与考试'),
                          (
                            value: ScheduleExportGroup.deadline,
                            label: '作业 DDL',
                          ),
                        ],
                    onChanged: (next) {
                      setState(() => _selectedGroup = next);
                    },
                  ),
                  const SizedBox(height: AppSpace.sm),
                  if (_loading)
                    Row(
                      children: <Widget>[
                        const AppSpinner.tiny(),
                        const SizedBox(width: AppSpace.sm),
                        Text(
                          '正在汇总当前学期课程、考试与作业 DDL…',
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    )
                  else if (_loadError != null)
                    AppNoticeBlock(
                      tone: AppNoticeTone.danger,
                      dense: true,
                      message: _loadError,
                      action: TextButton(
                        onPressed: _loadSummary,
                        child: const Text('重试'),
                      ),
                    )
                  else if (_bundle != null)
                    Text(
                      '${_bundle!.termLabel} · ${_bundle!.summaryLabelFor(group)}',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textSecondary,
                      ),
                    ),
                  if (widget.isViewingHistoryTerm) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    const AppNoticeBlock(
                      tone: AppNoticeTone.info,
                      dense: true,
                      message: '正在浏览历史学期，导出将统一包含当前学期的课程表、教务考试与未完成作业 DDL。',
                    ),
                  ],
                  const SizedBox(height: AppSpace.lg),
                  AppListGroup(
                    flat: true,
                    children: <Widget>[
                      AppTile(
                        leading: const AppIconBadge(
                          icon: PhosphorIconsRegular.calendarDots,
                          tone: AppIconTone.brand,
                        ),
                        title: '导出到系统日历',
                        subtitle: systemCalSubtitle,
                        busy: _busy,
                        trailing: systemCalSupported
                            ? Icon(
                                PhosphorIconsRegular.caretRight,
                                size: 18,
                                color: p.textMuted,
                              )
                            : null,
                        onTap: systemCalSupported
                            ? () => _exportToSystemCalendar()
                            : null,
                      ),
                      if (systemCalSupported && groupPrefs.hasCalendar)
                        AppTile(
                          leading: const AppIconBadge(
                            icon: PhosphorIconsRegular.arrowsClockwise,
                            tone: AppIconTone.success,
                          ),
                          title: '数据更新时静默同步',
                          subtitle: autoSyncSubtitle,
                          trailing: Switch(
                            value: groupPrefs.autoSyncEnabled,
                            onChanged: _busy ? null : _toggleAutoSync,
                          ),
                          onTap: _busy
                              ? null
                              : () => _toggleAutoSync(
                                  !groupPrefs.autoSyncEnabled,
                                ),
                        ),
                      AppTile(
                        leading: const AppIconBadge(
                          icon: PhosphorIconsRegular.downloadSimple,
                          tone: AppIconTone.info,
                        ),
                        title: '导出${group.label} .ics',
                        subtitle: '生成标准 .ics 文件，仅包含当前分类日程',
                        busy: _busy,
                        trailing: Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 18,
                          color: p.textMuted,
                        ),
                        onTap: () => _exportIcs(group: group),
                      ),
                      AppTile(
                        icon: PhosphorIconsRegular.fileArchive,
                        title: '导出全部日程 .ics',
                        subtitle: '打包当前学期课程表、考试与未完成作业 DDL',
                        busy: _busy,
                        trailing: Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 18,
                          color: p.textMuted,
                        ),
                        onTap: () => _exportIcs(),
                      ),
                    ],
                  ),
                  const AppGroupHeader('默认提醒'),
                  AppListGroup(
                    flat: true,
                    children: <Widget>[
                      if (group == ScheduleExportGroup.academic) ...<Widget>[
                        AppTile(
                          icon: PhosphorIconsRegular.bellRinging,
                          title: '课程默认提醒',
                          subtitle:
                              '${reminders.course.summaryLabel}（仅对新建事件生效）',
                          trailing: Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                            color: p.textMuted,
                          ),
                          onTap: _busy
                              ? null
                              : () =>
                                    _pickReminderConfig(ExportEventKind.course),
                        ),
                        AppTile(
                          icon: PhosphorIconsRegular.exam,
                          title: '考试默认提醒',
                          subtitle: '${reminders.exam.summaryLabel}（仅对新建事件生效）',
                          trailing: Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                            color: p.textMuted,
                          ),
                          onTap: _busy
                              ? null
                              : () => _pickReminderConfig(ExportEventKind.exam),
                        ),
                      ] else
                        AppTile(
                          icon: PhosphorIconsRegular.bellRinging,
                          title: '作业 DDL 默认提醒',
                          subtitle:
                              '${reminders.deadline.summaryLabel}（仅对新建事件生效）',
                          trailing: Icon(
                            PhosphorIconsRegular.caretRight,
                            size: 18,
                            color: p.textMuted,
                          ),
                          onTap: _busy
                              ? null
                              : () => _pickReminderConfig(
                                  ExportEventKind.deadline,
                                ),
                        ),
                      if (systemCalSupported && groupPrefs.hasCalendar)
                        AppTile(
                          icon: PhosphorIconsRegular.arrowsClockwise,
                          title: '将提醒设置应用到已同步事件',
                          subtitle: '批量刷新目标日历中已导入的${group.label}提醒',
                          onTap: _busy ? null : _applyRemindersToSyncedEvents,
                        ),
                    ],
                  ),
                  if (systemCalSupported && groupPrefs.hasCalendar) ...<Widget>[
                    const AppGroupHeader('系统日历管理'),
                    AppListGroup(
                      flat: true,
                      children: <Widget>[
                        AppTile(
                          icon: PhosphorIconsRegular.arrowsLeftRight,
                          title: '更换目标日历',
                          subtitle: groupPrefs.calendarName.isEmpty
                              ? '重新选择系统或 Google 账号日历'
                              : '当前：${groupPrefs.calendarName}',
                          onTap: _busy
                              ? null
                              : () => _exportToSystemCalendar(
                                  forcePickCalendar: true,
                                ),
                        ),
                        AppTile(
                          icon: PhosphorIconsRegular.trash,
                          title: '清除已导入${group.label}',
                          subtitle: '仅移除本分类理堂写入的事件，不影响另一分类与个人日程',
                          destructive: true,
                          onTap: _busy ? null : _clearSystemCalendar,
                        ),
                      ],
                    ),
                  ],
                  if (widget.syncExtensions.isNotEmpty) ...<Widget>[
                    const AppGroupHeader('日历同步扩展'),
                    AppListGroup(
                      flat: true,
                      children: <Widget>[
                        for (final record in widget.syncExtensions)
                          AppTile(
                            leading: const AppIconBadge(
                              icon: PhosphorIconsRegular.puzzlePiece,
                              tone: AppIconTone.info,
                            ),
                            title: record.package.name,
                            subtitle: record.package.description.isEmpty
                                ? '通过扩展同步当前学期日程'
                                : record.package.description,
                            trailing: Icon(
                              PhosphorIconsRegular.caretRight,
                              size: 18,
                              color: p.textMuted,
                            ),
                            onTap: () {
                              final nav = Navigator.of(context);
                              nav.pop();
                              unawaited(
                                nav.push(
                                  appRoute<void>(
                                    (_) => ExtViewPage(pluginId: record.id),
                                  ),
                                ),
                              );
                            },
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
}
