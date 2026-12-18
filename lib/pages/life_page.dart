import 'dart:async';

import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/campus_places.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import '../data/ext/ext_models.dart';
import '../data/lms/todo_api.dart';
import '../data/map_focus.dart';
import '../services/ext/ext_host.dart';
import 'ext/ext_native_view.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_toast.dart';
import '../widgets/auth_gate.dart';
import '../widgets/exam_detail_sheet.dart';
import 'chaoxing_course_detail_page.dart';
import 'chaoxing_exam_detail_page.dart';
import 'chaoxing_login_page.dart';
import 'course_detail_page.dart';
import 'map_page.dart';
import 'life/life_actions.dart';
import 'life/life_controller.dart';
import 'life/widgets/dorm_electricity_card.dart';
import 'life/widgets/life_course_card.dart';
import 'life/widgets/life_exam_card.dart';
import 'life/widgets/life_todo_card.dart';
import 'life/widgets/quick_tools_row.dart';
import 'life/widgets/rollcall_card.dart';

/// 校园服务页：快捷工具 + 签到（一网畅学 / 学习通）+ 考试 + 待办 + 课程 + 宿舍电费。
///
/// 数据编排、缓存与请求代次收敛在 [LifeController] 及其子控制器里；
/// 页面只负责监听重建、组装卡片，以及拉起需要 `BuildContext` 的路由与用户动作。
class LifePage extends StatefulWidget {
  const LifePage({super.key});

  @override
  State<LifePage> createState() => _LifePageState();
}

class _LifePageState extends State<LifePage> {
  late final LifeController _controller;

