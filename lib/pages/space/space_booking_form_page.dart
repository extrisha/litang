import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_tokens.dart';
import '../../data/date_format.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../data/jwc/space_booking_rules.dart';
import '../../widgets/app_notice.dart';
import '../../widgets/app_spinner.dart';
import '../../widgets/app_surfaces.dart';
import '../../widgets/app_scroll_list.dart';

/// 一次预约过程中要保留的一切：跨「时段表 ↔ 表单页」来回都不丢。
///
/// 之前表单是 `showAppSheet`，每关闭一次就是新的 State——用户为了改时段关掉
/// 表单，回来时手机号、备注、同行成员全没了。
class SpaceBookingDraft {
  SpaceBookingDraft({String mobile = ''})
    : mobileCtrl = TextEditingController(text: mobile),
      memberInputCtrl = TextEditingController(),
      remarkCtrl = TextEditingController();

  /// 用途在时段表上方就选好了（它决定可选时长），表单默认沿用它
  SpacePurpose? purpose;

  final TextEditingController memberInputCtrl;
  final TextEditingController mobileCtrl;
  final TextEditingController remarkCtrl;

  final List<String> memberIds = <String>[];
  final Map<String, String> memberNames = <String, String>{};

  void dispose() {
    memberInputCtrl.dispose();
    mobileCtrl.dispose();
    remarkCtrl.dispose();
  }
}

/// 表单页的返回值。
sealed class SpaceBookingResult {
  const SpaceBookingResult();
}

/// 提交成功（含「结果未确认」——超时但服务端可能已接单）
class SpaceBookingSuccess extends SpaceBookingResult {
  const SpaceBookingSuccess({
    required this.startLabel,
    required this.endLabel,
    this.unconfirmed = false,
  });

  final String startLabel;
  final String endLabel;
  final bool unconfirmed;
}

/// 用户想去官方网页端（要上传证明 / 原生接口不支持）
class SpaceBookingWebFallback extends SpaceBookingResult {
  const SpaceBookingWebFallback();
}

/// 预约表单（独立页面，不再用底部抽屉）。
///
/// 设计要点：
///   * 顶部是一张只读摘要卡（房间 / 日期 / 时段 / 用途），「修改」直接返回
///     时段表，选择与已填内容都还在（草稿由房间详情页持有）；
///   * 校验失败的错误显示在**底部按钮上方**，不会被滚动藏掉；
///   * 主按钮只有一个语义：提交。
class SpaceBookingFormPage extends StatefulWidget {
  const SpaceBookingFormPage({
    super.key,
    required this.room,
    required this.date,
    required this.selection,
    required this.purposes,
    required this.draft,
    required this.bookedSegments,
    required this.timeSlices,
    required this.api,
  });

  final SpaceRoom room;
  final DateTime date;
  final SpaceSlotSelection selection;
  final List<SpacePurpose> purposes;
  final SpaceBookingDraft draft;
  final List<SpaceBookedSegment> bookedSegments;
  final List<SpaceTimeSlice> timeSlices;
  final SpaceBookingApi api;

  @override
  State<SpaceBookingFormPage> createState() => _SpaceBookingFormPageState();
}

class _SpaceBookingFormPageState extends State<SpaceBookingFormPage> {
  bool _submitting = false;
  String? _error;

  SpaceBookingDraft get _draft => widget.draft;

  /// 用途允许的最长小时数；null = 不限
  int? get _purposeMaxHours {
    final maxTime = _draft.purpose?.maxTime;
    if (maxTime == null || maxTime <= 0) return null;
    return SpaceBookingRules.maxHoursFromMinutes(maxTime);
  }

  bool get _exceedsPurposeMax {
    final maxHours = _purposeMaxHours;
    return maxHours != null && widget.selection.durationHours > maxHours;
  }

  /// 占用既可能来自 `bookedSegments`，也可能来自 `timeSlices`，两个都要查
  bool get _hasConflict {
    final start = widget.selection.startLabel;
    final end = widget.selection.endLabel;
    for (final segment in widget.bookedSegments) {
      if (start.compareTo(segment.endTime) < 0 &&
          end.compareTo(segment.startTime) > 0) {
        return true;
      }
    }
    for (final slice in widget.timeSlices) {
      if (!slice.isOccupied) continue;
      if (start.compareTo(slice.endTime) < 0 &&
          end.compareTo(slice.startTime) > 0) {
        return true;
      }
    }
    return false;
  }

  int get _requiredMin => _draft.purpose?.minNum ?? widget.room.minNum;

  void _setError(String? message) {
    if (!mounted) return;
    setState(() => _error = message);
  }

