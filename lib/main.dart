import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/gestures.dart' show kBackMouseButton;
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart'
    show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_theme.dart';
import 'app_palette.dart';
import 'app_skin.dart';
import 'app_tokens.dart';
import 'widgets/app_layout.dart';
import 'widgets/app_motion.dart';
import 'widgets/app_navigator_observer.dart';
import 'widgets/app_pressable.dart';
import 'widgets/app_routes.dart';
import 'widgets/app_toast.dart';
import 'widgets/desktop_title_bar.dart';
import 'widgets/exam_detail_sheet.dart';
import 'widgets/legal_documents.dart';
import 'data/auth/jwgl_auth.dart';
import 'data/app_appearance.dart';
import 'data/attachment_cache.dart';
import 'data/cache_store.dart';
import 'data/calendar/calendar_service.dart';
import 'data/campus_places.dart';
import 'data/chaoxing/chaoxing_client.dart';
import 'data/desktop_window_prefs.dart';
import 'data/ext/ext_models.dart';
import 'data/internal/internal_settings.dart';
import 'data/legal_consent.dart';
import 'data/lms/todo_api.dart';
import 'data/map_focus.dart';
import 'data/notice_source.dart';
import 'pages/about_page.dart';
import 'pages/chaoxing_homework_page.dart';
import 'pages/ext/ext_icon_registry.dart';
import 'pages/ext/ext_native_view.dart';
import 'pages/ext/ext_view_page.dart';
import 'pages/home_page.dart';
import 'pages/homework_page.dart';
import 'pages/settings_page.dart';
import 'pages/tron_exam_detail_page.dart';
import 'pages/update_page.dart';
import 'services/desktop_font_loader.dart';
import 'services/ext/ext_host.dart';
import 'services/reminder_service.dart';
import 'services/schedule_export_service.dart';
import 'services/update_service.dart';
import 'services/widget_sync_service.dart';
import 'data/jwc/course_repository.dart';

import 'package:home_widget/home_widget.dart';

import 'pages/life_page.dart';
import 'pages/map_page.dart';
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
  // 首帧前仅并发等待首屏必需项（主题、校历、预读学号、桌面字体）
  await Future.wait<void>(<Future<void>>[
    DesktopFontLoader.loadIfAvailable(),
    CalendarService.instance.load(),
    AppAppearance.instance.ensureLoaded(),
    LegalConsent.instance.ensureLoaded(),
    JwglAuth.instance.preloadSavedAccount(),
  ]);
  runApp(const CampusApp());
  // 首帧后异步读内部测试开关、加载扩展与刷新小组件
  unawaited(InternalMode.instance.ensureLoaded());
  unawaited(ExtHost.instance.bootstrap());
  ScheduleExportService.instance.onScheduleUpdated = (reason) =>
      ExtHost.instance.notifyScheduleUpdated(reason: reason);
  unawaited(ScheduleExportService.instance.ensureLoadedAndListen());
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    unawaited(
      DesktopWindowPrefs.instance.ensureLoaded().then(
        (_) => DesktopTitleBar.setMinimizeToTray(
          DesktopWindowPrefs.instance.minimizeToTray.value,
        ),
      ),
    );
  }
  unawaited(WidgetSyncService.instance.syncTodayWidget());
  // 低优先级后台维护任务错峰 2 秒启动，不与冷启动首屏争抢 IO / 网络
  Future<void>.delayed(const Duration(seconds: 2), () {
    unawaited(ReminderService.instance.syncInBackground());
    unawaited(CacheStore.enforceRetention());
    unawaited(AttachmentCache.trim());
  });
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

class CampusApp extends StatefulWidget {
  const CampusApp({super.key});

  @override
  State<CampusApp> createState() => _CampusAppState();
}

class _CampusAppState extends State<CampusApp> {
  late Object _themeSignature;
  late ThemeData _lightTheme;
  late ThemeData _darkTheme;
  late ThemeMode _themeMode;