  @override
  void initState() {
    super.initState();
    _controller = LifeController(promptChaoxingLogin: _promptChaoxingLogin);
    unawaited(_controller.bootstrap());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  LifeActions get _actions => LifeActions(
    context: context,
    setBusy: _controller.setBusy,
    refresh: () => _controller.refresh(),
    refreshChaoxing: () => _controller.chaoxing.refresh(),
    setChaoxingBusy: _controller.chaoxing.setBusy,
  );

  /// 打开学习通网页登录页（仅 CAS 静默认证不可用时的可见兜底，支持自动填充教务账号）。
  Future<bool> _promptChaoxingLogin() async {
    final jwgl = JwglAuth.instance;
    final canAuto = jwgl.hasSavedPassword;
    final page = ChaoxingLoginPage(
      username: canAuto ? jwgl.savedUsername : null,
      password: canAuto ? jwgl.savedPassword : null,
    );
    if (!mounted) {
      return false;
    }
    final ok = await Navigator.of(context)
        .push<bool>(appRoute<bool>((_) => page));
    return ok == true;
  }

  Future<void> _openCxExam(ChaoxingCourse course, ChaoxingExam exam) async {
    await Navigator.of(context).push(
      appRoute<void>((_) => ChaoxingExamDetailPage(exam: exam, course: course)),
    );
    if (mounted) {
      unawaited(_controller.chaoxing.refresh(withWorks: true));
    }
  }

  void _openCourse(LmsCourseInfo course) {
    final isChaoxing = _controller.courses.showChaoxingCourses;
    ChaoxingCourse? cxCourse;
    if (isChaoxing) {
      cxCourse = _controller.chaoxing.findCourseById(course.id);
      if (cxCourse == null) {
        AppToast.show(context, '正在补全课程信息');
        unawaited(_controller.courses.load(force: true));
        return;
      }
    }
    _controller.courses.recordVisit(course.id);
    Navigator.of(context).push(
      appRoute<void>(
        (_) => cxCourse != null
            ? ChaoxingCourseDetailPage(
                courseName: course.name,
                course: cxCourse,
              )
            : TronCourseDetailPage(
                courseName: course.name,
                courseId: course.id,
              ),
      ),
    );
  }

  Future<void> _loginThenLoadDorm() async {
    final ok = await openAuthLogin(context, AuthGate.jwgl);
    if (ok && mounted) {
      await _controller.dorm.reloadAfterLogin();
    }
  }

  void _openExamDetail(LmsExam exam) {
    showExamDetailModal(
      context,
      exam: exam,
      onLocateOnMap: exam.room.isEmpty
          ? null
          : () {
              if (!kMapFeatureEnabled) {
                AppToast.show(context, '校园地图升级维护中，暂未开放');
                return;
              }
              final place = placeForRoom(exam.room);
              if (place == null) {
                AppToast.show(context, '未在校园地图找到【${exam.room}】对应楼栋');
                return;
              }
              MapFocus.focus(place);
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final chaoxing = _controller.chaoxing;
        final courses = _controller.courses;
        final dorm = _controller.dorm;

        final showRollcall =
            _controller.signTargets.isNotEmpty ||
            _controller.rollcallDisplayError != null;
        final rollcallCard = showRollcall
            ? RollcallCard(
                targets: _controller.signTargets,
                error: _controller.rollcallDisplayError,
                refreshing: _controller.loading,
                onRetry: _controller.retryTronclass,
                onSign: _actions.dispatchSign,
              )
            : null;
        final visibleExams = LifeExamCard.visibleExams(_controller.exams);
        final hasExam =
            visibleExams.isNotEmpty || _controller.examsError != null;
        final examCard = hasExam
            ? LifeExamCard(
                exams: _controller.exams,
                error: _controller.examsError,
                onTapExam: _openExamDetail,
                // 只刷考试这一块：整页重刷会把别的卡也转一遍
                onRetry: () => _controller.refreshSlice(LifeSlice.exams),
              )
            : null;
        final todoCard = LifeTodoCard(
          todos: _controller.todos,
          cxWorks: chaoxing.works,
          cxExams: chaoxing.exams,
          todosError: _controller.todosError,
          cxError: chaoxing.error,
          onOpenTodo: _actions.openTodo,
          onOpenCxWork: _actions.openCxWork,
          onOpenCxExam: _openCxExam,
          onRetry: _controller.retryTodos,
        );
        final courseCard = LifeCourseCard(
          courseInfos: courses.courseInfos,
          onOpenCourse: _openCourse,
          coursesLoading: courses.loading,
          coursesError: courses.error,
          showChaoxingCourses: courses.showChaoxingCourses,
          onToggleSource: courses.toggleSource,
          onRetry: () => courses.load(),
          onLoginChaoxing: chaoxing.loginInteractively,
        );
        final dormCard = DormElectricityCard(
          info: dorm.info,
          fetchedAt: dorm.fetchedAt,
          loading: dorm.loading,
          error: dorm.error,
          canFetch: dorm.canFetch,
          onLogin: _loginThenLoadDorm,
        );

        return Scaffold(
          backgroundColor: p.bg,
          body: SafeArea(
            child: AppRefreshView(
              onRefresh: () => Future.wait(<Future<void>>[
                _controller.refreshAllServices(),
                ExtHost.instance.notifySlotRefresh(kExtCardSlotLifeTop),
                ExtHost.instance.notifySlotRefresh(kExtCardSlotLifeMiddle),
                ExtHost.instance.notifySlotRefresh(kExtCardSlotLife),
              ]),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final twoColumns =
                      constraints.maxWidth >= AppLayout.twoColumnBreakpoint;
                  final hPad = AppLayout.horizontalInset(
                    constraints.maxWidth,
                    maxContentWidth: twoColumns
                        ? AppContentWidth.dashboard
                        : AppContentWidth.standard,
                    minHorizontal: AppSpace.pageH,
                  );
                  return AppScrollList.children(
                    physics: kAppListPhysics,
                    padding: EdgeInsets.only(
                      left: hPad,
                      top: AppSpace.lg,
                      right: hPad,
                      bottom: AppSpace.xxl,
                    ),
                    children: <Widget>[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSpace.xs,
                        ),
                        child: Text(
                          '校园服务',
                          style: TextStyle(
                            fontSize: AppType.title2,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                            height: AppType.lineSnug,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpace.md),
                      if (twoColumns)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Expanded(
                              flex: 11,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  if (rollcallCard != null) ...<Widget>[
                                    rollcallCard,
                                    const SizedBox(height: AppSpace.md),
                                  ],
                                  if (examCard != null) ...<Widget>[
                                    examCard,
                                    const SizedBox(height: AppSpace.md),
                                  ],
                                  todoCard,
                                ],
                              ),
                            ),
                            const SizedBox(width: AppSpace.lg),
                            Expanded(
                              flex: 9,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: <Widget>[
                                  const QuickToolsRow(),
                                  const ExtSlotCards(slot: kExtCardSlotLifeTop),
                                  const SizedBox(height: AppSpace.md),
                                  courseCard,
                                  const ExtSlotCards(
                                    slot: kExtCardSlotLifeMiddle,
                                  ),
                                  const SizedBox(height: AppSpace.md),
                                  dormCard,
                                  const ExtSlotCards(slot: kExtCardSlotLife),
                                ],
                              ),
                            ),
                          ],
                        )
                      else ...<Widget>[
                        // 快捷工具放最上面：它是这一页唯一"自己主动发起"的入口，其余卡片看状态
                        const QuickToolsRow(),
                        const ExtSlotCards(slot: kExtCardSlotLifeTop),
                        if (rollcallCard != null) ...<Widget>[
                          const SizedBox(height: AppSpace.md),
                          rollcallCard,
                        ],
                        if (examCard != null) ...<Widget>[
                          const SizedBox(height: AppSpace.md),
                          examCard,
                        ],
                        const SizedBox(height: AppSpace.md),
                        todoCard,
                        const SizedBox(height: AppSpace.md),
                        courseCard,
                        const ExtSlotCards(slot: kExtCardSlotLifeMiddle),
                        const SizedBox(height: AppSpace.md),
                        dormCard,
                        const ExtSlotCards(slot: kExtCardSlotLife),
                      ],
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}
