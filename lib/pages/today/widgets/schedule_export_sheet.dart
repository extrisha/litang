import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:open_filex/open_filex.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/app_exception.dart';
import '../../../data/calendar/schedule_export.dart';
import '../../../data/ext/ext_models.dart';
import '../../../services/ext/ext_host.dart';
import '../../../services/schedule_export_service.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_scroll_list.dart';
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

  Future<DeviceCalendarAccount?> _pickTargetCalendar() async {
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
                    '选择目标系统日历',
                    style: TextStyle(
                      fontSize: AppType.title3,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      height: AppType.lineSnug,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '选择已登录的 Google 账号日历可自动同步到 Google 日历；也可新建独立的本地「理堂日程」避免混排。',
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
                          subtitle: '独立存放课表、考试与作业 DDL，方便单独隐藏或清理',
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
    final bundle = await _ensureBundle();
    if (bundle == null || !mounted) return;
    if (bundle.isEmpty) {
      AppToast.show(context, '当前学期暂无可导出的课程、考试或待办');
      return;
    }

    setState(() => _busy = true);
    try {
      if (!await _ensureCalendarPermission()) return;
      if (!mounted) return;

      final currentPrefs = widget.service.prefs.value;
      int? targetId = currentPrefs.calendarId;
      String targetName = currentPrefs.calendarName;

      if (forcePickCalendar || !currentPrefs.hasCalendar) {
        final picked = await _pickTargetCalendar();
        if (picked == null || !mounted) return;
        targetId = picked.id;
        targetName = picked.displayName;
        await widget.service.selectTargetCalendar(picked);
      }

      if (targetId == null || !mounted) return;
      final syncResult = await runWithBlockingProgress<CalendarSyncResult>(
        context,
        '正在同步至系统日历…',
        () => widget.service.syncToSystemCalendar(
          bundle,
          calendarId: targetId!,
          calendarName: targetName,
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
    if (enabled && !await _ensureCalendarPermission()) return;
    await widget.service.setAutoSyncEnabled(enabled);
    if (!mounted) return;
    AppToast.show(context, enabled ? '已开启自动静默同步，后续日程更新会自动对齐' : '已关闭自动静默同步');
  }

  Future<void> _clearSystemCalendar() async {
    if (_busy) return;
    final currentPrefs = widget.service.prefs.value;
    final targetId = currentPrefs.calendarId;
    if (targetId == null) return;

    final confirmed = await showAppDialog<bool>(
      context: context,
      builder: (dialogContext) => AppAlertDialog<bool>(
        title: '清除已导入日程？',
        message:
            '仅会删除「${currentPrefs.calendarName.isEmpty ? '目标日历' : currentPrefs.calendarName}」中由理堂导入的日程，不会影响你的其他个人日程。',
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
        '正在清除已导入日程…',
        () => widget.service.clearSyncedEvents(calendarId: targetId),
      );
      if (!mounted) return;
      AppToast.show(
        context,
        deleted > 0 ? '已清除 $deleted 条理堂导入日程' : '目标日历中没有理堂导入的日程',
      );
    } catch (e) {
      if (mounted) {
        AppToast.show(context, e is AppException ? e.message : '清除已导入日程失败，请重试');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exportIcs() async {
    if (_busy) return;
    final bundle = await _ensureBundle();
    if (bundle == null || !mounted) return;
    if (bundle.isEmpty) {
      AppToast.show(context, '当前学期暂无可导出的课程、考试或待办');
      return;
    }

    setState(() => _busy = true);
    try {
      final result = await runWithBlockingProgress<IcsExportResult>(
        context,
        '正在生成 .ics 日历文件…',
        () => widget.service.exportIcs(bundle),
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
        final String systemCalSubtitle;
        if (!systemCalSupported) {
          systemCalSubtitle = '桌面端暂不支持直写系统日历，请导出 .ics 文件导入';
        } else if (syncPrefs.hasCalendar) {
          final calName = syncPrefs.calendarName.isEmpty
              ? '已选日历'
              : syncPrefs.calendarName;
          final lastText = syncPrefs.lastSyncedAt == null
              ? '点击立即同步'
              : '上次同步 ${_formatLastSync(syncPrefs.lastSyncedAt!)}';
          systemCalSubtitle = '目标：$calName · $lastText';
        } else {
          systemCalSubtitle = '写入本机或 Google 账号日历，支持幂等覆盖更新';
        }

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
                  const SizedBox(height: AppSpace.xs),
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
                      '${_bundle!.termLabel} · ${_bundle!.summaryLabel}',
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
                      if (systemCalSupported && syncPrefs.hasCalendar)
                        AppTile(
                          leading: const AppIconBadge(
                            icon: PhosphorIconsRegular.arrowsClockwise,
                            tone: AppIconTone.success,
                          ),
                          title: '数据更新时静默同步',
                          subtitle: '课表、考试或作业刷新后自动增量更新到已选日历',
                          trailing: Switch(
                            value: syncPrefs.autoSyncEnabled,
                            onChanged: _busy ? null : _toggleAutoSync,
                          ),
                          onTap: _busy
                              ? null
                              : () =>
                                    _toggleAutoSync(!syncPrefs.autoSyncEnabled),
                        ),
                      AppTile(
                        leading: const AppIconBadge(
                          icon: PhosphorIconsRegular.downloadSimple,
                          tone: AppIconTone.info,
                        ),
                        title: '导出 .ics 日历文件',
                        subtitle: '生成标准 .ics 文件，支持导入 Google 日历或其他日历',
                        busy: _busy,
                        trailing: Icon(
                          PhosphorIconsRegular.caretRight,
                          size: 18,
                          color: p.textMuted,
                        ),
                        onTap: _exportIcs,
                      ),
                    ],
                  ),
                  if (systemCalSupported && syncPrefs.hasCalendar) ...<Widget>[
                    const AppGroupHeader('系统日历管理'),
                    AppListGroup(
                      flat: true,
                      children: <Widget>[
                        AppTile(
                          icon: PhosphorIconsRegular.arrowsLeftRight,
                          title: '更换目标日历',
                          subtitle: syncPrefs.calendarName.isEmpty
                              ? '重新选择系统或 Google 账号日历'
                              : '当前：${syncPrefs.calendarName}',
                          onTap: _busy
                              ? null
                              : () => _exportToSystemCalendar(
                                  forcePickCalendar: true,
                                ),
                        ),
                        AppTile(
                          icon: PhosphorIconsRegular.trash,
                          title: '清除已导入日程',
                          subtitle: '仅移除理堂写入的事件，不影响其他日程',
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
