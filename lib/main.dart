import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;

import 'app_theme.dart';
import 'app_palette.dart';
import 'app_tokens.dart';
import 'widgets/app_motion.dart';
import 'widgets/app_navigator_observer.dart';
import 'widgets/app_pressable.dart';
import 'widgets/app_routes.dart';
import 'widgets/desktop_title_bar.dart';
import 'data/auth/jwgl_auth.dart';
import 'data/app_appearance.dart';
import 'data/attachment_cache.dart';
import 'data/cache_store.dart';
import 'data/calendar/calendar_service.dart';
import 'data/chaoxing/chaoxing_client.dart';
import 'data/internal/internal_settings.dart';
import 'data/lms/todo_api.dart';
import 'data/map_focus.dart';
import 'data/notice_source.dart';
import 'pages/about_page.dart';
import 'pages/chaoxing_homework_page.dart';
import 'pages/home_page.dart';
import 'pages/homework_page.dart';
import 'pages/settings_page.dart';
import 'pages/tron_exam_detail_page.dart';
import 'pages/update_page.dart';
import 'services/desktop_font_loader.dart';
import 'services/reminder_service.dart';
import 'services/rollcall_monitor.dart';
import 'services/update_service.dart';
import 'services/widget_sync_service.dart';
import 'data/jwc/course_repository.dart';

import 'package:home_widget/home_widget.dart';

import 'pages/life_page.dart';
import 'pages/map_page.dart';
import 'pages/forum_page.dart';
import 'pages/profile_page.dart';
import 'pages/today_page.dart';
import 'widgets/usst_today_icon.dart';
import 'widgets/lazy_indexed_stack.dart';

/// 全局导航 key：点通知时要能从任意位置跳转。
final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

/// Decode the same task snapshot that the background widget published.
Map<String, dynamic> todoTargetFromWidgetUri(Uri uri) => <String, dynamic>{
  ...uri.queryParameters,
  'kind': uri.queryParameters['kind'] ?? 'tron',
  'id': int.tryParse(uri.queryParameters['id'] ?? '') ?? 0,
  'courseId': int.tryParse(uri.queryParameters['courseId'] ?? '') ?? 0,
  'type': uri.queryParameters['type'] ?? 'homework',
  'expired': uri.queryParameters['expired'] == 'true',
};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await DesktopFontLoader.loadIfAvailable();
  await CalendarService.instance.load();
  // 内部模式配置要在首帧前读好，否则「我的」页的入口会闪一下
  await InternalMode.instance.ensureLoaded();
  // 主题模式同理：首帧就读好，避免先按浅色画一帧再跳成深色
  await AppAppearance.instance.ensureLoaded();
  // 本地学号首帧前预读，避免课表/校园页在 restore() 返回前闪「未登录」
  await JwglAuth.instance.preloadSavedAccount();
  runApp(const CampusApp());
  // 启动后在后台静默同步一次作业提醒（不阻塞首屏，6 小时内不会重复跑）
  unawaited(ReminderService.instance.syncInBackground());
  unawaited(WidgetSyncService.instance.syncTodayWidget());
  // 内部模式开了签到监控才会真正起定时器，否则直接返回
  unawaited(RollcallMonitor.instance.syncWithSettings());
  // 磁盘缓存没人删就会一直占着：按学期/账号累加的旧 JSON、下载过的附件。
  // 启动后后台清一次（过期 30 天的 JSON、14 天的附件），不阻塞首屏。
  unawaited(CacheStore.enforceRetention());
  unawaited(AttachmentCache.trim());
}

class _LitangMaterialLocalizations extends DefaultMaterialLocalizations {
  const _LitangMaterialLocalizations();

  static const LocalizationsDelegate<MaterialLocalizations> delegate =
      _LitangMaterialLocalizationsDelegate();

  @override
  String get backButtonTooltip => '返回';
}

class _LitangMaterialLocalizationsDelegate
    extends LocalizationsDelegate<MaterialLocalizations> {
  const _LitangMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      Future<MaterialLocalizations>.value(const _LitangMaterialLocalizations());

  @override
  bool shouldReload(_LitangMaterialLocalizationsDelegate old) => false;
}

class CampusApp extends StatelessWidget {
  const CampusApp({super.key});