  Future<void> _addMember() async {
    if (_submitting) return;
    final input = _draft.memberInputCtrl.text.trim();
    if (input.isEmpty) return;

    if (input == widget.api.userId) {
      _setError('无需添加自己为同行成员');
      return;
    }
    if (_draft.memberIds.contains(input)) {
      _setError('该学号已被添加');
      return;
    }
    final maxNum = widget.room.maxNum;
    if (maxNum > 0 && 1 + _draft.memberIds.length >= maxNum) {
      _setError('该空间最多 $maxNum 人，无法再添加同行成员');
      return;
    }

    // 查学号：null = 查无此人；异常 = 查询失败。两种情况必须分开提示，
    // 「查不到也照样加进去」会把手误学号带进提交，被服务端整单拒绝。
    Map<String, dynamic>? user;
    try {
      user = await widget.api.searchUser(input);
    } catch (e) {
      if (!mounted) return;
      _setError(e is SpaceBookingException ? e.message : '查询同学信息失败，请稍后重试');
      return;
    }
    if (!mounted) return;
    if (user == null) {
      _setError('未找到学号 $input 的同学，请核对后重试');
      return;
    }

    final name =
        (user['realName'] ?? user['userName'] ?? user['nickName'] ?? '')
            .toString()
            .trim();
    setState(() {
      _draft.memberIds.add(input);
      if (name.isNotEmpty) _draft.memberNames[input] = name;
      _draft.memberInputCtrl.clear();
      _error = null;
    });
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() => _error = null);

    final selection = widget.selection;

    // 页面可能停留很久：选中的开始时间可能已经过了
    if (SpaceBookingRules.isPastHour(
      selection.startHour,
      widget.date,
      DateTime.now(),
    )) {
      _setError('所选开始时间已过，请返回时段表重新选择');
      return;
    }
    if (_hasConflict) {
      _setError(
        '所选时段 (${selection.startLabel} - ${selection.endLabel}) 已被占用，请返回时段表刷新后重选',
      );
      return;
    }
    if (_exceedsPurposeMax) {
      _setError(
        '【${_draft.purpose?.label ?? '当前用途'}】最长 $_purposeMaxHours 小时，当前选择 ${selection.durationHours} 小时，请返回时段表重选',
      );
      return;
    }

    final totalMembers = 1 + _draft.memberIds.length;
    if (totalMembers < _requiredMin) {
      _setError(
        '【${_draft.purpose?.label ?? '研讨'}】要求至少 $_requiredMin 人同时预约'
        '（含本人还需添加 ${_requiredMin - totalMembers} 名同行人）',
      );
      return;
    }
    if (widget.room.maxNum > 0 && totalMembers > widget.room.maxNum) {
      _setError('该空间最多 ${widget.room.maxNum} 人，当前已选 $totalMembers 人');
      return;
    }

    final mobile = _draft.mobileCtrl.text.trim();
    if (mobile.isNotEmpty && !RegExp(r'^1\d{10}$').hasMatch(mobile)) {
      _setError('联系电话格式不正确，请填写 11 位手机号');
      return;
    }

    setState(() => _submitting = true);
    final dateStr = DateFmt.ymd(widget.date);

