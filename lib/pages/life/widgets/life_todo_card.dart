import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_theme.dart';
import '../../../app_tokens.dart';
import '../../../data/chaoxing/chaoxing_client.dart';
import '../../../data/chaoxing/chaoxing_course_detail.dart';
import '../../../data/course_name.dart';
import '../../../data/lms/todo_api.dart';
import '../../../data/task_deadline.dart';
import '../../../widgets/app_chevron.dart';
import '../../../widgets/app_motion.dart';
import '../../../widgets/app_scroll_list.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/async_state.dart';

/// 待办事项卡片（整合一网畅学待办与学习通作业）。
///
/// 有的老师开学就把整学期作业一次布置完，卡片会铺十几二十行。折叠态是一个
/// **封顶的滚动视口**（前 3 条 + 第 4 条露一截，和签到卡同一个套路），拖动就能
/// 看完剩下的，滚动时右侧出滑条（不常显）；右上角小箭头把上限抬到内容全高，
/// 一次看全。滑条的长度按 `视口 ÷ 内容` 算，所以展开后溢出归零、滑条自己就
/// 没得画了——不需要"展开时把滑条关掉"这类额外状态。
///
/// 「N 项」跟在标题后面（计数是标题的注解，右上角留给动作）。
class LifeTodoCard extends StatefulWidget {
  const LifeTodoCard({
    super.key,
    required this.todos,
    required this.cxWorks,
    this.cxExams = const <({ChaoxingCourse course, ChaoxingExam exam})>[],
    this.todosError,
    this.cxError,
    required this.onOpenTodo,
    required this.onOpenCxWork,
    this.onOpenCxExam,
    this.onRetry,
    this.now,
  });

  final List<LmsTodo> todos;
  final List<ChaoxingWork> cxWorks;

  /// 学习通的考试：和作业一样进待办（不是教务处的期中/期末考）
  final List<({ChaoxingCourse course, ChaoxingExam exam})> cxExams;

  final String? todosError;
  final String? cxError;
  final void Function(LmsTodo todo) onOpenTodo;
  final void Function(ChaoxingWork work) onOpenCxWork;
  final void Function(ChaoxingCourse course, ChaoxingExam exam)? onOpenCxExam;

  /// 失败重试（复用页面级刷新）
  final VoidCallback? onRetry;

  /// 仅供测试注入当前时间，验证倒计时按分钟自动刷新。
  final DateTime Function()? now;

  /// 保留这个静态入口给 `WidgetSyncService` 用，实现统一在 [CourseName]。
  static String cleanCourseName(String raw) => CourseName.clean(raw);

  static DateTime? parseTaskDeadline(String raw, {DateTime? now}) =>
      TaskDeadline.parse(raw, now: now);

  @override
  State<LifeTodoCard> createState() => _LifeTodoCardState();
}

