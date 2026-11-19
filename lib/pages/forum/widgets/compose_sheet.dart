import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/auth/jwgl_auth.dart';
import '../../../data/forum/forum_form_helper.dart';
import '../../../data/forum/forum_models.dart';
import '../../../data/forum/forum_repository.dart';
import '../../../data/jwc/classroom_api.dart';
import '../../../data/jwc/school_schedule_store.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_search_field.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_toast.dart';
import '../../simple_web_page.dart';

typedef ForumFormResult = ({ForumFormTarget target, Uri uri});

typedef ForumFormOpener = Future<void> Function(
  ForumFormTarget target,
  Uri uri,
);

Future<void> openForumFormWebView(
  BuildContext context,
  ForumFormTarget target,
  Uri uri,
) {
  return Navigator.of(context).push<void>(
    appRoute<void>(
      (_) => SimpleWebPage(
        title: target.category == ForumCategory.course ? '课程点评表' : '食堂评价表',
        url: uri.toString(),
      ),
    ),
  );
}

/// 外部收集表跳转引导弹窗。
///
/// 1. 选定评价对象（课程联动全校课表，食堂支持搜索或新增档口）。
/// 2. 确认后静默生成不可逆匿名校内校验码并拼入预填链接，由父页面拉起内嵌 WebView。
class ComposeSheet extends StatefulWidget {
  const ComposeSheet({
    super.key,
    required this.repository,
    required this.category,
    this.initialTarget,
    this.formConfig = ForumFormConfig.defaults,
    this.submitHistory,
    this.schoolCoursesOverride,
    this.studentIdOverride,
  });

  final ForumRepository repository;
  final ForumCategory category;
  final ForumFormTarget? initialTarget;
  final ForumFormConfig formConfig;
  final ForumSubmitHistory? submitHistory;
  final List<SchoolCourse>? schoolCoursesOverride;
  final String? studentIdOverride;

  @override
  State<ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends State<ComposeSheet> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _manualTitle = TextEditingController();
  final TextEditingController _manualSub = TextEditingController();
  final TextEditingController _manualCampus = TextEditingController();

  ForumFormTarget? _selected;
  bool _manualMode = false;
  bool _alreadySubmitted = false;
  bool _loadingPool = true;
  bool _opening = false;

  List<ForumSubject> _existingSubjects = const <ForumSubject>[];
  String _query = '';
  String? _manualError;

  ForumSubmitHistory get _history =>
      widget.submitHistory ?? ForumSubmitHistory.instance;

  bool get _isCourse => widget.category == ForumCategory.course;

  String get _studentId =>
      (widget.studentIdOverride ?? JwglAuth.instance.activeAccount).trim();

  List<SchoolCourse> get _schoolCourses =>
      widget.schoolCoursesOverride ?? SchoolScheduleRepository.instance.courses;

