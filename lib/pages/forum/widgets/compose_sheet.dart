import 'dart:async';

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/auth/jwgl_auth.dart';
import '../../../data/forum/forum_form_helper.dart';
import '../../../data/forum/forum_models.dart';
import '../../../data/forum/forum_repository.dart';
import '../../../data/jwc/classroom_api.dart';
import '../../../data/jwc/course_api.dart';
import '../../../data/jwc/course_repository.dart';
import '../../../data/jwc/grade_api.dart';
import '../../../data/jwc/grade_repository.dart';
import '../../../data/jwc/school_schedule_store.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_notice.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_routes.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_search_field.dart';
import '../../../widgets/app_spinner.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/auth_gate.dart';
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
    this.enrolledCoursesOverride,
    this.gradesOverride,
    this.studentIdOverride,
  });

  final ForumRepository repository;
  final ForumCategory category;
  final ForumFormTarget? initialTarget;
  final ForumFormConfig formConfig;
  final ForumSubmitHistory? submitHistory;
  final List<SchoolCourse>? schoolCoursesOverride;
  final CourseSnapshot? enrolledCoursesOverride;
  final GradeSnapshot? gradesOverride;
  final String? studentIdOverride;

  @override
  State<ComposeSheet> createState() => _ComposeSheetState();
}

class _ComposeSheetState extends State<ComposeSheet> {
  final TextEditingController _search = TextEditingController();
  final TextEditingController _manualTitle = TextEditingController();

  ForumFormTarget? _selected;
  bool _manualMode = false;
  bool _alreadySubmitted = false;
  bool _loadingPool = true;
  bool _syncingJwc = false;
  bool _opening = false;

  String _selectedCampus = ForumCanteenOptions.campuses.first;
  String _selectedCanteen = ForumCanteenOptions.canteensFor(
    ForumCanteenOptions.campuses.first,
  ).first;

  List<ForumSubject> _existingSubjects = const <ForumSubject>[];
  CourseSnapshot? _enrolledSnapshot;
  GradeSnapshot? _gradeSnapshot;
  String _query = '';
  String? _manualError;

  final AppPageScrollHandoff _candidateHandoff = AppPageScrollHandoff();

  late final AppBoundedBouncePhysics _candidateMobilePhysics =
      AppBoundedBouncePhysics(
        handoff: _candidateHandoff.forwardDelta,
        flingHandoff: _candidateHandoff.forwardFling,
        onHandoffEnd: _candidateHandoff.endDrag,
      );