  @override
  void initState() {
    super.initState();
    _rebuildThemes();
    AppAppearance.instance.mode.addListener(_onThemeInputsChanged);
    AppAppearance.instance.lightAccent.addListener(_onThemeInputsChanged);
    AppAppearance.instance.darkAccent.addListener(_onThemeInputsChanged);
    AppAppearance.instance.skinId.addListener(_onThemeInputsChanged);
    ExtHost.instance.records.addListener(_onThemeInputsChanged);
  }

  @override
  void dispose() {
    AppAppearance.instance.mode.removeListener(_onThemeInputsChanged);
    AppAppearance.instance.lightAccent.removeListener(_onThemeInputsChanged);
    AppAppearance.instance.darkAccent.removeListener(_onThemeInputsChanged);
    AppAppearance.instance.skinId.removeListener(_onThemeInputsChanged);
    ExtHost.instance.records.removeListener(_onThemeInputsChanged);
    super.dispose();
  }

  Object _computeThemeSignature() {
    final appearance = AppAppearance.instance;
    final skinId = appearance.skinId.value;
    final pluginId = parseExtSkinPluginId(skinId);
    (String, String)? activeExtThemeKey;
    if (pluginId != null) {
      final rec = ExtHost.instance.findActiveThemeRecord(pluginId);
      if (rec != null) {
        activeExtThemeKey = (rec.id, rec.package.sha256Fingerprint);
      }
    }
    return (
      appearance.mode.value,
      appearance.lightAccent.value,
      appearance.darkAccent.value,
      skinId,
      activeExtThemeKey,
    );
  }

  void _rebuildThemes() {
    final appearance = AppAppearance.instance;
    final mode = appearance.mode.value;
    final skinId = appearance.skinId.value;
    final extRecords = ExtHost.instance.records.value;
    final (lightPalette, lightSkin) = AppSkinRegistry.resolve(
      skinId: skinId,
      brightness: Brightness.light,
      customAccent: appearance.lightAccent.value,
      extRecords: extRecords,
    );
    final (darkPalette, darkSkin) = AppSkinRegistry.resolve(
      skinId: skinId,
      brightness: Brightness.dark,
      customAccent: appearance.darkAccent.value,
      extRecords: extRecords,
    );
    _themeSignature = _computeThemeSignature();
    _lightTheme = AppTheme.light(palette: lightPalette, skin: lightSkin);
    _darkTheme = AppTheme.dark(palette: darkPalette, skin: darkSkin);
    _themeMode = mode.themeMode;
  }

  void _onThemeInputsChanged() {
    final nextSig = _computeThemeSignature();
    if (nextSig == _themeSignature) return;
    setState(_rebuildThemes);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '理堂',
      debugShowCheckedModeBanner: false,
      navigatorKey: appNavigatorKey,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: _themeMode,
      scrollBehavior: AppTheme.scrollBehavior(),
      // 跳转时收掉键盘：否则从内页返回时，上一页的输入框会把焦点抢回来、
      // 键盘又弹出来（详见 DismissKeyboardObserver 的注释）
      navigatorObservers: <NavigatorObserver>[
        DismissKeyboardObserver(),
        appRouteObserver,
      ],
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        _LitangMaterialLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: const Locale('zh', 'CN'),
      supportedLocales: const <Locale>[Locale('zh', 'CN'), Locale('en', 'US')],
      builder: !kIsWeb && defaultTargetPlatform == TargetPlatform.windows
          ? (context, child) =>
                DesktopWindowFrame(child: child ?? const SizedBox.shrink())
          : null,
      home: const RootScaffold(),
    );
  }
}