  @override
  Widget build(BuildContext context) {
    // 主题模式变化时整棵树重建：MaterialApp 的 themeMode 是构造参数，
    // 不重建不会切换。
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        AppAppearance.instance.mode,
        AppAppearance.instance.lightAccent,
        AppAppearance.instance.darkAccent,
      ]),
      builder: (context, _) {
        final appearance = AppAppearance.instance;
        final mode = appearance.mode.value;
        return MaterialApp(
          title: '理堂',
          debugShowCheckedModeBanner: false,
          navigatorKey: appNavigatorKey,
          theme: AppTheme.light(
            palette: AppPalette.lightWithAccent(appearance.lightAccent.value),
          ),
          darkTheme: AppTheme.dark(
            palette: AppPalette.darkWithAccent(appearance.darkAccent.value),
          ),
          themeMode: mode.themeMode,
          scrollBehavior: AppTheme.scrollBehavior(),
          // 跳转时收掉键盘：否则从内页返回时，上一页的输入框会把焦点抢回来、
          // 键盘又弹出来（详见 DismissKeyboardObserver 的注释）
          navigatorObservers: <NavigatorObserver>[DismissKeyboardObserver()],
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            _LitangMaterialLocalizations.delegate,
            DefaultWidgetsLocalizations.delegate,
          ],
          builder: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows
              ? (context, child) =>
                    DesktopWindowFrame(child: child ?? const SizedBox.shrink())
              : null,
          home: const RootScaffold(),
        );
      },
    );
  }
}

/// 底部五 Tab 骨架：信息 / 校园 / 今日 / 理评 / 我的
/// 小组件静默后台刷新回调（由 Android HomeWidgetBackgroundWorker / WorkManager 调用）
@pragma('vm:entry-point')
Future<void> backgroundWidgetCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri?.host == 'refresh' || uri?.toString().contains('refresh') == true) {
    await WidgetSyncService.instance.syncTodayWidget(
      forceWeather: true,
      awaitWeather: true,
    );
  }
}

class RootScaffold extends StatefulWidget {
  const RootScaffold({super.key});

  @override
  State<RootScaffold> createState() => _RootScaffoldState();
}