class _LifeTodoCardState extends State<LifeTodoCard>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  /// 收起时铺几条
  static const int _collapsedCount = 3;

  bool _expanded = false;
  Timer? _ticker;

  /// 展开进度（0 = 收起，1 = 全展开）。
  ///
  /// 和课程详情的章节卡（`AppDisclosureSection`）同一档参数：时长
  /// [AppMotion.arrowFlip]（收起那一档）、曲线 [AppMotion.arrowFlipCurve]
  /// （easeInOut，两个方向对称）。
  ///
  /// 原来取的是 `quick` + `standard`（easeOut）：正向播前段就冲到九成，
  /// 反向回放同一条曲线时前段几乎不动——同一次点击，展开看着"一下就开"、
  /// 收回看着"慢半拍"。现在两个方向时长和曲线都一样。
  ///
  /// 为什么不用 `ExpansionTile` 本身：它是"收起时子项整块不显示"，而这里
  /// 收起态还要留前 3 条预览，两者语义对不上；但节奏和曲线保持完全一致。
  late final AnimationController _expand = AnimationController(
    vsync: this,
    duration: AppMotion.arrowFlip,
    reverseDuration: AppMotion.arrowFlip,
  );

  late final CurvedAnimation _expandCurve = CurvedAnimation(
    parent: _expand,
    curve: AppMotion.arrowFlipCurve,
    reverseCurve: AppMotion.arrowFlipCurve,
  );

  /// 折叠时第 4 条露出多少（和签到卡"露一小截"同一个意思）
  static const double _peekFraction = 0.5;

  /// 行间距（行与行之间那个 `SizedBox`）
  static const double _rowGap = AppSpace.sm;

  /// 滚动内容的左右留白（跟标题对齐）。
  ///
  /// 上下**不在这里**：那两道白底由卡片自己给（见 build / [_buildBody]），
  /// 滑条因此只覆盖"中间那块滚动模块"，看起来才像在卡片里滑动，而不是滑到
  /// 卡片边缘外面。
  static const EdgeInsets _bodyPadding = EdgeInsets.symmetric(
    horizontal: AppSpace.lg,
  );

  /// 空态 / 错误态的内边距（整段居中，不涉及滚动模块）
  static const EdgeInsets _emptyInset = EdgeInsets.fromLTRB(
    AppSpace.lg,
    AppSpace.sm,
    AppSpace.lg,
    AppSpace.lg,
  );

  /// 行高兜底值：第一帧还没量到时先按它排，下一帧就换成实测值
  static const double _fallbackRowHeight = 65;

  /// 折叠态是个**封顶的滚动视口**，展开就是把这个上限抬到内容全高。
  ///
  /// 不用 `ExpansionTile` 那套"展开把多出来的行塞进来"的原因：滑条要能按
  /// `视口 ÷ 内容` 算长度，就必须始终有一个真的滚动视口。封顶 → 溢出 → 滑条；
  /// 抬到全高 → 溢出归零 → 滑条自己消失（不用另写"展开时隐藏滑条"）。
  final ScrollController _scroll = ScrollController();

  /// 量第一条的行高：折叠视口 = 3 条 + 第 4 条露一截，得知道一条多高
  final GlobalKey _firstRowKey = GlobalKey();

  double _rowHeight = _fallbackRowHeight;
  double _contentHeight = 0;
  bool _animating = false;

  /// 卡片顶边 → 滚动模块顶边 的白边高度（实测，见 [_measureTopBand]）。
  ///
  /// 底部要凑出同样长的白：**一半**给卡片自己的下包边（滚动模块外面），
  /// **一半**给滚动模块的内边距（跟着内容滚）。这样滑到底时，最后一条下面的
  /// 白和第一条上面的白一样高——不然只有卡片包边那一道，上面永远显得更长。
  double _bottomBand = AppSpace.sm * 2;

  /// 卡面（`Stack`）与滚动模块：量白边高度用
  final GlobalKey _rootKey = GlobalKey();
  final GlobalKey _moduleKey = GlobalKey();

  /// 上次量的时候的字号档。系统开大字/无障碍改字号 **不会** 触发
  /// `didUpdateWidget`（widget 还是同一个），只能靠 build 里比对一下。
  double _measuredTextScale = 0;

  /// 外层页面那个滚动视图（挂在卡片上方的第一个 `Scrollable`）。
  ///
  /// 卡片自己是第二个纵向滚动视图：手势竞技场只判给最里层的一个，它滑到两头
  /// 之后**不会**自动把拖动递回页面。所以这里要拿到外层，到边时把位移交给它
  /// （见 [_handOffToPage]），否则手指按在待办卡上时整页既上不去也下不来。
  ///
  /// 在 `build` 里取而不是在拖动回调里取：`Scrollable.maybeOf` 会登记依赖，
  /// 拖动那一帧不属于 build 阶段。
  ScrollableState? _page;

  /// 卡片内滚动模块的物理：Bouncing + 越界上限 + 到边交给外层页面。
  ///
  /// 建一次就复用：`Scrollable` 每次 `applyTo` 都会拷一份物理，回调必须跟着走
  /// （已经在 `AppBoundedBouncePhysics.applyTo` 里处理）。
  late final AppBoundedBouncePhysics _physics = AppBoundedBouncePhysics(
    handoff: _handOffToPage,
    flingHandoff: _handOffFlingToPage,
  );

  /// 卡片滑到头以后，把这一下位移交给外层页面。
  ///
  /// 返回外层**真的接走**的位移：
  ///   * 页面还能往这个方向走 → 交给它（实现见 `forwardScrollToPage`）；
  ///   * 页面也到顶到底了 → 返回 0，卡片自己用那 32/20px 越界回弹给反馈。
  double _handOffToPage(double delta) => forwardScrollToPage(_page, delta);

  /// 松手时的惯性也交给外层页面（拖动交接之后的下一段）。
  ///
  /// 不接的话：手指一松，页面立刻停在原地——"跟手跟到一半断掉"。
  ///
  /// `velocity` 的符号和外层 `goBallistic` 一致（正 = `pixels` 增大），原样传。
  bool _handOffFlingToPage(double velocity) =>
      forwardFlingToPage(_page, velocity);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _expand.addStatusListener(_onExpandStatus);
    _syncTicker();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
  }

  @override
  void didUpdateWidget(covariant LifeTodoCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncTicker();
    if (oldWidget.todos.length != widget.todos.length ||
        oldWidget.cxWorks.length != widget.cxWorks.length ||
        oldWidget.cxExams.length != widget.cxExams.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 后台切回前台时可能已经跨过好几分钟，立刻重算一次倒计时和逾期颜色
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _hasTickingDeadline()) {
      setState(() {});
      _syncTicker();
    }
  }

  DateTime _now() => widget.now?.call() ?? DateTime.now();

  bool _hasTickingDeadline() {
    final now = _now();
    return widget.todos.any(
          (t) => t.deadline != null && !_todoExamExpired(t, now),
        ) ||
        widget.cxWorks.any((w) => !w.finished && !w.expired && w.dueAt != null);
  }

  void _syncTicker() {
    if (!mounted || !_hasTickingDeadline()) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    _ticker ??= Timer.periodic(const Duration(minutes: 1), _onTick);
  }

  void _onTick(Timer _) {
    if (!mounted) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    setState(() {});
    _syncTicker();
  }

  /// 量三件事：第一条的行高、内容总高、模块上方的白边高度。
  ///
  /// 内容总高用 `maxScrollExtent + viewportDimension`——视口封顶、展开、滚动
  /// 到中间都成立，不用去猜。
  ///
  /// "模块上方的白边" = 卡片顶边到滚动模块顶边的距离（标题行 + 上下内边距）。
  /// 底部按它的一半给卡片包边、一半给模块内边距（见 [_bottomBand]），滑到底时
  /// 上下才一样长。
  void _measure() {
    if (!mounted) return;
    final rowBox = _firstRowKey.currentContext?.findRenderObject();
    // 第一条被滚出视口时（懒构建会把它回收掉）**保留上一次的实测值**，别退回兜底值：
    // 数据在滚动位置刷新时 cap 会突然按 65 算，卡片高度跟着塌一下。
    final rowHeight = rowBox is RenderBox && rowBox.hasSize
        ? rowBox.size.height
        : _rowHeight;
    var contentHeight = _contentHeight;
    if (_scroll.hasClients) {
      final position = _scroll.position;
      contentHeight = position.maxScrollExtent + position.viewportDimension;
    }
    final band = _measureTopBand();
    if ((rowHeight - _rowHeight).abs() > 0.5 ||
        (contentHeight - _contentHeight).abs() > 0.5 ||
        (band - _bottomBand).abs() > 0.5) {
      setState(() {
        _rowHeight = rowHeight;
        _contentHeight = contentHeight;
        _bottomBand = band;
      });
    }
  }

  /// 卡片顶边 → 滚动模块顶边 的距离（= 标题那块白边）。
  ///
  /// 实测而不是写死：标题可能是两行、字号也可能放大。
  double _measureTopBand() {
    final rootBox = _rootKey.currentContext?.findRenderObject();
    final moduleBox = _moduleKey.currentContext?.findRenderObject();
    if (rootBox is! RenderBox || moduleBox is! RenderBox) return _bottomBand;
    final offset = moduleBox.localToGlobal(Offset.zero, ancestor: rootBox);
    // 上限 56：标题两行 + 内边距也就这个量级，再多就不像"包边"了
    return offset.dy.clamp(0.0, 56.0);
  }

  void _onExpandStatus(AnimationStatus status) {
    final animating =
        status == AnimationStatus.forward || status == AnimationStatus.reverse;
    if (animating != _animating) setState(() => _animating = animating);
    // 动画停稳后再量一次：展开态的视口就等于内容高，这时量出来的才是准数；
    // 下一次收起从 null 切回 lerp 时不会因为陈旧值跳一帧（那就是"闪烁"）
    if (!animating) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
  }

  /// 视口高度上限。null = 不限高（展开完成，视口等于内容，没有溢出了）。
  double? _viewportCap() {
    if (_expand.isCompleted) return null;
    final peekRows = _collapsedCount * (_rowHeight + _rowGap);
    final collapsed = peekRows + _rowHeight * _peekFraction;
    final full = _contentHeight;
    // 还没量到 / 本来就装得下：上限就是折叠高度，内容自然撑不满
    if (full <= collapsed) return collapsed;
    return collapsed + (full - collapsed) * _expandCurve.value;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _ticker = null;
    _expand.removeStatusListener(_onExpandStatus);
    _expandCurve.dispose();
    _scroll.dispose();
    _expand.dispose();
    super.dispose();
  }

  /// 展开/收起：系统开了「移除动画」就直接跳到终态。
  void _toggle() {
    final next = !_expanded;
    setState(() => _expanded = next);
    // 两个方向都复位滚动位置：展开后内容还停在半路的话，卡片一边长高一边
    // 从第 4~5 条开始露，看着像跳了一下
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (AppMotion.reduce(context)) {
      _expand.value = next ? 1 : 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    } else if (next) {
      _expand.forward();
    } else {
      _expand.reverse();
    }
  }

  static String _ddlCountdown(DateTime? deadline, {DateTime? now}) =>
      TaskDeadline.remainingLabel(deadline, now: now);

  /// 把「剩余 3 天 / 剩余 12 小时」换成排序用的近似截止时间。
  ///
  /// 学习通考试只给一句倒计时文本，没有绝对时间；只用来排序，不显示。
  static DateTime? _remainingDeadline(String remaining) {
    final match = RegExp(r'(\d+)\s*天').firstMatch(remaining);
    if (match != null) {
      return DateTime.now().add(
        Duration(days: int.tryParse(match.group(1)!) ?? 0),
      );
    }
    final hours = RegExp(r'(\d+)\s*小时').firstMatch(remaining);
    if (hours != null) {
      return DateTime.now().add(
        Duration(hours: int.tryParse(hours.group(1)!) ?? 0),
      );
    }
    return null;
  }

  static Color _urgencyColor(BuildContext context, Duration? diff) {
    final p = context.palette;
    if (diff == null) return p.textSecondary;
    if (diff.isNegative || diff.inHours < 24) return p.danger;
    if (diff.inDays < 3) return p.warning;
    return p.textSecondary;
  }

  /// 学习通考试：已结束 / 已过期的不该出现在待办里。
  ///
  /// 接口只给「状态 + 倒计时」两段文本，没有绝对时间：状态里能看出"已结束"的
  /// 直接判过期；否则用 [_remainingDeadline] 把倒计时折成时间再比。
  static bool _cxExamExpired(ChaoxingExam exam, DateTime now) {
    final status = exam.status;
    final remaining = exam.remaining;
    if (status.contains('已结束') || status.contains('已过期')) return true;
    if (remaining.contains('已结束') || remaining.contains('已过期')) {
      return true;
    }
    final deadline = _remainingDeadline(remaining);
    return deadline != null && deadline.isBefore(now);
  }

  /// 一网畅学：只过滤**过期考试**；作业过期仍要显示（"已截止"本身是信息）。
  static bool _todoExamExpired(LmsTodo todo, DateTime now) =>
      todo.type == 'exam' &&
      todo.deadline != null &&
      todo.deadline!.isBefore(now);

  static Color _ddlColor(
    BuildContext context,
    DateTime? deadline, {
    required DateTime now,
  }) => _urgencyColor(context, deadline?.difference(now));

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // 外层页面（待办卡所在的那个列表）。拖动回调里要用它交接滚动，见 [_handOffToPage]。
    _page = Scrollable.maybeOf(context);
    final now = _now();
    final cxActive = widget.cxWorks
        .where((w) => !w.finished && !w.expired)
        .length;
    // 过期的考试不算"待办"：学习通按状态/倒计时判断，一网畅学按类型+截止时间
    final cxExamActive = widget.cxExams
        .where((e) => !_cxExamExpired(e.exam, now))
        .length;
    final todoActive = widget.todos
        .where((t) => !_todoExamExpired(t, now))
        .length;
    final total = cxActive + todoActive + cxExamActive;
    final collapsible = total > _collapsedCount;
    // 系统开了「移除动画」时两个方向都退化成 0ms（和箭头同一档门控）
    final style = AppMotion.disclosure(context);
    final duration = style.duration ?? AppMotion.arrowFlip;
    final reverseDuration = style.reverseDuration ?? duration;
    if (_expand.duration != duration ||
        _expand.reverseDuration != reverseDuration) {
      _expand.duration = duration;
      _expand.reverseDuration = reverseDuration;
    }

    // 字号变了：行高和内容高的实测值都作废，下一帧重量一遍（折叠上限是按
    // 实测行高算的，沿用旧值就会"少露/多露半条"）
    final textScale = MediaQuery.textScalerOf(context).scale(1);
    if (textScale != _measuredTextScale) {
      _measuredTextScale = textScale;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }

    return AppCard(
      // 内边距交给里面的 Padding：右上角那颗 44dp 的箭头要压在卡片的角上，
      // 而且滚动视口要贴到卡片右边，滑条才能沿卡片边缘画
      padding: EdgeInsets.zero,
      // 圆角裁剪：滑条画到卡片边上，超出圆角的那一截被切掉（和章节面板一致）
      clipBehavior: Clip.antiAlias,
      child: Stack(
        // 量的基准：卡片内框（AppCard 的 padding 是 0，所以 Stack 顶边 == 卡片顶边）
        key: _rootKey,
        children: <Widget>[
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                // 底部留 8：这是"滚动模块"上面那道白底（下面那道在 _buildBody 里），
                // 上下两道把中间的滚动区裹住，滑条只在中间这一段走
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.lg,
                  AppSpace.lg,
                  AppSpace.sm,
                ),
                // 标题行**不再是按钮**：展开入口只剩右上角那颗箭头。
                // 之前整行可点，标题看着像"点了会进待办列表"、实际只是展开，
                // 两件事挤在同一个热区里。
                child: Padding(
                  // 给右上角的热区让位（按钮压在卡片上，比内容框多出 16）
                  padding: EdgeInsets.only(
                    right: collapsible
                        ? AppChevronButton.hitSize - AppSpace.lg
                        : 0,
                  ),
                  child: AppCardTitle(
                    '待办事项',
                    icon: Icons.assignment_outlined,
                    count: '$total 项',
                  ),
                ),
              ),
              _buildBody(context, now),
            ],
          ),
          if (collapsible)
            Positioned(
              top: 0,
              right: 0,
              // 没有按压柔光、没有缩放：点击反馈就是这颗箭头的翻转。
              // 热区 44dp，所以"只能点右上角"也够手指点得到。
              child: AppChevronButton(
                open: _expanded,
                onTap: _toggle,
                tooltip: _expanded ? '收起待办' : '展开全部 $total 项待办',
                color: p.textSecondary,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildBody(BuildContext context, DateTime now) {
    final items =
        <
          ({
            String id,
            String title,
            String course,
            String source,
            String typeLabel,
            DateTime? deadline,
            String deadlineText,
            VoidCallback onTap,
          })
        >[];

    for (final t in widget.todos) {
      if (_todoExamExpired(t, now)) continue;
      items.add((
        id: 'tron_${t.id}',
        title: t.title,
        course: LifeTodoCard.cleanCourseName(t.courseName),
        source: '一网畅学',
        typeLabel: t.typeLabel,
        deadline: t.deadline,
        deadlineText: _ddlCountdown(t.deadline, now: now),
        onTap: () => widget.onOpenTodo(t),
      ));
    }

    for (final w in widget.cxWorks) {
      if (w.finished || w.expired) continue;
      final dt = w.dueAt;
      items.add((
        id: 'cx_${w.workId}',
        title: w.title,
        course: LifeTodoCard.cleanCourseName(w.courseName),
        source: '学习通',
        typeLabel: '作业',
        deadline: dt,
        deadlineText: dt != null ? _ddlCountdown(dt, now: now) : w.deadline,
        onTap: () => widget.onOpenCxWork(w),
      ));
    }

    // 学习通考试：状态（待考/已结束）+ 剩余时间都由接口给，这里只做排序
    for (final e in widget.cxExams) {
      if (_cxExamExpired(e.exam, now)) continue;
      final onOpen = widget.onOpenCxExam;
      final remaining = e.exam.remaining;
      items.add((
        id: 'cxexam_${e.course.courseId}_${e.exam.id}',
        title: e.exam.title,
        course: LifeTodoCard.cleanCourseName(e.course.name),
        source: '学习通',
        typeLabel: '考试',
        deadline: _remainingDeadline(remaining),
        deadlineText: remaining.isNotEmpty
            ? remaining
            : (e.exam.status.isEmpty ? '' : e.exam.status),
        onTap: onOpen == null ? () {} : () => onOpen(e.course, e.exam),
      ));
    }

    items.sort((a, b) {
      if (a.deadline == null && b.deadline == null) return 0;
      if (a.deadline == null) return 1;
      if (b.deadline == null) return -1;
      return a.deadline!.compareTo(b.deadline!);
    });

    if (items.isEmpty) {
      final err = widget.todosError ?? widget.cxError;
      // 「取不到」和「没有」必须分开：错误态带重试，空态才是「暂无」
      return Padding(
        padding: _emptyInset,
        child: Center(
          child: err != null
              ? AsyncStateView(
                  compact: true,
                  error: err,
                  onRetry: widget.onRetry,
                )
              : const AsyncStateView(compact: true, emptyText: '暂无待办作业'),
        ),
      );
    }

    // 底部那一道白只放在**卡片**上（模块里面不再垫白）：模块自己留白会让人
    // 以为"滚动区里还有内容"，滑到头才发现是空白。高度只取顶部白边的一半——
    // 和顶部一样高会显得卡片底下拖着一大块空。
    final bottomBand = _bottomBand / 2;

    // 滚动壳直接用全站那一个（`AppScrollList`），这里只负责"上限"：
    //   * `shrinkWrap: true`：先按内容量身高，再由外面那个 `ConstrainedBox` 封顶；
    //   * `AppBoundedBouncePhysics`：和全站同一套 Bouncing 手感（内容跟手、滑条
    //     离线、松手回弹），但越界最多 32/20px——卡片视口只有 ~250px，无线越界会
    //     露出将近半屏白，像"掉下去"；
    //   * 同一个物理还负责**到边交接**：卡片滑到两头之后，剩下的拖动交给外层页面
    //     （[_handOffToPage]），不然手指落在卡片上时整页滚不动，就是"被锁住"；
    //   * 动画期间禁拖，避免视口一边长一边能滚。
    //
    // **滚动视图是 `AnimatedBuilder` 的 child**：每帧只换外面那个 `ConstrainedBox`，
    // `AppScrollList` 一个实例都不重新构造——之前滚动子树写在 builder 里，
    // 每帧都换一份，滚动位置和滑条跟着重算，看着就是"模块在闪"。
    return Padding(
      key: _moduleKey,
      padding: EdgeInsets.only(bottom: bottomBand),
      child: AnimatedBuilder(
        animation: _expandCurve,
        child: AppScrollList(
          controller: _scroll,
          padding: _bodyPadding,
          shrinkWrap: true,
          separator: const SizedBox(height: _rowGap),
          physics: _animating ? const NeverScrollableScrollPhysics() : _physics,
          itemCount: items.length,
          itemBuilder: (context, i) => i == 0
              ? KeyedSubtree(
                  key: _firstRowKey,
                  child: _todoRow(context, items[i], now),
                )
              : _todoRow(context, items[i], now),
        ),
        builder: (context, child) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: _viewportCap() ?? double.infinity,
          ),
          child: child,
        ),
      ),
    );
  }

  Widget _todoRow(
    BuildContext context,
    ({
      String id,
      String title,
      String course,
      String source,
      String typeLabel,
      DateTime? deadline,
      String deadlineText,
      VoidCallback onTap,
    })
    item,
    DateTime now,
  ) {
    final p = context.palette;
    final isTron = item.source == '一网畅学';
    final isExam = item.typeLabel == '考试';
    // 整行（含内边距）都是"打开作业"的热区。行的视觉范围 = 可点范围。
    //
    // 展开入口只留右上角那颗箭头（见 build）：标题行、行间空隙、底部留白
    // 点了都没有反应。
    return Container(
      // 行级 key：测试要量"行"的实际矩形（文字矩形比行小一圈，用它算空隙会
      // 落回行内部，结论正好反过来）
      key: ValueKey<String>('todo-row-${item.id}'),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: AppPressable(
        borderRadius: BorderRadius.circular(AppRadius.md),
        tooltip: '打开${item.typeLabel}：${item.title}',
        // **必须 manual**：默认的 `longPress` 会在按住 500ms 后赢下手势竞技场，
        // 于是"按住作业行再上下拖"完全滚不动（只有行上有 Tooltip，空白处正常）。
        // 悬停提示照旧，长按不再抢拖动。
        tooltipTriggerMode: TooltipTriggerMode.manual,
        onTap: item.onTap,
        builder: (context, pressed) => PressScaleContent(
          pressed: pressed,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.md,
              vertical: AppSpace.md,
            ),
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
                          fontSize: AppType.body,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      Row(
                        children: <Widget>[
                          AppTag(
                            item.source,
                            color: isTron ? p.info : p.usstRedText,
                            background: isTron ? p.infoBg : p.redTintBg,
                            dense: true,
                          ),
                          // 「考试」单独标出来：它比作业更该被看见。
                          // 作业不标——来源 + 课程名已经够，多一个标签反而挤。
                          if (isExam) ...<Widget>[
                            const SizedBox(width: AppSpace.xs),
                            AppTag(
                              '考试',
                              color: p.warningText,
                              background: p.warningBg,
                              dense: true,
                            ),
                          ],
                          const SizedBox(width: AppSpace.tight),
                          Expanded(
                            child: Text(
                              item.course,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: AppType.caption1,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (item.deadlineText.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: AppSpace.sm),
                    child: Text(
                      item.deadlineText,
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        fontWeight: FontWeight.w600,
                        color: _ddlColor(context, item.deadline, now: now),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