/// 底部五 Tab 骨架：信息 / 校园 / 今日 / 地图（或扩展接管槽位） / 我的
/// 小组件静默后台刷新回调（由 Android HomeWidgetBackgroundWorker / WorkManager 调用）
@pragma('vm:entry-point')
Future<void> backgroundWidgetCallback(Uri? uri) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (uri?.host == 'refresh' || uri?.toString().contains('refresh') == true) {
    try {
      await WidgetSyncService.instance.syncTodayWidget(
        forceWeather: true,
        awaitWeather: true,
      );
    } catch (e) {
      debugPrint('[widget_bg] 小组件后台同步失败: $e');
    }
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
  final ValueNotifier<int> _tabIndex = ValueNotifier<int>(2);
  final GlobalKey<NavigatorState> _contentNavigatorKey =
      GlobalKey<NavigatorState>();
  late final Widget _desktopContentNavigator = Navigator(
    key: _contentNavigatorKey,
    observers: <NavigatorObserver>[
      DismissKeyboardObserver(),
      appContentRouteObserver,
    ],
    onGenerateRoute: (_) => appRoute<void>(
      (_) => ValueListenableBuilder<List<ExtRecord>>(
        valueListenable: ExtHost.instance.records,
        builder: (context, _, _) {
          final pages = _pagesFor(
            ExtHost.instance.activeNavSlotRecord(kExtNavSlot3),
          );
          return ValueListenableBuilder<int>(
            valueListenable: _tabIndex,
            builder: (context, idx, _) =>
                LazyIndexedStack(index: idx, children: pages),
          );
        },
      ),
    ),
  );
  StreamSubscription<Uri?>? _widgetSubscription;
  bool _keyHandlerAttached = false;
  bool _normalizingNarrow = false;

  static bool _checkedUpdate = false;
  static const String _reselectActionRouteName = '/ext-nav-reselect';
  bool _reselectActionRouteOpen = false;
  bool _consentDialogShowing = false;
  Timer? _updateCheckTimer;
  DateTime? _lastResumeWidgetSync;

  @override
  void initState() {
    super.initState();
    if (AppMotion.isDesktop) {
      HardwareKeyboard.instance.addHandler(_onKeyEvent);
      _keyHandlerAttached = true;
      DesktopWindowFrame.onBackPressed = _popActiveNavigator;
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
    unawaited(ReminderService.instance.ensureTapHandlerReady());
    if (WidgetSyncService.isSupported) {
      HomeWidget.initiallyLaunchedFromHomeWidget().then(_handleWidgetUri);
      _widgetSubscription = HomeWidget.widgetClicked.listen(_handleWidgetUri);
      HomeWidget.registerInteractivityCallback(backgroundWidgetCallback);
    }
    // App 是被通知点开的：首帧之后补一次跳转
    if (ReminderService.pendingTarget.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onReminderTap());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (LegalConsent.instance.shouldPrompt) {
        unawaited(_promptFirstLaunchConsent());
        return;
      }
      _scheduleUpdateCheck();
    });
  }

  Future<void> _promptFirstLaunchConsent() async {
    if (_consentDialogShowing || !mounted) return;
    _consentDialogShowing = true;
    try {
      final agreed = await showFirstLaunchConsentDialog(context);
      if (agreed) {
        await LegalConsent.instance.accept();
        if (mounted) _scheduleUpdateCheck();
      }
    } finally {
      _consentDialogShowing = false;
    }
  }

  void _scheduleUpdateCheck() {
    if (_checkedUpdate || !mounted) return;
    _checkedUpdate = true;
    if (!UpdateService.isSupported) return;
    _updateCheckTimer = Timer(const Duration(seconds: 2), () async {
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
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    if (state == AppLifecycleState.resumed && mounted) {
      final now = DateTime.now();
      final last = _lastResumeWidgetSync;
      if (last == null || now.difference(last) >= const Duration(seconds: 30)) {
        _lastResumeWidgetSync = now;
        unawaited(WidgetSyncService.instance.syncTodayWidget());
      }
      ExtHost.instance.onAppResumed();
    } else if (state == AppLifecycleState.detached ||
        (!isWindows &&
            (state == AppLifecycleState.paused ||
                state == AppLifecycleState.hidden))) {
      // 移动端切后台/锁屏停定时器；Windows 最小化或托盘静默运行期间保持定时器活跃
      ExtHost.instance.onAppPaused();
    }
  }

  @override
  void dispose() {
    _updateCheckTimer?.cancel();
    if (_keyHandlerAttached) {
      HardwareKeyboard.instance.removeHandler(_onKeyEvent);
      if (identical(DesktopWindowFrame.onBackPressed, _popActiveNavigator)) {
        DesktopWindowFrame.onBackPressed = null;
      }
    }
    _tabIndex.dispose();
    CourseRepository.changes.removeListener(_courseCacheChanged);
    WidgetsBinding.instance.removeObserver(this);
    MapFocus.target.removeListener(_onMapFocus);
    ReminderService.pendingTarget.removeListener(_onReminderTap);
    _widgetSubscription?.cancel();
    super.dispose();
  }

  NavigatorState get _contentNavigator => AppMotion.isDesktop
      ? (_contentNavigatorKey.currentState ?? Navigator.of(context))
      : Navigator.of(context);

  static const Map<int, String> _reselectSlotByIndex = <int, String>{
    0: kExtNavReselectHome,
    1: kExtNavReselectLife,
    2: kExtNavReselectToday,
    4: kExtNavReselectProfile,
  };

  void _openReselectActionPlugin(String pluginId) {
    if (!mounted) return;
    if (_reselectActionRouteOpen) {
      var found = false;
      _contentNavigator.popUntil((route) {
        if (route.settings.name == _reselectActionRouteName) {
          found = true;
          return true;
        }
        return route.isFirst;
      });
      if (found) return;
      _reselectActionRouteOpen = false;
    }
    _reselectActionRouteOpen = true;
    unawaited(
      _contentNavigator
          .push(
            appRoute<void>(
              (_) => ExtViewPage(pluginId: pluginId),
              settings: const RouteSettings(name: _reselectActionRouteName),
            ),
          )
          .whenComplete(() => _reselectActionRouteOpen = false),
    );
  }

  void _selectSection(int next) {
    if (next == _index) {
      if (AppMotion.isDesktop) {
        final contentNav = _contentNavigatorKey.currentState;
        if (contentNav != null && contentNav.canPop()) {
          contentNav.popUntil((route) => route.isFirst);
          return;
        }
      }
      final slotId = _reselectSlotByIndex[next];
      if (slotId != null) {
        final reselectRecord = ExtHost.instance.activeNavSlotRecord(slotId);
        if (reselectRecord != null) {
          _openReselectActionPlugin(reselectRecord.id);
          return;
        }
      }
    }
    if (AppMotion.isDesktop) {
      final contentNav = _contentNavigatorKey.currentState;
      if (contentNav != null && contentNav.canPop()) {
        contentNav.popUntil((route) => route.isFirst);
      }
    }
    if (_index != next && mounted) {
      setState(() => _index = next);
    }
    _tabIndex.value = next;
  }

  bool _popActiveNavigator() {
    final rootNav = appNavigatorKey.currentState;
    if (rootNav != null && rootNav.canPop()) {
      unawaited(rootNav.maybePop());
      return true;
    }
    if (AppMotion.isDesktop) {
      final contentNav = _contentNavigatorKey.currentState;
      if (contentNav != null && contentNav.canPop()) {
        unawaited(contentNav.maybePop());
        return true;
      }
    }
    return false;
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (isTextInputFocused()) {
      return false;
    }
    final hw = HardwareKeyboard.instance;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.escape &&
        !hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed) {
      return _popActiveNavigator();
    }

    if (hw.isAltPressed &&
        !hw.isControlPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed &&
        key == LogicalKeyboardKey.arrowLeft) {
      return _popActiveNavigator();
    }

    if (hw.isControlPressed &&
        !hw.isAltPressed &&
        !hw.isShiftPressed &&
        !hw.isMetaPressed) {
      final rootNav = appNavigatorKey.currentState;
      if (rootNav != null && rootNav.canPop()) return false;
      final tabIndex = switch (key) {
        LogicalKeyboardKey.digit1 => 0,
        LogicalKeyboardKey.digit2 => 1,
        LogicalKeyboardKey.digit3 => 2,
        LogicalKeyboardKey.digit4 => 3,
        LogicalKeyboardKey.digit5 => 4,
        _ => null,
      };
      if (tabIndex != null && mounted) {
        _selectSection(tabIndex);
        return true;
      }
      if (key == LogicalKeyboardKey.comma && mounted) {
        final wide = AppDesktopNavRail.isActiveForWidth(
          MediaQuery.sizeOf(context).width,
        );
        if (wide) {
          _selectSection(5);
        } else {
          unawaited(
            _contentNavigator.push(appRoute<void>((_) => const SettingsPage())),
          );
        }
        return true;
      }
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if ((event.buttons & kBackMouseButton) == 0) return;
    _popActiveNavigator();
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
    if (target == null || !mounted) return;
    if (ExtHost.instance.hasNavSlotOverride(kExtNavSlot3)) {
      _contentNavigator.push(appRoute<void>((_) => const MapPage()));
      return;
    }
    _popOverlaysToRoot();
    _selectSection(3);
  }

  /// 点了提醒通知：直接跳到对应作业详情或弹出考试详情。
  void _onReminderTap() {
    final target = ReminderService.pendingTarget.value;
    if (target == null || !mounted) return;
    ReminderService.pendingTarget.value = null;
    if (AppMotion.isDesktop) {
      unawaited(DesktopTitleBar.bringToFront());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if ('${target['kind']}' == 'exam') {
        final exam = LmsExam.fromCacheJson(target);
        if (exam == null) return;
        _popOverlaysToRoot();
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
        return;
      }
      final page = _pageForReminder(target);
      if (page == null) return;
      _contentNavigator.push(appRoute<void>((_) => page));
    });
  }

  void _popOverlaysToRoot() {
    if (!mounted) return;
    final contentNav = _contentNavigator;
    if (contentNav.canPop()) {
      contentNav.popUntil((route) => route.isFirst);
    }
    final rootNav = appNavigatorKey.currentState;
    if (rootNav != null &&
        !identical(rootNav, contentNav) &&
        rootNav.canPop()) {
      rootNav.popUntil((route) => route.isFirst);
    }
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
            _contentNavigator.push(appRoute<void>((_) => page));
          }
        });
      } else if (uri.host == 'schedule') {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          _popOverlaysToRoot();
          if (_index != 2) {
            _selectSection(2);
          }
        });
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
      case 'ext':
        final pluginId = '${target['pluginId'] ?? ''}';
        if (pluginId.isEmpty) return null;
        return ExtViewPage(pluginId: pluginId);
      default:
        return null;
    }
  }

  /// 页面只构建一次；首页在这里注入真实数据源，页面本身仍可单独注入演示数据。
  static final Widget _homePage = HomePage(source: RemoteNoticeSource());
  static const Widget _lifePage = LifePage();
  static const Widget _todayPage = TodayPage();
  static const Widget _mapPage = KeyedSubtree(
    key: ValueKey<String>('slot3-map'),
    child: MapPage(),
  );
  static const Widget _profilePage = ProfilePage();
  static const Widget _settingsPage = SettingsPage();
  static const Widget _aboutPage = AboutPage();

  static List<Widget> _pagesFor(ExtRecord? slot3) {
    final slot3Page = slot3 == null
        ? _mapPage
        : SafeArea(
            key: ValueKey<String>(
              'slot3-ext-${slot3.package.isNativeUi ? 'native-' : ''}'
              '${slot3.id}-${slot3.package.sha256Fingerprint}',
            ),
            bottom: false,
            child: slot3.package.isNativeUi
                ? ExtNativeView(pluginId: slot3.id)
                : ExtEmbeddedView(pluginId: slot3.id),
          );
    return <Widget>[
      _homePage,
      _lifePage,
      _todayPage,
      slot3Page,
      _profilePage,
      _settingsPage,
      _aboutPage,
    ];
  }

  void _scheduleNarrowNormalization(int targetIndex) {
    if (_normalizingNarrow) return;
    _normalizingNarrow = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _normalizingNarrow = false;
      if (!mounted) return;
      if (AppDesktopNavRail.isActiveForWidth(
        MediaQuery.sizeOf(context).width,
      )) {
        return;
      }
      if (_index != targetIndex) return;
      _selectSection(4);
      unawaited(
        _contentNavigator.push(
          appRoute<void>(
            (_) => targetIndex == 5 ? const SettingsPage() : const AboutPage(),
          ),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final content = ValueListenableBuilder<List<ExtRecord>>(
      valueListenable: ExtHost.instance.records,
      builder: (context, _, _) {
        final slot3Record = ExtHost.instance.activeNavSlotRecord(kExtNavSlot3);
        final slot3 = slot3Record?.package.navSlot;
        final reselectActions = <int, ExtNavSlot>{
          for (final entry in _reselectSlotByIndex.entries)
            if (ExtHost.instance
                    .activeNavSlotRecord(entry.value)
                    ?.package
                    .navSlot
                case final ExtNavSlot nav)
              entry.key: nav,
        };
        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = AppDesktopNavRail.isActiveForWidth(
              constraints.maxWidth,
            );
            if (!wide && (_index == 5 || _index == 6)) {
              _scheduleNarrowNormalization(_index);
            }
            if (AppMotion.isDesktop) {
              if (wide) {
                return Scaffold(
                  body: Row(
                    children: <Widget>[
                      AppDesktopNavRail(
                        index: _index,
                        onSelected: _selectSection,
                        slot3: slot3,
                        reselectActions: reselectActions,
                      ),
                      Expanded(child: _desktopContentNavigator),
                    ],
                  ),
                );
              }
              return Scaffold(
                body: _desktopContentNavigator,
                bottomNavigationBar: AppBottomNav(
                  index: _index.clamp(0, 4),
                  onSelected: _selectSection,
                  slot3: slot3,
                  reselectActions: reselectActions,
                ),
              );
            }
            final stack = LazyIndexedStack(
              index: _index,
              children: _pagesFor(slot3Record),
            );
            if (wide) {
              return Scaffold(
                body: Row(
                  children: <Widget>[
                    AppDesktopNavRail(
                      index: _index,
                      onSelected: _selectSection,
                      slot3: slot3,
                      reselectActions: reselectActions,
                    ),
                    Expanded(child: stack),
                  ],
                ),
              );
            }
            return Scaffold(
              body: stack,
              bottomNavigationBar: AppBottomNav(
                index: _index.clamp(0, 4),
                onSelected: _selectSection,
                slot3: slot3,
                reselectActions: reselectActions,
              ),
            );
          },
        );
      },
    );
    if (!AppMotion.isDesktop || DesktopWindowFrame.isMounted) return content;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      child: content,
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
    this.slot3,
    this.reselectActions = const <int, ExtNavSlot>{},
  });

  final int index;
  final ValueChanged<int> onSelected;
  final ExtNavSlot? slot3;
  final Map<int, ExtNavSlot> reselectActions;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final scaledLabel = MediaQuery.textScalerOf(context)
        .scale(AppType.caption2);
    final navHeight = math.max(60.0, 44.0 + scaledLabel * 1.5).ceilToDouble();
    final slot3Label = slot3?.label ?? '地图';
    final slot3Pair = slot3 == null
        ? (
            outlined: PhosphorIconsRegular.mapTrifold,
            filled: PhosphorIconsFill.mapTrifold,
          )
        : extIconPair(slot3!.icon);

    final reselect0 = index == 0 ? reselectActions[0] : null;
    final reselect1 = index == 1 ? reselectActions[1] : null;
    final reselect2 = index == 2 ? reselectActions[2] : null;
    final reselect4 = index == 4 ? reselectActions[4] : null;

    final AppRoleColors? activeRole = switch (index) {
      0 => skin.roleOf(AppAccentRole.navNotice),
      1 => skin.roleOf(AppAccentRole.navLife),
      2 => skin.roleOf(AppAccentRole.navToday),
      3 => skin.roleOf(AppAccentRole.navMap),
      4 => skin.roleOf(AppAccentRole.navProfile),
      _ => null,
    };

    Widget bar = NavigationBar(
      height: navHeight,
      selectedIndex: index,
      onDestinationSelected: onSelected,
      destinations: <NavigationDestination>[
        NavigationDestination(
          icon: const Icon(PhosphorIconsRegular.newspaper),
          selectedIcon: Icon(
            reselect0 != null
                ? extIconPair(reselect0.icon).filled
                : PhosphorIconsFill.newspaper,
          ),
          label: reselect0?.label ?? '信息',
        ),
        NavigationDestination(
          // 原来是自绘的思晏堂剪影，尖顶 + 坡屋顶 + 黑门窗，缩到 24px 容易看成鬼屋；
          // 换回 Material 的柱廊建筑，和「信息 / 地图 / 我的」同一套线框风格。
          icon: const Icon(PhosphorIconsRegular.bank),
          selectedIcon: Icon(
            reselect1 != null
                ? extIconPair(reselect1.icon).filled
                : PhosphorIconsFill.bank,
          ),
          label: reselect1?.label ?? '校园',
        ),
        NavigationDestination(
          icon: const UsstTodayNavIcon(selected: false),
          selectedIcon: reselect2 != null
              ? Icon(extIconPair(reselect2.icon).filled)
              : const UsstTodayNavIcon(selected: true),
          label: reselect2?.label ?? '今日',
        ),
        NavigationDestination(
          icon: Icon(slot3Pair.outlined),
          selectedIcon: Icon(slot3Pair.filled),
          label: slot3Label,
        ),
        NavigationDestination(
          icon: const Icon(PhosphorIconsRegular.user),
          selectedIcon: Icon(
            reselect4 != null
                ? extIconPair(reselect4.icon).filled
                : PhosphorIconsFill.user,
          ),
          label: reselect4?.label ?? '我的',
        ),
      ],
    );

    if (skin.usesMultiAccent || skin.navPillIndicator) {
      final baseTheme = Theme.of(context).navigationBarTheme;
      final selectedFg = activeRole?.fg ?? p.usstRedText;
      final pillBg = activeRole?.bg ?? p.redTint;
      bar = NavigationBarTheme(
        data: baseTheme.copyWith(
          indicatorColor: skin.navPillIndicator ? pillBg : Colors.transparent,
          indicatorShape: skin.navPillIndicator ? const StadiumBorder() : null,
          iconTheme: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            return IconThemeData(
              size: 24,
              color: selected ? selectedFg : p.textSecondary,
            );
          }),
          labelTextStyle: WidgetStateProperty.resolveWith((states) {
            final selected = states.contains(WidgetState.selected);
            final base = baseTheme.labelTextStyle?.resolve(states);
            return (base ?? const TextStyle(fontSize: AppType.caption2))
                .copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  color: selected ? selectedFg : p.textSecondary,
                );
          }),
        ),
        child: bar,
      );
    }

    return DecoratedBox(
      // 顶部 0.6px 细线：白栏压在浅灰页面上，只靠颜色差会显得"浮着"，
      // iOS 的 tab bar 同样是一条 hairline 收边。
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: p.border, width: 0.6)),
      ),
      child: bar,
    );
  }
}