class _RootScaffoldState extends State<RootScaffold>
    with WidgetsBindingObserver {
  int _index = 2;
  StreamSubscription<Uri?>? _widgetSubscription;
  bool _keyHandlerAttached = false;

  static bool _checkedUpdate = false;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
    }
    CourseRepository.changes.addListener(_courseCacheChanged);
    unawaited(
      JwglAuth.instance.restore().catchError((Object error) {
        debugPrint('[auth] 恢复登录失败：$error');
      }),
    );
    WidgetsBinding.instance.addObserver(this);
    MapFocus.target.addListener(_onMapFocus);
    ReminderService.pendingTarget.addListener(_onReminderTap);
    if (WidgetSyncService.isSupported) {
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_handleWidgetUri);
      _widgetSubscription = HomeWidget.widgetClicked.listen(_handleWidgetUri);
      HomeWidget.registerInteractivityCallback(backgroundWidgetCallback);
    }
    // App 是被通知点开的：首帧之后补一次跳转
    if (ReminderService.pendingTarget.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onReminderTap());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (_checkedUpdate || !mounted) return;
      _checkedUpdate = true;
      if (!UpdateService.isSupported) return;
      final info = await UpdateService.check();
      if (info != null && mounted) {
        await showUpdateDialog(
          context,
          info,
          startup: true,
          mandatory: info.mandatory,
        );
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(WidgetSyncService.instance.syncTodayWidget());
      RollcallMonitor.instance.onAppResumed();
      setState(() {});
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      // 前台监控只在 App 可见时跑，锁屏/切后台就停，避免无谓的请求
      RollcallMonitor.instance.onAppPaused();
    }
  }

  @override
  void dispose() {
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    }
    CourseRepository.changes.removeListener(_courseCacheChanged);
    WidgetsBinding.instance.removeObserver(this);
    MapFocus.target.removeListener(_onMapFocus);
    ReminderService.pendingTarget.removeListener(_onReminderTap);
    _widgetSubscription?.cancel();
    super.dispose();
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    if (FocusManager.instance.primaryFocus?.context?.widget is EditableText) {
      return false;
    }
    final nav = appNavigatorKey.currentState;
    if (nav != null && nav.canPop()) {
      unawaited(nav.maybePop());
      return true;
    }
    return false;
  }

  void _courseCacheChanged() {
    unawaited(WidgetSyncService.instance.syncTodayWidget());
  }

  void _onMapFocus() {
    if (!kMapFeatureEnabled) {
      MapFocus.consume();
      return;
    }
    final target = MapFocus.target.value;
    if (target != null && mounted) {
      Navigator.of(context).push(appRoute<void>((_) => const MapPage()));
    }
  }

  /// 点了提醒通知：直接跳到对应作业详情。
  void _onReminderTap() {
    final target = ReminderService.pendingTarget.value;
    if (target == null || !mounted) return;
    ReminderService.pendingTarget.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final page = _pageForReminder(target);
      if (page == null) return;
      Navigator.of(context).push(appRoute<void>((_) => page));
    });
  }

  /// 点击桌面小组件深层链接：跳转到对应作业或课表
  void _handleWidgetUri(Uri? uri) {
    if (uri == null || !mounted) return;
    if (uri.scheme == 'litang') {
      if (uri.host == 'todo') {
        final target = todoTargetFromWidgetUri(uri);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final page = _pageForReminder(target);
          if (page != null) {
            Navigator.of(context).push(appRoute<void>((_) => page));
          }
        });
      } else if (uri.host == 'schedule') {
        if (_index != 2 && mounted) {
          setState(() => _index = 2);
        }
      } else if (uri.host == 'refresh') {
        unawaited(
          WidgetSyncService.instance.syncTodayWidget(forceWeather: true),
        );
      }
    }
  }

  Widget? _pageForReminder(Map<String, dynamic> target) {
    switch ('${target['kind']}') {
      case 'tron':
        final id = (target['id'] as num?)?.toInt() ?? 0;
        if (id <= 0) return null;
        final type = '${target['type'] ?? ''}';
        final courseId = (target['courseId'] as num?)?.toInt() ?? 0;
        final title = '${target['title'] ?? ''}';
        final courseName = '${target['courseName'] ?? ''}';
        if (type == 'exam' || type == 'quiz') {
          return TronExamDetailPage(
            courseId: courseId.toString(),
            examId: id,
            courseName: courseName,
          );
        }
        return HomeworkPage(
          todo: LmsTodo(
            id: id,
            courseId: courseId,
            title: title,
            courseName: courseName,
            type: type.isEmpty ? 'homework' : type,
            deadline: null,
          ),
        );
      case 'cx':
        final taskUrl = '${target['taskUrl'] ?? ''}';
        if (taskUrl.isEmpty) return null;
        return ChaoxingHomeworkPage(
          work: ChaoxingWork(
            workId: '${target['workId'] ?? ''}',
            title: '${target['title'] ?? ''}',
            courseName: '${target['courseName'] ?? ''}',
            statusText: '${target['statusText'] ?? ''}',
            deadline: '${target['deadline'] ?? ''}',
            fetchedAt: DateTime.tryParse('${target['fetchedAt'] ?? ''}'),
            deadlineAt: DateTime.tryParse('${target['deadlineAt'] ?? ''}'),
            expired: target['expired'] == true,
            taskUrl: taskUrl,
          ),
        );
      default:
        return null;
    }
  }

  /// 页面只构建一次；首页在这里注入真实数据源，页面本身仍可单独注入演示数据。
  static final List<Widget> _pages = [
    HomePage(source: RemoteNoticeSource()),
    const LifePage(),
    const TodayPage(),
    const ForumPage(),
    const ProfilePage(),
  ];

  @override
  Widget build(BuildContext context) {
    final rawStack = LazyIndexedStack(index: _index, children: _pages);
    final stack = AppMotion.isDesktop
        ? SelectionArea(child: rawStack)
        : rawStack;
    return LayoutBuilder(
      builder: (context, constraints) {
        if (AppDesktopNavRail.isActiveForWidth(constraints.maxWidth)) {
          return Scaffold(
            body: Row(
              children: <Widget>[
                AppDesktopNavRail(
                  index: _index,
                  onSelected: (i) => setState(() => _index = i),
                ),
                Expanded(child: stack),
              ],
            ),
          );
        }
        return Scaffold(
          body: stack,
          bottomNavigationBar: AppBottomNav(
            index: _index,
            onSelected: (i) => setState(() => _index = i),
          ),
        );
      },
    );
  }
}