    late ReservationResult result;
    try {
      result = await widget.api.submitReservation(
        roomId: widget.room.id,
        startTime: '$dateStr ${selection.startLabel}:00',
        endTime: '$dateStr ${selection.endLabel}:00',
        dictId: _draft.purpose?.id ?? 1,
        memberIds: List<String>.of(_draft.memberIds),
        mobile: mobile,
        remark: _draft.remarkCtrl.text.trim(),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _setError('无法提交预约，请检查登录状态和网络后重试');
      return;
    }
    if (!mounted) return;
    setState(() => _submitting = false);

    if (!result.success) {
      _setError(result.message);
      return;
    }
    Navigator.of(context).pop(
      SpaceBookingSuccess(
        startLabel: selection.startLabel,
        endLabel: selection.endLabel,
        unconfirmed: result.outcomeUnknown,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final totalMembers = 1 + _draft.memberIds.length;
    final needMembers = _requiredMin > 1;

    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('确认预约'),
        actions: <Widget>[
          IconButton(
            tooltip: '改用官方网页端',
            icon: const Icon(Icons.open_in_browser_rounded, size: 20),
            onPressed: () =>
                Navigator.of(context).pop(const SpaceBookingWebFallback()),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: AppScrollList.children(
              padding: AppSpace.listInsets,
              children: <Widget>[
                _summaryCard(),
                if (_hasConflict) ...<Widget>[
                  const SizedBox(height: AppSpace.md),
                  AppNoticeBlock(
                    tone: AppNoticeTone.danger,
                    dense: true,
                    message: '该时段刚刚被占用，请返回时段表刷新后重选',
                    action: TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('重选'),
                    ),
                  ),
                ],
                if (_exposesPurpose) ...<Widget>[
                  const SizedBox(height: AppSpace.md),
                  AppNoticeBlock(
                    tone: AppNoticeTone.warning,
                    dense: true,
                    message: '未能加载预约用途列表，将按系统默认用途提交',
                  ),
                ],
                if (needMembers) ...<Widget>[
                  const SizedBox(height: AppSpace.xl),
                  AppSectionTitle(
                    '同行成员',
                    trailing: Text(
                      '最少 $_requiredMin 人 · 已选 $totalMembers 人',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: totalMembers >= _requiredMin
                            ? p.successText
                            : p.usstRedText,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  _memberSection(),
                ],
                const SizedBox(height: AppSpace.xl),
                const AppSectionTitle('联系方式'),
                _contactCard(),
              ],
            ),
          ),
          _bottomBar(),
        ],
      ),
    );
  }

  bool get _exposesPurpose => widget.purposes.isEmpty;

  Widget _summaryCard() {
    final p = context.palette;
    final dateText = DateFmt.ymd(widget.date);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.room.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.bold,
                    color: p.textPrimary,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
                  minimumSize: const Size(44, 32),
                ),
                child: const Text(
                  '修改',
                  style: TextStyle(fontSize: AppType.footnote),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          _summaryRow(
            Icons.event_outlined,
            '$dateText · ${widget.room.shortBuildingName} ${widget.room.floor}',
          ),
          const SizedBox(height: AppSpace.xs),
          _summaryRow(
            Icons.schedule,
            '${widget.selection.startLabel} - ${widget.selection.endLabel}'
            '（${widget.selection.durationHours} 小时）',
          ),
          const SizedBox(height: AppSpace.xs),
          _summaryRow(
            Icons.label_outline,
            _draft.purpose == null ? '用途：系统默认' : '用途：${_draft.purpose!.label}',
          ),
        ],
      ),
    );
  }

  Widget _summaryRow(IconData icon, String text) {
    final p = context.palette;
    return Row(
      children: <Widget>[
        Icon(icon, size: 14, color: p.textSecondary),
        const SizedBox(width: AppSpace.xs + 2),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            style: TextStyle(fontSize: AppType.footnote, color: p.textPrimary),
          ),
        ),
      ],
    );
  }

  Widget _memberSection() {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const SizedBox(height: AppSpace.sm),
        Row(
          children: <Widget>[
            Expanded(
              child: TextField(
                controller: _draft.memberInputCtrl,
                keyboardType: TextInputType.number,
                style: const TextStyle(fontSize: AppType.subhead),
                decoration: InputDecoration(
                  hintText: '输入同行同学学号',
                  hintStyle: TextStyle(
                    fontSize: AppType.footnote,
                    color: p.textMuted,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.snug,
                    vertical: AppSpace.snug,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.xs),
                    borderSide: BorderSide(color: p.borderStrong),
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpace.sm),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: p.surfaceMuted,
                foregroundColor: p.textPrimary,
                elevation: 0,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: AppSpace.md,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.xs),
                ),
              ),
              onPressed: _submitting ? null : _addMember,
              child: const Text(
                '添加',
                style: TextStyle(fontSize: AppType.footnote),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm + 2),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: <Widget>[
            AppTag(
              '${widget.api.realName ?? '本人'} (主约人)',
              color: p.usstRedText,
              background: p.dangerBg,
              leading: Icons.person,
            ),
            for (final memberId in _draft.memberIds)
              AppTag(
                _draft.memberNames[memberId]?.isNotEmpty == true
                    ? '${_draft.memberNames[memberId]} ($memberId)'
                    : memberId,
                color: p.textPrimary,
                background: p.surfaceMuted,
                deleteTooltip: '移除成员',
                onDeleted: () => setState(() {
                  _draft.memberIds.remove(memberId);
                  _draft.memberNames.remove(memberId);
                }),
              ),
          ],
        ),
      ],
    );
  }

  Widget _contactCard() {
    final p = context.palette;
    InputDecoration decoration(String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(fontSize: AppType.footnote, color: p.textMuted),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpace.snug,
        vertical: AppSpace.snug,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppRadius.xs),
        borderSide: BorderSide(color: p.borderStrong),
      ),
    );

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '联系电话（选填）',
            style: TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          TextField(
            controller: _draft.mobileCtrl,
            keyboardType: TextInputType.phone,
            style: const TextStyle(fontSize: AppType.subhead),
            decoration: decoration('用于接收通知'),
          ),
          const SizedBox(height: AppSpace.md),
          Text(
            '预约备注（选填）',
            style: TextStyle(
              fontSize: AppType.subhead,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: AppSpace.tight),
          TextField(
            controller: _draft.remarkCtrl,
            style: const TextStyle(fontSize: AppType.subhead),
            decoration: decoration('如 自习、研讨'),
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final p = context.palette;
    return Container(
      decoration: BoxDecoration(
        color: p.card,
        border: Border(top: BorderSide(color: p.border, width: 0.8)),
      ),
      padding: EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.sm + MediaQuery.paddingOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (_error != null) ...<Widget>[
            AppNoticeBlock(
              tone: AppNoticeTone.danger,
              dense: true,
              message: _error!,
            ),
            const SizedBox(height: AppSpace.sm),
          ],
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: p.usstRed,
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
              ),
              onPressed: _submitting ? null : _submit,
              child: _submitting
                  ? const AppSpinner.onBrand()
                  : const Text(
                      '确认提交预约',
                      style: TextStyle(
                        fontSize: AppType.body,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
          TextButton(
            onPressed: _submitting
                ? null
                : () =>
                      Navigator.of(context)
                          .pop(const SpaceBookingWebFallback()),
            child: Text(
              '需要上传证明？改用官方网页端',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
