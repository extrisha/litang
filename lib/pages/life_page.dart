import 'dart:async';

import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/chaoxing/chaoxing_client.dart';
import '../data/chaoxing/chaoxing_course_detail.dart';
import '../data/lms/todo_api.dart';
import '../widgets/app_refresh.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_toast.dart';
import '../widgets/auth_gate.dart';
import 'chaoxing_course_detail_page.dart';
import 'chaoxing_exam_detail_page.dart';
import 'chaoxing_login_page.dart';
import 'course_detail_page.dart';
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

  /// 隐藏式学习通登录的在飞 future：同一时刻只允许一个，防止叠层卡死。
  Future<bool>? _hiddenChaoxingLogin;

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

  /// 打开学习通登录页；优先走 CAS SSO，失败时页面会自动填充教务账号。
  Future<bool> _promptChaoxingLogin({bool hidden = false}) {
    if (!hidden) {
      return _pushChaoxingLogin(hidden: false);
    }
    final inFlight = _hiddenChaoxingLogin;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _pushChaoxingLogin(hidden: true)
        .whenComplete(() => _hiddenChaoxingLogin = null);
    _hiddenChaoxingLogin = future;
    return future;
  }

  Future<bool> _pushChaoxingLogin({required bool hidden}) async {
    final jwgl = JwglAuth.instance;
    final canAuto = jwgl.hasSavedPassword;
    final page = ChaoxingLoginPage(
      username: canAuto ? jwgl.savedUsername : null,
      password: canAuto ? jwgl.savedPassword : null,
      hidden: hidden,
    );
    final route = hidden
        ? PageRouteBuilder<bool>(
            opaque: false,
            barrierDismissible: false,
            barrierColor: Colors.transparent,
            transitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => page,
          )
        : appRoute<bool>((_) => page);
    if (!mounted) {
      return false;
    }
    final ok = await Navigator.of(context).push<bool>(route);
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

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final chaoxing = _controller.chaoxing;
        final courses = _controller.courses;
        final dorm = _controller.dorm;

        return Scaffold(
          backgroundColor: p.bg,
          body: SafeArea(
            child: AppRefreshView(
              onRefresh: _controller.refreshAllServices,
              child: AppScrollList.children(
                physics: kAppListPhysics,
                padding: const EdgeInsets.only(
                  left: AppSpace.pageH,
                  top: AppSpace.lg,
                  right: AppSpace.pageH,
                  bottom: AppSpace.xxl,
                ),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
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
                  // 快捷工具放最上面：它是这一页唯一"自己主动发起"的入口，其余卡片看状态
                  const QuickToolsRow(),
                  const SizedBox(height: AppSpace.md),
                  RollcallCard(
                    targets: _controller.signTargets,
                    error: _controller.rollcallDisplayError,
                    refreshing: _controller.loading,
                    onRetry: _controller.retryTronclass,
                    onSign: _actions.dispatchSign,
                  ),
                  // 有考试才占位；拉取失败且没有旧数据时也要出现（带重试）
                  if (_controller.exams.isNotEmpty ||
                      _controller.examsError != null) ...<Widget>[
                    const SizedBox(height: AppSpace.md),
                    LifeExamCard(
                      exams: _controller.exams,
                      error: _controller.examsError,
                      // 只刷考试这一块：整页重刷会把别的卡也转一遍
                      onRetry: () => _controller.refreshSlice(LifeSlice.exams),
                    ),
                  ],
                  const SizedBox(height: AppSpace.md),
                  LifeTodoCard(
                    todos: _controller.todos,
                    cxWorks: chaoxing.works,
                    cxExams: chaoxing.exams,
                    todosError: _controller.todosError,
                    cxError: chaoxing.error,
                    onOpenTodo: _actions.openTodo,
                    onOpenCxWork: _actions.openCxWork,
                    onOpenCxExam: _openCxExam,
                    onRetry: _controller.retryTodos,
                  ),
                  const SizedBox(height: AppSpace.md),
                  LifeCourseCard(
                    courseInfos: courses.courseInfos,
                    onOpenCourse: _openCourse,
                    coursesLoading: courses.loading,
                    coursesError: courses.error,
                    showChaoxingCourses: courses.showChaoxingCourses,
                    onToggleSource: courses.toggleSource,
                    onRetry: () => courses.load(),
                    onLoginChaoxing: chaoxing.loginInteractively,
                  ),
                  const SizedBox(height: AppSpace.md),
                  DormElectricityCard(
                    info: dorm.info,
                    fetchedAt: dorm.fetchedAt,
                    loading: dorm.loading,
                    error: dorm.error,
                    canFetch: dorm.canFetch,
                    onLogin: _loginThenLoadDorm,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