  @override
  void initState() {
    super.initState();
    _selected = widget.initialTarget;
    _loadPool();
    if (_selected != null) {
      _checkHistory(_selected!.targetKey);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _manualTitle.dispose();
    _manualSub.dispose();
    _manualCampus.dispose();
    super.dispose();
  }

  Future<void> _loadPool() async {
    if (widget.schoolCoursesOverride == null &&
        _isCourse &&
        !SchoolScheduleRepository.instance.hasData) {
      unawaited(
        SchoolScheduleRepository.instance.loadCachedOnly().then((_) {
          if (mounted && SchoolScheduleRepository.instance.hasData) {
            setState(() {});
          }
        }),
      );
    }
    try {
      final page = await widget.repository.load(
        category: widget.category,
        pageSize: 100,
      );
      if (!mounted) return;
      setState(() {
        _existingSubjects = page.items;
        _loadingPool = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingPool = false);
    }
  }

  Future<void> _checkHistory(String targetKey) async {
    final submitted = await _history.hasSubmitted(targetKey);
    if (!mounted) return;
    setState(() => _alreadySubmitted = submitted);
  }

  void _selectTarget(ForumFormTarget target) {
    setState(() {
      _selected = target;
      _manualMode = false;
      _alreadySubmitted = false;
    });
    _checkHistory(target.targetKey);
  }

  void _confirmManual() {
    final title = _manualTitle.text.trim();
    if (title.isEmpty) {
      setState(() {
        _manualError = _isCourse ? '请填写课程名称' : '请填写档口或窗口名称';
      });
      return;
    }
    final sub = _manualSub.text.trim();
    final campus = _manualCampus.text.trim();
    final rawId = _isCourse
        ? 'course_${title}_$sub'.replaceAll(' ', '_')
        : 'canteen_${sub}_$title'.replaceAll(' ', '_');
    final normalizedKey = '${widget.category.name}:$rawId';
    _selectTarget(
      ForumFormTarget(
        category: widget.category,
        targetKey: normalizedKey,
        title: title,
        teacher: _isCourse ? sub : '',
        canteenName: _isCourse ? '' : sub,
        campus: _isCourse ? '' : campus,
      ),
    );
  }

  List<ForumFormTarget> _filteredCourseTargets() {
    final q = _query.trim().toLowerCase();
    final targets = <ForumFormTarget>[];
    final seen = <String>{};

    for (final c in _schoolCourses) {
      final name = c.courseName.trim();
      final teacher = c.teacherName.trim();
      if (name.isEmpty) continue;
      final key = '${name.toLowerCase()}|${teacher.toLowerCase()}';
      if (!seen.add(key)) continue;
      if (q.isNotEmpty &&
          !name.toLowerCase().contains(q) &&
          !teacher.toLowerCase().contains(q) &&
          !c.courseCode.toLowerCase().contains(q) &&
          !c.college.toLowerCase().contains(q)) {
        continue;
      }
      final rawId =
          'course_${c.courseCode.isNotEmpty ? c.courseCode : name}_$teacher'
              .replaceAll(' ', '_');
      targets.add(
        ForumFormTarget(
          category: ForumCategory.course,
          targetKey: 'course:$rawId',
          title: name,
          teacher: teacher,
          courseCode: c.courseCode,
        ),
      );
      if (targets.length >= 30) break;
    }

    for (final s in _existingSubjects) {
      final key = '${s.title.toLowerCase()}|${s.teacher.toLowerCase()}';
      if (!seen.add(key)) continue;
      if (q.isNotEmpty &&
          !s.title.toLowerCase().contains(q) &&
          !s.teacher.toLowerCase().contains(q) &&
          !s.subtitle.toLowerCase().contains(q)) {
        continue;
      }
      targets.add(ForumFormTarget.fromSubject(s));
      if (targets.length >= 40) break;
    }

    return targets;
  }

  List<ForumFormTarget> _filteredCanteenTargets() {
    final q = _query.trim().toLowerCase();
    return <ForumFormTarget>[
      for (final s in _existingSubjects)
        if (q.isEmpty ||
            s.title.toLowerCase().contains(q) ||
            s.subtitle.toLowerCase().contains(q) ||
            s.canteenName.toLowerCase().contains(q))
          ForumFormTarget.fromSubject(s),
    ];
  }

  Future<void> _openForm() async {
    final target = _selected;
    if (target == null || _opening) return;
    if (_studentId.isEmpty) {
      AppToast.show(context, '请先登录教务账号后再填写评价表单');
      return;
    }

    final token = ForumFormHelper.currentTokenFor(
      target.targetKey,
      studentIdOverride: _studentId,
    );
    final uri = ForumFormHelper.buildFormUri(
      target: target,
      token: token,
      config: widget.formConfig,
    );
    if (uri == null) {
      AppToast.show(context, '暂未配置投稿表单地址');
      return;
    }

    setState(() => _opening = true);
    await _history.markSubmitted(target.targetKey);
    if (!mounted) return;
    Navigator.of(context).pop<ForumFormResult>((target: target, uri: uri));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: insets),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xl,
          AppSpace.sm,
          AppSpace.xl,
          AppSpace.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              _selected != null
                  ? (_isCourse ? '写课程点评' : '评价食堂窗口')
                  : (_isCourse ? '选择要评价的课程' : '选择要评价的食堂窗口'),
              style: TextStyle(
                fontSize: AppType.title2,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                height: AppType.lineSnug,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            Text(
              '匿名投稿，审核通过后将收录至理评静态评价库。',
              style: TextStyle(fontSize: AppType.caption1, color: p.textSecondary),
            ),
            const SizedBox(height: AppSpace.lg),
            if (_selected != null)
              _confirmFormView(_selected!)
            else if (_manualMode)
              _manualInputView()
            else
              _pickerView(),
            SizedBox(
              height: MediaQuery.paddingOf(context).bottom + AppSpace.sm,
            ),
          ],
        ),
      ),
    );
  }

  Widget _pickerView() {
    final p = context.palette;
    final candidates = _isCourse
        ? _filteredCourseTargets()
        : _filteredCanteenTargets();
    final hasSchedule = _isCourse && _schoolCourses.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppSearchField(
          controller: _search,
          hintText: _isCourse
              ? (hasSchedule ? '搜索全校课表课程名或教师…' : '搜索课程名或教师…')
              : '搜索食堂或窗口名…',
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(
          children: <Widget>[
            if (hasSchedule)
              Text(
                '已联动全校课表（${_schoolCourses.length} 个班次）',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
                ),
              )
            else if (_isCourse)
              Text(
                '提示：同步全校课表后可直接搜索全校课程',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
                ),
              ),
            const Spacer(),
            AppPressable(
              borderRadius: BorderRadius.circular(AppRadius.xs),
              onTap: () => setState(() {
                _manualMode = true;
                _manualTitle.text = _query.trim();
                _manualError = null;
              }),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.xs,
                  vertical: AppSpace.xxs,
                ),
                child: Text(
                  _isCourse ? '手动填写课程' : '新增未收录档口',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    fontWeight: FontWeight.w600,
                    color: p.usstRedText,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.sm),
        if (_loadingPool && candidates.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpace.xl),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: Center(
              child: Text(
                '没有匹配的记录，可点击右上角手动填写',
                style: TextStyle(fontSize: AppType.caption1, color: p.textMuted),
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: candidates.length,
              separatorBuilder: (_, _) => const SizedBox(height: AppSpace.xs),
              itemBuilder: (context, index) {
                final item = candidates[index];
                final sub = item.category == ForumCategory.course
                    ? [item.teacher, item.courseCode]
                        .where((e) => e.isNotEmpty)
                        .join(' · ')
                    : [item.campus, item.canteenName]
                        .where((e) => e.isNotEmpty)
                        .join(' · ');
                return AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.md,
                    vertical: AppSpace.sm,
                  ),
                  onTap: () => _selectTarget(item),
                  child: Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              item.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.subhead,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                            if (sub.isNotEmpty)
                              Text(
                                sub,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: AppType.caption2,
                                  color: p.textSecondary,
                                ),
                              ),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 18, color: p.textMuted),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _manualInputView() {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _inputBox(
          controller: _manualTitle,
          label: _isCourse ? '课程名称' : '窗口 / 档口名称',
          hint: _isCourse ? '如：高等数学 (上)' : '如：川香自选麻辣烫',
          error: _manualError,
        ),
        const SizedBox(height: AppSpace.md),
        _inputBox(
          controller: _manualSub,
          label: _isCourse ? '任课教师（选填）' : '所属食堂（建议填写）',
          hint: _isCourse ? '如：张老师' : '如：第一食堂 2F',
        ),
        if (!_isCourse) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          _inputBox(
            controller: _manualCampus,
            label: '所在校区（选填）',
            hint: '如：军工路北校区',
          ),
        ],
        const SizedBox(height: AppSpace.lg),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: () => setState(() => _manualMode = false),
                child: const Text('返回选择'),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              flex: 2,
              child: FilledButton(
                onPressed: _confirmManual,
                style: FilledButton.styleFrom(backgroundColor: p.usstRed),
                child: const Text('下一步'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _confirmFormView(ForumFormTarget target) {
    final p = context.palette;
    final sub = target.category == ForumCategory.course
        ? [target.teacher, target.courseCode]
            .where((e) => e.isNotEmpty)
            .join(' · ')
        : [target.campus, target.canteenName]
            .where((e) => e.isNotEmpty)
            .join(' · ');
    final needsLogin = _studentId.isEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        AppCard(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.md,
            vertical: AppSpace.sm,
          ),
          child: Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      target.title,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    if (sub.isNotEmpty) ...<Widget>[
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        sub,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (widget.initialTarget == null)
                TextButton(
                  onPressed: _opening
                      ? null
                      : () => setState(() => _selected = null),
                  child: const Text('重选'),
                ),
            ],
          ),
        ),
        if (needsLogin) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          _banner(
            p,
            '请先在「我的」页面登录教务账号后再填写评价表单（仅用于自动预填不可逆的匿名校内校验码）。',
          ),
        ] else if (_alreadySubmitted) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          _banner(
            p,
            '你之前已跳转评价过该对象；再次提交将在收录清洗时自动合并去重。',
          ),
        ],
        const SizedBox(height: AppSpace.md),
        Text(
          '将通过内嵌页面打开外部收集表，并自动预填对象信息与匿名校内校验码；提交后经审核收录至理评静态库。',
          style: TextStyle(
            fontSize: AppType.caption1,
            color: p.textSecondary,
            height: AppType.lineNormal,
          ),
        ),
        const SizedBox(height: AppSpace.xl),
        Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: _opening ? null : () => Navigator.of(context).pop(),
                child: const Text('取消'),
              ),
            ),
            const SizedBox(width: AppSpace.md),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: (_opening || needsLogin) ? null : _openForm,
                style: FilledButton.styleFrom(backgroundColor: p.usstRed),
                icon: const Icon(Icons.open_in_browser_outlined, size: 18),
                label: const Text('前往填写表单'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _banner(AppPalette p, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpace.md),
      decoration: BoxDecoration(
        color: p.warningBg,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: p.warningBorder),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: AppType.caption1,
          color: p.warningText,
          height: AppType.lineNormal,
        ),
      ),
    );
  }

  Widget _inputBox({
    required TextEditingController controller,
    required String label,
    required String hint,
    String? error,
  }) {
    final p = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        TextField(
          controller: controller,
          maxLength: 200,
          onChanged: (_) {
            if (_manualError != null) {
              setState(() => _manualError = null);
            }
          },
          style: const TextStyle(fontSize: AppType.body),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(fontSize: AppType.body, color: p.textMuted),
            isDense: true,
            filled: true,
            fillColor: p.surfaceSubtle,
            counterText: '',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.md,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              borderSide: BorderSide.none,
            ),
          ),
        ),
        if (error != null) ...<Widget>[
          const SizedBox(height: AppSpace.xs),
          Text(
            error,
            style: TextStyle(fontSize: AppType.caption1, color: p.danger),
          ),
        ],
      ],
    );
  }
}