/// 底部五个 tab。
///
/// 皮肤（选中色、字号、高度、有没有药丸指示器）全在 `aNavigationBarTheme` 里，
/// 这里只描述「有哪几个 tab」。
class AppBottomNav extends StatelessWidget {
  const AppBottomNav({
    super.key,
    required this.index,
    required this.onSelected,
  });

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return DecoratedBox(
      // 顶部 0.6px 细线：白栏压在浅灰页面上，只靠颜色差会显得"浮着"，
      // iOS 的 tab bar 同样是一条 hairline 收边。
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.border, width: 0.6)),
      ),
      child: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: onSelected,
        destinations: const <NavigationDestination>[
          NavigationDestination(
            icon: Icon(Icons.feed_outlined),
            selectedIcon: Icon(Icons.feed),
            label: '信息',
          ),
          NavigationDestination(
            // 原来是自绘的思晏堂剪影，尖顶 + 坡屋顶 + 黑门窗，缩到 24px 容易看成鬼屋；
            // 换回 Material 的柱廊建筑，和「信息 / 理评 / 我的」同一套线框风格。
            icon: Icon(Icons.account_balance_outlined),
            selectedIcon: Icon(Icons.account_balance),
            label: '校园',
          ),
          NavigationDestination(
            icon: UsstTodayNavIcon(selected: false),
            selectedIcon: UsstTodayNavIcon(selected: true),
            label: '今日',
          ),
          NavigationDestination(
            icon: Icon(Icons.rate_review_outlined),
            selectedIcon: Icon(Icons.rate_review),
            label: '理评',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person),
            label: '我的',
          ),
        ],
      ),
    );
  }
}

/// 桌面宽屏（>= 720dp）左侧现代图标导航栏：无文字标签、圆角方块悬停态、底部固定设置/关于。
class AppDesktopNavRail extends StatelessWidget {
  const AppDesktopNavRail({
    super.key,
    required this.index,
    required this.onSelected,
  });

  static const double wideBreakpoint = 720;

  static bool isActiveForWidth(double width) => width >= wideBreakpoint;

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Container(
      width: 56,
      decoration: BoxDecoration(
        color: p.card,
        border: Border(right: BorderSide(color: p.border, width: 0.6)),
      ),
      child: Column(
        children: <Widget>[
          const SizedBox(height: AppSpace.sm),
          _NavRailItem(
            tooltip: '信息',
            selected: index == 0,
            icon: Icons.feed_outlined,
            selectedIcon: Icons.feed,
            onTap: () => onSelected(0),
          ),
          _NavRailItem(
            tooltip: '校园',
            selected: index == 1,
            icon: Icons.account_balance_outlined,
            selectedIcon: Icons.account_balance,
            onTap: () => onSelected(1),
          ),
          _NavRailItem(
            tooltip: '今日',
            selected: index == 2,
            customIcon: UsstTodayNavIcon(selected: index == 2, size: 22),
            onTap: () => onSelected(2),
          ),
          _NavRailItem(
            tooltip: '理评',
            selected: index == 3,
            icon: Icons.rate_review_outlined,
            selectedIcon: Icons.rate_review,
            onTap: () => onSelected(3),
          ),
          _NavRailItem(
            tooltip: '我的',
            selected: index == 4,
            icon: Icons.person_outline,
            selectedIcon: Icons.person,
            onTap: () => onSelected(4),
          ),
          const Spacer(),
          const Divider(indent: AppSpace.md, endIndent: AppSpace.md, height: 1),
          const SizedBox(height: AppSpace.xs),
          _NavRailItem(
            tooltip: '设置',
            selected: false,
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            onTap: () =>
                Navigator.of(context)
                    .push(appRoute<void>((_) => const SettingsPage())),
          ),
          _NavRailItem(
            tooltip: '关于',
            selected: false,
            icon: Icons.info_outline,
            selectedIcon: Icons.info,
            onTap: () =>
                Navigator.of(context)
                    .push(appRoute<void>((_) => const AboutPage())),
          ),
          const SizedBox(height: AppSpace.sm),
        ],
      ),
    );
  }
}

class _NavRailItem extends StatelessWidget {
  const _NavRailItem({
    required this.tooltip,
    required this.selected,
    required this.onTap,
    this.icon,
    this.selectedIcon,
    this.customIcon,
  });

  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? selectedIcon;
  final Widget? customIcon;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = selected ? p.usstRedText : p.textSecondary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpace.xxs),
      child: Stack(
        alignment: Alignment.center,
        children: <Widget>[
          if (selected)
            Positioned(
              left: 0,
              child: Container(
                width: 3,
                height: 18,
                decoration: BoxDecoration(
                  color: p.usstRed,
                  borderRadius: BorderRadius.circular(AppRadius.hairline),
                ),
              ),
            ),
          AppPressable(
            tooltip: tooltip,
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: onTap,
            child: Container(
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? p.redTint : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: customIcon != null
                  ? IconTheme(
                      data: IconThemeData(color: fg, size: 22),
                      child: customIcon!,
                    )
                  : Icon(
                      selected ? (selectedIcon ?? icon) : icon,
                      size: 22,
                      color: fg,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