  late final AppBoundedBouncePhysics _candidateDesktopPhysics =
      AppBoundedBouncePhysics(
        handoff: _candidateHandoff.forwardDelta,
        flingHandoff: _candidateHandoff.forwardFling,
        onHandoffEnd: _candidateHandoff.endDrag,
        allowOverscroll: false,
      );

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
    if (_selected != null) {
      _loadingPool = false;
      _checkHistory(_selected!.targetKey);
    } else {
      _loadPool();
    }
  }

  @override
  void dispose() {
    _candidateHandoff.dispose();
    _search.dispose();
    _manualTitle.dispose();
    super.dispose();
  }

  Future<void> _loadPool() async {
    if (_isCourse) {
      if (widget.schoolCoursesOverride == null &&
          !SchoolScheduleRepository.instance.hasData) {
        unawaited(
          SchoolScheduleRepository.instance.loadCachedOnly().then((_) {
            if (mounted && SchoolScheduleRepository.instance.hasData) {
              setState(() {});
            }
          }),
        );
      }
      if (_studentId.isEmpty &&
          widget.enrolledCoursesOverride == null &&
          widget.gradesOverride == null) {
        if (!mounted) return;
        setState(() => _loadingPool = false);
        return;
      }
      try {
        final enrolledFuture = widget.enrolledCoursesOverride != null
            ? Future<CourseSnapshot?>.value(widget.enrolledCoursesOverride)
            : CourseRepository.loadCache(
                username: _studentId.isEmpty ? null : _studentId,
              );
        final gradesFuture = widget.gradesOverride != null
            ? Future<GradeSnapshot?>.value(widget.gradesOverride)
            : GradeRepository.loadCache();
        final results = await Future.wait<Object?>(<Future<Object?>>[
          enrolledFuture,
          gradesFuture,
        ]);
        if (!mounted) return;
        setState(() {
          _enrolledSnapshot = results[0] as CourseSnapshot?;
          _gradeSnapshot = results[1] as GradeSnapshot?;
          _loadingPool = false;
        });
        if ((_enrolledSnapshot == null || _gradeSnapshot == null) &&
            widget.enrolledCoursesOverride == null &&
            widget.gradesOverride == null &&
            _studentId.isNotEmpty) {
          unawaited(_syncJwcCourses(silent: true, onlyMissing: true));
        }
      } catch (_) {
        if (!mounted) return;
        setState(() => _loadingPool = false);
      }
      return;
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

  Future<void> _syncJwcCourses({
    bool silent = false,
    bool onlyMissing = false,
  }) async {
    if (_syncingJwc) return;
    if (_studentId.isEmpty) {
      if (!silent) AppToast.show(context, AuthGate.jwgl.message);
      return;
    }
    setState(() => _syncingJwc = true);
    try {
      var client = JwglAuth.instance.client;
      if (client == null) {
        await JwglAuth.instance.restore();
        client = JwglAuth.instance.client;
      }
      if (client == null) {
        if (mounted && !silent) {
          AppToast.show(context, AuthGate.jwgl.expiredMessage);
        }
        return;
      }
      CourseSnapshot? enrolled = _enrolledSnapshot;
      GradeSnapshot? grades = _gradeSnapshot;
      var anyOk = false;
      if (!onlyMissing || enrolled == null) {
        try {
          enrolled = await CourseRepository.refresh(client);
          anyOk = true;
        } catch (_) {
          // 允许单项失败
        }
      }
      if (!onlyMissing || grades == null) {
        try {
          grades = await GradeRepository.refresh(client);
          anyOk = true;
        } catch (_) {
          // 允许单项失败
        }
      }
      if (!mounted) return;
      setState(() {
        _enrolledSnapshot = enrolled;
        _gradeSnapshot = grades;
      });
      if (!silent) {
        AppToast.show(context, anyOk ? '已同步教务在修与已修课程' : '同步失败，请稍后重试');
      }
    } finally {
      if (mounted) {
        setState(() => _syncingJwc = false);
      }
    }
  }

  Future<void> _checkHistory(String targetKey) async {
    final submitted = await _history.hasSubmitted(
      targetKey,
      studentId: _studentId,
    );
    if (!mounted || _selected?.targetKey != targetKey) return;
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
        _manualError = '请填写档口或窗口名称';
      });
      return;
    }
    final campus = _selectedCampus;
    final canteen = _selectedCanteen;
    final rawId = 'canteen_${canteen}_$title'.replaceAll(' ', '_');
    final normalizedKey = '${widget.category.name}:$rawId';
    _selectTarget(
      ForumFormTarget(
        category: widget.category,
        targetKey: normalizedKey,
        title: title,
        canteenName: canteen,
        campus: campus,
      ),
    );
  }

  String _formatCredit(double? credit) {
    if (credit == null || credit <= 0) return '';
    return credit == credit.roundToDouble()
        ? credit.toStringAsFixed(1)
        : '$credit';
  }

  SchoolCourse? _matchSchoolCourse(String name, String teacher) {
    final cleanName = name.trim().toLowerCase();
    final cleanTeacher = teacher.trim().toLowerCase();
    SchoolCourse? fallback;
    for (final sc in _schoolCourses) {
      if (sc.courseName.trim().toLowerCase() != cleanName) continue;
      if (cleanTeacher.isNotEmpty &&
          sc.teacherName.trim().toLowerCase() == cleanTeacher) {
        return sc;
      }
      fallback ??= sc;
    }
    return fallback;
  }

  List<String> _splitTeachers(String raw) {
    final seen = <String>{};
    final result = <String>[];
    for (final part in raw.split(RegExp(r'[,，;；、]'))) {
      final t = part.trim();
      if (t.isNotEmpty && seen.add(t)) {
        result.add(t);
      }
    }
    return result;
  }

  String _canonicalTeacherKey(String raw) {
    final list = _splitTeachers(raw).map((e) => e.toLowerCase()).toList()
      ..sort();
    return list.join('|');
  }

  List<ForumFormTarget> _allUserCourseTargets() {
    final targets = <ForumFormTarget>[];
    final indexByKey = <String, int>{};
    final firstIndexById = <String, int>{};

    void upsert({
      required String name,
      required String teacher,
      required String courseCode,
      required String courseKind,
      required String credit,
      required String term,
      required String termLabel,
    }) {
      final cleanName = name.trim();
      if (cleanName.isEmpty) return;
      final teachers = _splitTeachers(teacher);
      final displayTeacher = teachers.join('、');
      final cleanCode = courseCode.trim();
      final idPart = cleanCode.isNotEmpty
          ? cleanCode.toLowerCase()
          : cleanName.toLowerCase();
      final canonTeacher = _canonicalTeacherKey(teacher);
      final key = '$idPart|$canonTeacher';
      var existingIdx = indexByKey[key];
      if (existingIdx == null && canonTeacher.isNotEmpty) {
        final unteacherIdx = indexByKey.remove('$idPart|');
        if (unteacherIdx != null) {
          existingIdx = unteacherIdx;
          indexByKey[key] = existingIdx;
        }
      } else if (existingIdx == null && canonTeacher.isEmpty) {
        existingIdx = firstIndexById[idPart];
      }
      if (existingIdx != null) {
        final prev = targets[existingIdx];
        final mergedCode = prev.courseCode.isNotEmpty
            ? prev.courseCode
            : cleanCode;
        final mergedKind = prev.courseKind.isNotEmpty
            ? prev.courseKind
            : courseKind.trim();
        final mergedCredit = prev.credit.isNotEmpty
            ? prev.credit
            : credit.trim();
        final mergedTeacher = prev.teacher.isNotEmpty
            ? prev.teacher
            : displayTeacher;
        final rawId =
            'course_${mergedCode.isNotEmpty ? mergedCode : cleanName}_$mergedTeacher'
                .replaceAll(' ', '_');
        targets[existingIdx] = ForumFormTarget(
          category: ForumCategory.course,
          targetKey: 'course:$rawId',
          title: prev.title,
          teacher: mergedTeacher,
          courseCode: mergedCode,
          courseKind: mergedKind,
          credit: mergedCredit,
          term: prev.term.isNotEmpty ? prev.term : term.trim(),
          termLabel: prev.termLabel.isNotEmpty ? prev.termLabel : termLabel,
        );
        return;
      }

      final rawId =
          'course_${cleanCode.isNotEmpty ? cleanCode : cleanName}_$displayTeacher'
              .replaceAll(' ', '_');
      final nextIndex = targets.length;
      indexByKey[key] = nextIndex;
      firstIndexById.putIfAbsent(idPart, () => nextIndex);
      targets.add(
        ForumFormTarget(
          category: ForumCategory.course,
          targetKey: 'course:$rawId',
          title: cleanName,
          teacher: displayTeacher,
          courseCode: cleanCode,
          courseKind: courseKind.trim(),
          credit: credit.trim(),
          term: term.trim(),
          termLabel: termLabel.trim(),
        ),
      );
    }

    final enrolled = _enrolledSnapshot;
    if (enrolled != null) {
      final rawTerm = enrolled.termLabel.trim();
      final cleanTerm = rawTerm == '当前学期' ? '' : rawTerm;
      final termLabel = rawTerm.isNotEmpty ? '在修 · $rawTerm' : '正在修读';
      for (final c in enrolled.courses) {
        final teacher = (c.teacher ?? '').trim();
        final enriched =
            (c.courseCode.isEmpty || c.courseKind.isEmpty || c.credit == null)
            ? _matchSchoolCourse(c.name, teacher)
            : null;
        final code = c.courseCode.isNotEmpty
            ? c.courseCode
            : (enriched?.courseCode ?? '');
        final kind = c.courseKind.isNotEmpty
            ? c.courseKind
            : (enriched?.courseType ?? '');
        final credit = c.credit != null
            ? _formatCredit(c.credit)
            : (enriched?.credit ?? '');
        upsert(
          name: c.name,
          teacher: teacher,
          courseCode: code,
          courseKind: kind,
          credit: credit,
          term: cleanTerm,
          termLabel: termLabel,
        );
      }
    }

    final grades = _gradeSnapshot;
    if (grades != null) {
      for (final g in grades.grades) {
        final cleanTerm = g.termLabel.trim();
        final termLabel = cleanTerm.isNotEmpty ? '已修 · $cleanTerm' : '已修课程';
        upsert(
          name: g.name,
          teacher: g.teacher,
          courseCode: g.code,
          courseKind: g.courseKind,
          credit: _formatCredit(g.credit),
          term: cleanTerm,
          termLabel: termLabel,
        );
      }
    }

    return targets;
  }

  List<ForumFormTarget> _filteredCourseTargets(List<ForumFormTarget> all) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return <ForumFormTarget>[
      for (final t in all)
        if (t.title.toLowerCase().contains(q) ||
            t.teacher.toLowerCase().contains(q) ||
            t.courseCode.toLowerCase().contains(q) ||
            t.courseKind.toLowerCase().contains(q) ||
            t.termLabel.toLowerCase().contains(q))
          t,
    ];
  }

  String _targetSubtitle(ForumFormTarget item) {
    if (item.category == ForumCategory.course) {
      return <String>[
        if (item.teacher.isNotEmpty) item.teacher,
        if (item.courseCode.isNotEmpty) item.courseCode,
        if (item.courseKind.isNotEmpty) item.courseKind,
        if (item.credit.isNotEmpty) '${item.credit} 学分',
        if (item.termLabel.isNotEmpty) item.termLabel,
      ].join(' · ');
    }
    return <String>[
      if (item.campus.isNotEmpty) item.campus,
      if (item.canteenName.isNotEmpty) item.canteenName,
    ].join(' · ');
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
      AppToast.show(context, AuthGate.jwgl.messageFor('填写评价表单'));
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
    try {
      await _history.markSubmitted(target.targetKey, studentId: _studentId);
      if (!mounted) return;
      Navigator.of(context).pop<ForumFormResult>((target: target, uri: uri));
    } catch (_) {
      if (mounted) AppToast.show(context, '保存提交记录失败，请重试');
    } finally {
      if (mounted) setState(() => _opening = false);
    }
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
    _candidateHandoff.attach(pageScrollableOf(context));
    final p = context.palette;
    final allUserCourses = _isCourse
        ? _allUserCourseTargets()
        : const <ForumFormTarget>[];
    final candidates = _isCourse
        ? _filteredCourseTargets(allUserCourses)
        : _filteredCanteenTargets();
    final needsLogin =
        _isCourse &&
        _studentId.isEmpty &&
        widget.enrolledCoursesOverride == null &&
        widget.gradesOverride == null;
    final canSync =
        _isCourse &&
        !needsLogin &&
        widget.enrolledCoursesOverride == null &&
        widget.gradesOverride == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (needsLogin) ...<Widget>[
          const AppNoticeBlock(
            tone: AppNoticeTone.warning,
            dense: true,
            message: '请先在「我的」页面登录教务账号；仅支持评价你已修或正在修读的课程。',
          ),
          const SizedBox(height: AppSpace.md),
        ],
        AppSearchField(
          controller: _search,
          hintText: '搜索',
          onChanged: (v) => setState(() => _query = v),
        ),
        const SizedBox(height: AppSpace.sm),
        Row(
          children: <Widget>[
            if (_isCourse)
              Text(
                allUserCourses.isNotEmpty
                    ? '已联动教务在修与已修课程（${allUserCourses.length} 门）'
                    : '仅展示教务已修及在修课程',
                style: TextStyle(
                  fontSize: AppType.caption2,
                  color: p.textMuted,
                ),
              ),
            const Spacer(),
            if (canSync)
              AppPressable(
                borderRadius: BorderRadius.circular(AppRadius.xs),
                onTap: _syncingJwc ? null : _syncJwcCourses,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpace.xs,
                    vertical: AppSpace.xxs,
                  ),
                  child: Text(
                    _syncingJwc ? '同步中…' : '同步教务',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      fontWeight: FontWeight.w600,
                      color: p.usstRedText,
                    ),
                  ),
                ),
              )
            else if (!_isCourse)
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
                    '新增未收录档口',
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
            child: Center(child: AppSpinner()),
          )
        else if (candidates.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    _isCourse
                        ? (_query.trim().isNotEmpty
                              ? '没有匹配的已修或在修课程'
                              : (needsLogin
                                    ? '登录后将自动读取你的课表与成绩课程'
                                    : '暂无本地课表或成绩缓存'))
                        : '没有匹配的记录，可点击右上角新增档口',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textMuted,
                    ),
                  ),
                  if (canSync && _query.trim().isEmpty) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    OutlinedButton.icon(
                      onPressed: _syncingJwc ? null : _syncJwcCourses,
                      icon: const Icon(Icons.sync_rounded, size: 16),
                      label: Text(_syncingJwc ? '同步中…' : '同步教务课表与成绩'),
                    ),
                  ],
                ],
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 280),
            child: AppScrollList(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              dragStartBehavior: DragStartBehavior.down,
              physics: AppMotion.isDesktop
                  ? _candidateDesktopPhysics
                  : _candidateMobilePhysics,
              itemCount: candidates.length,
              separator: const SizedBox(height: AppSpace.xs),
              itemBuilder: (context, index) {
                final item = candidates[index];
                final sub = _targetSubtitle(item);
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
                                maxLines: 2,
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
    final canteens = ForumCanteenOptions.canteensFor(_selectedCampus);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          '所在校区',
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Wrap(
          spacing: AppSpace.xs,
          runSpacing: AppSpace.xs,
          children: <Widget>[
            for (final campus in ForumCanteenOptions.campuses)
              AppChoiceChip(
                label: campus,
                selected: _selectedCampus == campus,
                dense: true,
                pill: true,
                onTap: () {
                  final list = ForumCanteenOptions.canteensFor(campus);
                  setState(() {
                    _selectedCampus = campus;
                    if (!list.contains(_selectedCanteen) && list.isNotEmpty) {
                      _selectedCanteen = list.first;
                    }
                  });
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        Text(
          '所属食堂',
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        Wrap(
          spacing: AppSpace.xs,
          runSpacing: AppSpace.xs,
          children: <Widget>[
            for (final canteen in canteens)
              AppChoiceChip(
                label: canteen,
                selected: _selectedCanteen == canteen,
                dense: true,
                pill: true,
                onTap: () => setState(() => _selectedCanteen = canteen),
              ),
          ],
        ),
        const SizedBox(height: AppSpace.md),
        _inputBox(
          controller: _manualTitle,
          label: '窗口 / 档口名称',
          hint: '如：川香自选麻辣烫',
          error: _manualError,
        ),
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
    final sub = _targetSubtitle(target);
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
                      : () => setState(() {
                          _selected = null;
                          _alreadySubmitted = false;
                        }),
                  child: const Text('重选'),
                ),
            ],
          ),
        ),
        if (needsLogin) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          const AppNoticeBlock(
            tone: AppNoticeTone.warning,
            dense: true,
            message: '请先在「我的」页面登录教务账号后再填写评价表单（仅用于自动预填不可逆的匿名校内校验码）。',
          ),
        ] else if (_alreadySubmitted) ...<Widget>[
          const SizedBox(height: AppSpace.md),
          const AppNoticeBlock(
            tone: AppNoticeTone.warning,
            dense: true,
            message: '你之前已跳转评价过该对象；再次提交将在收录清洗时自动合并去重。',
          ),
        ],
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
