import 'dart:async';

import 'package:flutter/material.dart';

import '../main.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import '../widgets/auth_gate.dart';

import '../data/attachment_cache.dart';
import '../data/auth/cas_client.dart';
import '../data/calendar/calendar_service.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/auth/xuegong_auth.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/ext/ext_models.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/academic_repository.dart';
import '../data/jwc/grade_repository.dart';
import '../data/jwc/rank_repository.dart';
import '../data/lms/tronclass_auth.dart';
import '../data/profile_store.dart';
import '../services/dorm_electricity_service.dart';
import '../services/ext/ext_host.dart';
import '../services/reminder_service.dart';
import 'academic_page.dart';
import 'grades_page.dart';
import 'jwgl_web.dart';
import 'rank_page.dart';
import 'simple_web.dart';
import 'login_page.dart';
import 'settings_page.dart';
import 'about_page.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_surfaces.dart';
import 'ext/ext_native_view.dart';
import 'profile/profile_edit_dialog.dart';
import 'profile/widgets/profile_widgets.dart';
import '../widgets/app_scroll_list.dart';

/// 我的：个人信息 + 学业查询 + 网页入口（上理体育 / 学工 / 教务）。
class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, this.auth});

  final JwglAuth? auth;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  JwglAuth get _auth => widget.auth ?? JwglAuth.instance;

  CourseSnapshot? _snapshot;
  UserProfile? _profile;
  String? _profileUserId;
  CasClient? _profileClient;
  int _generation = 0;
  int _localLoadGeneration = 0;
  bool _loading = false;
  bool _openingXuegong = false;
  bool _openingJwglWeb = false;
  bool _handlingAuth = false;
  int _week = 1;

  @override
  void initState() {
    super.initState();
    AttachmentCache.refreshSize();
    final account = _auth.activeAccount;
    if (account.isNotEmpty) _profileUserId = account;
    _profileClient = _auth.client;
    _auth.addListener(_onAuthChanged);
    CourseRepository.changes.addListener(_onCoursesChanged);
    _bootstrap();
  }

  @override
  void dispose() {
    _auth.removeListener(_onAuthChanged);
    CourseRepository.changes.removeListener(_onCoursesChanged);
    super.dispose();
  }

  bool _isCurrent(int generation, String account) =>
      mounted &&
      generation == _generation &&
      _profileUserId == account &&
      identical(_profileClient, _auth.client) &&
      (_auth.activeAccount.isEmpty || _auth.activeAccount == account);

  /// 本地身份不依赖校园网会话；同账号恢复也要补齐缺失的姓名。
  void _onAuthChanged() {
    if (!mounted) return;
    final id = _auth.activeAccount;
    final accountChanged = id != _profileUserId;
    if (accountChanged || !identical(_profileClient, _auth.client)) {
      _generation++;
      _localLoadGeneration++;
      setState(() {
        _profileUserId = id;
        _profileClient = _auth.client;
        _loading = false;
        if (accountChanged) {
          _profile = null;
          _snapshot = null;
          _week = id.isEmpty ? 1 : (CalendarService.instance.currentWeek ?? 1);
        }
      });
    }
    if (id.isNotEmpty) unawaited(_loadLocalAndRefresh());
  }

  void _onCoursesChanged() {
    // 今日页同步后只重读本地，避免保存通知再次触发网络同步。
    unawaited(_loadLocal());
  }

  Future<void> _loadLocal() async {
    final account = _profileUserId;
    if (account == null) return;
    final generation = _generation;
    final loadGeneration = ++_localLoadGeneration;
    final profileFuture = ProfileStore.load(username: account);
    final cached = await CourseRepository.loadCache(username: account);
    final profile = await profileFuture;
    if (!_isCurrent(generation, account) ||
        loadGeneration != _localLoadGeneration) {
      return;
    }
    setState(() {
      _profile = profile;
      if (cached != null) _snapshot = cached;
      _week =
          CalendarService.instance.currentWeek ??
          _snapshot?.currentWeek ??
          _week;
    });
  }

  Future<void> _loadLocalAndRefresh() async {
    final account = _profileUserId;
    if (account == null || account.isEmpty) return;
    final generation = _generation;
    await _loadLocal();
    if (!_isCurrent(generation, account)) return;
    if (_auth.isLoggedIn &&
        (_snapshot == null ||
            _snapshot!.collegeName.trim().isEmpty ||
            _snapshot!.studentName.trim().isEmpty)) {
      await _refresh(silent: true);
    }
  }

  Future<void> _bootstrap() async {
    final generation = _generation;
    if (_profileUserId == null) {
      String account;
      try {
        account = await SessionStore().loadUsername();
      } catch (_) {
        account = '';
      }
      if (!mounted || generation != _generation) return;
      _profileUserId = account;
    }
    await _loadLocal();
    if (!mounted) return;
    try {
      if (!_auth.isLoggedIn) await _auth.restore();
    } catch (_) {
      // 网络恢复失败不影响已经显示的本地姓名。
      return;
    }
    if (mounted) _onAuthChanged();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_loading) {
      return;
    }
    final auth = _auth;
    final account = _profileUserId;
    final generation = _generation;
    if (account == null || account.isEmpty) return;
    if (!auth.isLoggedIn) {
      if (!silent) {
        _toast(AuthGate.jwgl.message);
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final ok = await auth.ensureSession();
      if (!_isCurrent(generation, account)) return;
      if (!ok) {
        if (!silent) {
          _toast(AuthGate.jwgl.expiredMessage);
        }
        return;
      }
      final client = auth.client;
      if (client == null) return;
      final snapshot = await CourseRepository.refresh(client, auth: auth);
      if (!_isCurrent(generation, account)) return;
      setState(() {
        _snapshot = snapshot;
        _week =
            CalendarService.instance.currentWeek ??
            snapshot.currentWeek ??
            _week;
      });
    } catch (_) {
      if (_isCurrent(generation, account) && !silent) {
        _toast('课表更新失败，请检查网络后重试');
      }
    } finally {
      if (_isCurrent(generation, account)) {
        setState(() => _loading = false);
      }
    }
  }

  void _toast(String message) {
    if (!mounted) return;
    AppToast.show(context, message);
  }

  /// 用当前会话 cookie 免密打开教务系统网页版。
  Future<void> _openJwglWeb() async {
    if (_openingJwglWeb) return;
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    _openingJwglWeb = true;
    try {
      final ok = await auth.ensureSession();
      if (!mounted) {
        return;
      }
      if (!ok) {
        _toast(AuthGate.jwgl.expiredMessage);
        setState(() {});
        return;
      }
      await Navigator.of(context)
          .push(appRoute<void>((_) => const JwglWebPage()));
    } finally {
      _openingJwglWeb = false;
    }
  }

  Future<void> _openRank() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    await Navigator.of(context).push(appRoute<void>((_) => const RankPage()));
  }

  Future<void> _openAcademic() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    await Navigator.of(context)
        .push(appRoute<void>((_) => const AcademicPage()));
  }

  Future<void> _openGrades() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    await Navigator.of(context).push(appRoute<void>((_) => const GradesPage()));
  }

  Future<void> _handleAuth() async {
    if (_handlingAuth) return;
    _handlingAuth = true;
    try {
      final auth = _auth;
      if (auth.isLoggedIn) {
        final username = auth.activeAccount;
        await auth.logout();
        await CourseRepository.clear(username: username);
        await GradeRepository.clear();
        await AcademicRepository.clear();
        await RankRepository.clear();
        await XuegongAuth.instance.clear();
        await TronclassAuth.instance.clear();
        await DormElectricityCache.clear(username: username);
        await ReminderService.instance.clearAll();
        // 学习通是独立账号，退出教务时必须一起清，否则下一个人会看到上一个人的课程。
        await ChaoxingAuth.instance.logout();
        await ExtHost.instance.onAccountChanged(
          loggedIn: false,
          studentId: '',
          clearAccountData: true,
        );
        if (mounted && _auth.activeAccount.isEmpty) {
          setState(() {
            _snapshot = null;
            _profile = null;
            _profileUserId = '';
            _week = 1;
          });
        }
        return;
      }
      final previousAccount = _profileUserId ?? '';
      final ok = await Navigator.of(context)
          .push<bool>(appRoute<bool>((_) => LoginPage(auth: auth)));
      if (!mounted) {
        return;
      }
      setState(() {});
      if (ok == true) {
        final account = _profileUserId;
        final generation = _generation;
        if (account == null || account.isEmpty) return;
        await GradeRepository.clear();
        await AcademicRepository.clear();
        if (previousAccount.isNotEmpty && previousAccount != account) {
          await RankRepository.clear();
          await XuegongAuth.instance.clear();
          await TronclassAuth.instance.clear();
          await DormElectricityCache.clear(username: previousAccount);
          await ReminderService.instance.clearAll();
          await ChaoxingAuth.instance.logout();
        }
        await ExtHost.instance.onAccountChanged(
          loggedIn: true,
          studentId: account,
          clearAccountData:
              previousAccount.isNotEmpty && previousAccount != account,
        );
        if (!mounted || !_isCurrent(generation, account)) return;
        _toast('已登录教务系统');
        // adopt 通知可能已同步成功，保留按账号隔离的课表和姓名。
        await _loadLocalAndRefresh();
      }
    } finally {
      _handlingAuth = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final hPad = AppLayout.horizontalInset(
              constraints.maxWidth,
              maxContentWidth: AppContentWidth.standard,
              minHorizontal: AppSpace.pageH,
            );
            return AppScrollList.children(
              padding: EdgeInsets.only(
                left: hPad,
                top: AppSpace.lg,
                right: hPad,
                bottom: AppSpace.xxl,
              ),
              children: <Widget>[
                AnimatedBuilder(
                  animation: _auth,
                  builder: (context, _) {
                    final auth = _auth;
                    final profile = _profile;
                    return ProfileUserCard(
                      nickname: (profile?.nickname.isNotEmpty ?? false)
                          ? profile!.nickname
                          : (_snapshot?.studentName.isNotEmpty ?? false)
                          ? _snapshot!.studentName
                          : '同学',
                      avatar: profile?.avatar ?? '',
                      loggedIn: auth.isLoggedIn,
                      studentId: auth.studentId,
                      collegeLine: _collegeLine(),
                      onTap: _onUserCardTap,
                    );
                  },
                ),
                const SizedBox(height: AppSpace.lg),
                const AppSectionTitle(
                  '学业',
                  padding: EdgeInsets.only(
                    left: AppSpace.xs,
                    bottom: AppSpace.md,
                  ),
                ),
                ProfileEntryRow(
                  children: <Widget>[
                    ProfileEntryCard(
                      icon: Icons.assessment_outlined,
                      label: '成绩总览',
                      role: AppAccentRole.grades,
                      onTap: _openGrades,
                    ),
                    ProfileEntryCard(
                      icon: Icons.school_outlined,
                      label: '学业情况',
                      role: AppAccentRole.academic,
                      onTap: _openAcademic,
                    ),
                    ProfileEntryCard(
                      icon: Icons.workspace_premium_outlined,
                      label: '专业排名',
                      role: AppAccentRole.rank,
                      onTap: _openRank,
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.lg),
                const AppSectionTitle(
                  '网页入口',
                  padding: EdgeInsets.only(
                    left: AppSpace.xs,
                    bottom: AppSpace.md,
                  ),
                ),
                ProfileEntryRow(
                  children: <Widget>[
                    ProfileEntryCard(
                      icon: Icons.sports_outlined,
                      label: '上理体育',
                      role: AppAccentRole.sport,
                      onTap: _openSport,
                    ),
                    ProfileEntryCard(
                      icon: Icons.badge_outlined,
                      label: '学工一体化',
                      role: AppAccentRole.xuegong,
                      onTap: _openXuegong,
                    ),
                    ProfileEntryCard(
                      icon: Icons.language_outlined,
                      label: '教务网页版',
                      role: AppAccentRole.jwgl,
                      onTap: _openJwglWeb,
                    ),
                  ],
                ),
                const ExtSlotCards(
                  slot: kExtCardSlotProfile,
                  topSpacing: AppSpace.lg,
                ),
                if (!AppDesktopNavRail.isActiveForWidth(
                  MediaQuery.sizeOf(context).width,
                )) ...<Widget>[
                  const SizedBox(height: AppSpace.lg),
                  const AppSectionTitle(
                    '其他',
                    padding: EdgeInsets.only(
                      left: AppSpace.xs,
                      bottom: AppSpace.md,
                    ),
                  ),
                  AppListGroup(
                    children: <Widget>[
                      ProfileRowTile(
                        icon: Icons.settings_outlined,
                        title: '设置',
                        onTap: () => Navigator.of(context)
                            .push(appRoute<void>((_) => const SettingsPage())),
                      ),
                      ProfileRowTile(
                        icon: Icons.info_outline,
                        title: '关于',
                        onTap: () =>
                            Navigator.of(context)
                                .push(appRoute<void>((_) => const AboutPage())),
                      ),
                    ],
                  ),
                ],
                // 退出放在整页最底部：不占用户卡右侧空间，班级信息才能完整显示；
                // 也符合 iOS「危险操作放列表末尾」的惯例
                if (_auth.isLoggedIn) ...<Widget>[
                  const SizedBox(height: AppSpace.xxl),
                  ProfileLogoutButton(onPressed: _confirmLogout),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  /// 用户卡的点击行为：登录后是「编辑资料」，没登录就是「去登录」。
  ///
  /// 右侧那个「退出/登录」按钮已经挪到页面底部（原来它把班级信息挤成一行
  /// 省略号），所以未登录时的登录入口就落在这张卡上。
  void _onUserCardTap() {
    if (_auth.isLoggedIn) {
      _editProfile();
    } else {
      _handleAuth();
    }
  }

  Future<void> _confirmLogout() async {
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (_) => const AppAlertDialog<bool>(
        title: '退出登录？',
        message: '退出后会清掉本机的课表、成绩、学业与排名缓存，下次需要重新登录教务。',
        actions: <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false),
          AppAlertAction<bool>(label: '退出', result: true, destructive: true),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _handleAuth();
    }
  }

  String _collegeLine() {
    final college = _snapshot?.collegeName ?? '';
    final className = _snapshot?.className ?? '';
    if (college.isEmpty && className.isEmpty) {
      return _snapshot?.majorName ?? '已登录教务系统';
    }
    if (className.isEmpty) {
      return college;
    }
    return '$college · $className';
  }

  /// 编辑论坛用的昵称和头像，按当前教务账号存本地。
  ///
  /// 弹窗本体在 [showProfileEditDialog]（自带 controller 释放）；
  /// 这里只做「先存、再按代次决定要不要刷新」。
  Future<void> _editProfile() async {
    final account = _profileUserId ?? '';
    final generation = _generation;
    final current = _profile;
    final fallbackName = (_snapshot?.studentName.isNotEmpty ?? false)
        ? _snapshot!.studentName
        : '同学';

    final profile = await showProfileEditDialog(
      context,
      initialNickname: (current?.nickname.isNotEmpty ?? false)
          ? current!.nickname
          : (_snapshot?.studentName ?? ''),
      initialAvatar: current?.avatar ?? '',
      fallbackName: fallbackName,
    );
    if (profile == null || !_isCurrent(generation, account)) return;
    await ProfileStore.save(profile, username: account);
    if (_isCurrent(generation, account)) {
      setState(() => _profile = profile);
    }
  }

  /// 上理体育是第三方 SaaS（智慧体育 ydmap），没有可复用的学校会话，
  /// 只能在 WebView 里用手机号登录一次；登录态由 WebView 自己保留，下次直接进。
  ///
  /// 登录态（`Access-Token`）在 WebView 的 localStorage 里，落在应用私有目录
  /// `app_webview/`，由应用沙箱 + 系统整盘加密保护。**不要自己再存一份**：
  /// 写普通文件是明文泄露，写 Keystore 也只是多一份可解密副本，而 WebView 里
  /// 那份依然在。退出登录时由 `WebCookieBridge.clear()` 连同 localStorage 一起清。
  void _openSport() {
    Navigator.of(context).push(
      appRoute<void>(
        (_) => const SimpleWebPage(
          title: '上理体育',
          url: 'https://usst.ydmap.cn/_/usst.html',
        ),
      ),
    );
  }

  Future<void> _openXuegong() async {
    if (_openingXuegong) {
      return;
    }
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast(AuthGate.jwgl.message);
      return;
    }
    _openingXuegong = true;
    try {
      // 先读一次缓存：10 分钟内的会话直接开，不弹“正在登录”也不走网络。
      await XuegongAuth.instance.loadCookies();
      if (!mounted) {
        return;
      }
      if (!XuegongAuth.instance.hasFreshSession) {
        _toast('正在登录学工…');
      }
      // 复用教务 CAS 会话静默登录学工，用户不需要在页面里再登一次。
      // 重登/WebVPN 兜底都在 XuegongAuth 内部做，这里不再重复一遍。
      final ok = await XuegongAuth.instance.ensureLoggedIn();
      final cookies = ok
          ? await XuegongAuth.instance.loadCookies()
          : <CasCookie>[];
      if (!mounted) {
        return;
      }
      if (!ok) {
        final go = await showAppDialog<bool>(
          context: context,
          builder: (_) => const AppAlertDialog<bool>(
            title: '学工自动登录失败',
            message: '是否打开网页，在页面里手动登录一次？',
            actions: <AppAlertAction<bool>>[
              AppAlertAction<bool>(label: '取消', result: false),
              AppAlertAction<bool>(label: '打开网页', result: true),
            ],
          ),
        );
        if (go != true || !mounted) {
          return;
        }
      }
      await Navigator.of(context).push(
        appRoute<void>(
          (_) => SimpleWebPage(
            title: '学工一体化',
            // 校外兜底走 WebVPN 时，cookie 属于 webvpn 域名；
            // 必须打开对应地址，否则注入了 cookie 也会被当成未登录。
            url: XuegongAuth.instance.homeUrlForSession,
            cookies: cookies,
          ),
        ),
      );
    } finally {
      _openingXuegong = false;
    }
  }
}