/// 桌面宽屏（>= 720dp）左侧现代图标导航栏：无文字标签、圆角方块悬停态、底部固定设置/关于。
class AppDesktopNavRail extends StatelessWidget {
  const AppDesktopNavRail({
    super.key,
    required this.index,
    required this.onSelected,
    this.slot3,
    this.reselectActions = const <int, ExtNavSlot>{},
  });

  static const double wideBreakpoint = AppLayout.railBreakpoint;

  static bool isActiveForWidth(double width) => width >= wideBreakpoint;

  final int index;
  final ValueChanged<int> onSelected;
  final ExtNavSlot? slot3;
  final Map<int, ExtNavSlot> reselectActions;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final slot3Label = slot3?.label ?? '地图';
    final slot3Pair = slot3 == null
        ? (
            outlined: PhosphorIconsRegular.mapTrifold,
            filled: PhosphorIconsFill.mapTrifold,
          )
        : extIconPair(slot3!.icon);
    final reselect0 = index == 0 ? reselectActions[0] : null;
    final reselect1 = index == 1 ? reselectActions[1] : null;
    final reselect2 = index == 2 ? reselectActions[2] : null;
    final reselect4 = index == 4 ? reselectActions[4] : null;
    return Container(
      width: 56,
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(right: BorderSide(color: p.border, width: 0.6)),
      ),
      child: Column(
        children: <Widget>[
          const SizedBox(height: AppSpace.sm),
          _NavRailItem(
            tooltip: reselect0?.label ?? '信息',
            selected: index == 0,
            icon: PhosphorIconsRegular.newspaper,
            selectedIcon: reselect0 != null
                ? extIconPair(reselect0.icon).filled
                : PhosphorIconsFill.newspaper,
            roleColors: skin.roleOf(AppAccentRole.navNotice),
            onTap: () => onSelected(0),
          ),
          _NavRailItem(
            tooltip: reselect1?.label ?? '校园',
            selected: index == 1,
            icon: PhosphorIconsRegular.bank,
            selectedIcon: reselect1 != null
                ? extIconPair(reselect1.icon).filled
                : PhosphorIconsFill.bank,
            roleColors: skin.roleOf(AppAccentRole.navLife),
            onTap: () => onSelected(1),
          ),
          _NavRailItem(
            tooltip: reselect2?.label ?? '今日',
            selected: index == 2,
            icon: reselect2 != null ? extIconPair(reselect2.icon).filled : null,
            selectedIcon: reselect2 != null
                ? extIconPair(reselect2.icon).filled
                : null,
            roleColors: skin.roleOf(AppAccentRole.navToday),
            customIcon: reselect2 != null
                ? null
                : UsstTodayNavIcon(selected: index == 2, size: 22),
            onTap: () => onSelected(2),
          ),
          _NavRailItem(
            tooltip: slot3Label,
            selected: index == 3,
            icon: slot3Pair.outlined,
            selectedIcon: slot3Pair.filled,
            roleColors: skin.roleOf(AppAccentRole.navMap),
            onTap: () => onSelected(3),
          ),
          _NavRailItem(
            tooltip: reselect4?.label ?? '我的',
            selected: index == 4,
            icon: PhosphorIconsRegular.user,
            selectedIcon: reselect4 != null
                ? extIconPair(reselect4.icon).filled
                : PhosphorIconsFill.user,
            roleColors: skin.roleOf(AppAccentRole.navProfile),
            onTap: () => onSelected(4),
          ),
          const Spacer(),
          const Divider(indent: AppSpace.md, endIndent: AppSpace.md, height: 1),
          const SizedBox(height: AppSpace.xs),
          _NavRailItem(
            tooltip: '设置',
            selected: index == 5,
            icon: PhosphorIconsRegular.gear,
            selectedIcon: PhosphorIconsFill.gear,
            roleColors: skin.roleOf(AppAccentRole.academic),
            onTap: () => onSelected(5),
          ),
          _NavRailItem(
            tooltip: '关于',
            selected: index == 6,
            icon: PhosphorIconsRegular.info,
            selectedIcon: PhosphorIconsFill.info,
            roleColors: skin.roleOf(AppAccentRole.space),
            onTap: () => onSelected(6),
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
    this.roleColors,
  });

  final String tooltip;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final IconData? selectedIcon;
  final Widget? customIcon;
  final AppRoleColors? roleColors;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final fg = selected ? (roleColors?.fg ?? p.usstRedText) : p.textSecondary;
    final selectedBg = roleColors?.bg ?? p.redTint;
    final roleBorder = roleColors?.border;
    final indicatorCol = roleColors?.fg ?? p.usstRed;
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
                  color: indicatorCol,
                  borderRadius: BorderRadius.circular(AppRadius.hairline),
                ),
              ),
            ),
          AppPressable(
            tooltip: tooltip,
            borderRadius: BorderRadius.circular(AppRadius.md),
            onTap: onTap,
            child: AnimatedContainer(
              duration: AppMotion.of(context, AppMotion.quick),
              curve: AppMotion.standard,
              width: 44,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected ? selectedBg : Colors.transparent,
                borderRadius: BorderRadius.circular(AppRadius.md),
                border: selected && roleBorder != null
                    ? Border.all(color: roleBorder, width: 0.8)
                    : null,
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
