import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/app_pressable.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_toast.dart';
import '../app_palette.dart';
import '../app_tokens.dart';

import '../data/attachment_cache.dart';
import '../data/auth/cas_client.dart';
import '../data/calendar/calendar_service.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/auth/session_store.dart';
import '../data/auth/xuegong_auth.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/jwc/course_api.dart';
import '../data/jwc/course_repository.dart';
import '../data/jwc/academic_repository.dart';
import '../data/jwc/grade_repository.dart';
import '../data/jwc/rank_repository.dart';
import '../data/profile_store.dart';
import 'academic_page.dart';
import 'grades_page.dart';
import 'jwgl_web.dart';
import 'rank_page.dart';
import 'simple_web.dart';
import 'login_page.dart';
import 'settings_page.dart';
import 'about_page.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_surfaces.dart';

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
  int _week = 1;

  @override
  void initState() {
    super.initState();
    AttachmentCache.refreshSize();
    final account = _authAccount;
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

  String get _authAccount {
    final saved = _auth.savedUsername.trim();
    return saved.isNotEmpty ? saved : (_auth.studentId ?? '').trim();
  }

  bool _isCurrent(int generation, String account) =>
      mounted &&
      generation == _generation &&
      _profileUserId == account &&
      identical(_profileClient, _auth.client) &&
      (_authAccount.isEmpty || _authAccount == account);

  /// 本地身份不依赖校园网会话；同账号恢复也要补齐缺失的姓名。
  void _onAuthChanged() {
    if (!mounted) return;
    final id = _authAccount;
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
        _toast('请先登录教务系统');
      }
      return;
    }
    setState(() => _loading = true);
    try {
      final ok = await auth.ensureSession();
      if (!_isCurrent(generation, account)) return;
      if (!ok) {
        if (!silent) {
          _toast('登录已过期，请重新登录');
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

  void _toast(String message) => AppToast.show(context, message);

  /// 用当前会话 cookie 免密打开教务系统网页版。
  Future<void> _openJwglWeb() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast('请先登录教务系统');
      return;
    }
    final ok = await auth.ensureSession();
    if (!mounted) {
      return;
    }
    if (!ok) {
      _toast('登录已过期，请重新登录');
      setState(() {});
      return;
    }
    await Navigator.of(context)
        .push(appRoute<void>((_) => const JwglWebPage()));
  }

  Future<void> _openRank() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast('请先登录教务系统');
      return;
    }
    await Navigator.of(context).push(appRoute<void>((_) => const RankPage()));
  }

  Future<void> _openAcademic() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast('请先登录教务系统');
      return;
    }
    await Navigator.of(context)
        .push(appRoute<void>((_) => const AcademicPage()));
  }

  Future<void> _openGrades() async {
    final auth = _auth;
    if (!auth.isLoggedIn) {
      _toast('请先登录教务系统');
      return;
    }
    await Navigator.of(context).push(appRoute<void>((_) => const GradesPage()));
  }

  Future<void> _handleAuth() async {
    final auth = _auth;
    if (auth.isLoggedIn) {
      final username = auth.savedUsername;
      await auth.logout();
      await CourseRepository.clear(username: username);
      await GradeRepository.clear();
      await AcademicRepository.clear();
      await RankRepository.clear();
      await XuegongAuth.instance.clear();
      // 学习通是独立账号，退出教务时必须一起清，否则下一个人会看到上一个人的课程。
      await ChaoxingAuth.instance.logout();
      if (mounted && _authAccount.isEmpty) {
        setState(() {
          _snapshot = null;
          _profile = null;
          _profileUserId = '';
        });
      }
      return;
    }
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
      if (!_isCurrent(generation, account)) return;
      _toast('已登录教务系统');
      // adopt 通知可能已同步成功，保留按账号隔离的课表和姓名。
      await _loadLocalAndRefresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.pageH,
            AppSpace.lg,
            AppSpace.pageH,
            AppSpace.xxl,
          ),
          children: <Widget>[
            _userCard(),
            const SizedBox(height: AppSpace.lg),
            const AppSectionTitle(
              '学业',
              padding: EdgeInsets.only(left: AppSpace.xs, bottom: AppSpace.md),
            ),
            _grid(<Widget>[
              _entry(Icons.assessment_outlined, '成绩总览', onTap: _openGrades),
              _entry(Icons.school_outlined, '学业情况', onTap: _openAcademic),
              _entry(
                Icons.workspace_premium_outlined,
                '专业排名',
                onTap: _openRank,
              ),
            ]),
            const SizedBox(height: 16),
            const AppSectionTitle(
              '网页入口',
              padding: EdgeInsets.only(left: AppSpace.xs, bottom: AppSpace.md),
            ),
            _grid(<Widget>[
              _entry(Icons.sports_outlined, '上理体育', onTap: _openSport),
              _entry(Icons.badge_outlined, '学工一体化', onTap: _openXuegong),
              _entry(Icons.language_outlined, '教务网页版', onTap: _openJwglWeb),
            ]),
            const SizedBox(height: 16),
            const AppSectionTitle(
              '其他',
              padding: EdgeInsets.only(left: AppSpace.xs, bottom: AppSpace.md),
            ),
            _group(<Widget>[
              _rowTile(
                icon: Icons.settings_outlined,
                title: '设置',
                onTap: () =>
                    Navigator.of(context)
                        .push(appRoute<void>((_) => const SettingsPage())),
              ),
              _rowTile(
                icon: Icons.info_outline,
                title: '关于',
                onTap: () =>
                    Navigator.of(context)
                        .push(appRoute<void>((_) => const AboutPage())),
              ),
            ]),
            // 退出放在整页最底部：不占用户卡右侧空间，班级信息才能完整显示；
            // 也符合 iOS「危险操作放列表末尾」的惯例
            if (_auth.isLoggedIn) ...<Widget>[
              const SizedBox(height: AppSpace.xxl),
              _logoutButton(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _logoutButton() {
    final p = context.palette;
    return SizedBox(
      width: double.infinity,
      child: TextButton(
        onPressed: _confirmLogout,
        style: TextButton.styleFrom(
          foregroundColor: p.danger,
          padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.lg),
          ),
        ),
        child: const Text(
          '退出登录',
          style: TextStyle(
            fontSize: AppType.subhead,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _userCard() {
    return AnimatedBuilder(
      animation: _auth,
      builder: (context, _) {
        final p = context.palette;
        final auth = _auth;
        final loggedIn = auth.isLoggedIn;
        final profile = _profile;
        final nickname = (profile?.nickname.isNotEmpty ?? false)
            ? profile!.nickname
            : (_snapshot?.studentName.isNotEmpty ?? false)
            ? _snapshot!.studentName
            : '同学';
        final avatar = profile?.avatar ?? '🎓';
        return AppCard(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.md,
            AppSpace.sm,
            AppSpace.md,
          ),
          child: Row(
            children: <Widget>[
              AppPressable(
                onTap: _onUserCardTap,
                borderRadius: BorderRadius.circular(AppRadius.pill),
                child: CircleAvatar(
                  radius: 27,
                  backgroundColor: p.redTint,
                  child: Text(
                    avatar,
                    style: const TextStyle(fontSize: AppType.title1),
                  ),
                ),
              ),
              const SizedBox(width: AppSpace.md),
              Expanded(
                child: AppPressable(
                  onTap: _onUserCardTap,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        nickname,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: AppType.title3,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                      const SizedBox(height: AppSpace.xs),
                      if (!loggedIn)
                        Text(
                          '未登录',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                            height: AppType.lineNormal,
                          ),
                        )
                      else ...<Widget>[
                        Text(
                          '学号 ${auth.studentId ?? ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                            height: AppType.lineNormal,
                          ),
                        ),
                        const SizedBox(height: AppSpace.xxs),
                        // 班级信息原来被右侧的「退出」按钮挤成一行省略号，
                        // 退出挪到页面底部后，这里可以完整换行显示
                        Text(
                          _collegeLine(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: AppType.caption1,
                            color: p.textSecondary,
                            height: AppType.lineNormal,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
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
  Future<void> _editProfile() async {
    final p = context.palette;
    final account = _profileUserId ?? '';
    final generation = _generation;
    final current = _profile;
    final nicknameController = TextEditingController(
      text: (current?.nickname.isNotEmpty ?? false)
          ? current!.nickname
          : (_snapshot?.studentName ?? ''),
    );
    var avatar = current?.avatar ?? '🎓';
    final saved = await showAppDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (_, setDialogState) => AppAlertDialog<bool>(
          title: '编辑个人信息',
          width: 300,
          body: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                TextField(
                  controller: nicknameController,
                  maxLength: 12,
                  decoration: const InputDecoration(
                    labelText: '昵称',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                const Text('头像', style: TextStyle(fontSize: AppType.subhead)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: <Widget>[
                    for (final item in ProfileStore.avatars)
                      GestureDetector(
                        onTap: () => setDialogState(() => avatar = item),
                        child: Container(
                          width: 40,
                          height: 40,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: item == avatar ? p.redTint : p.surfaceMuted,
                            borderRadius: BorderRadius.circular(AppRadius.md),
                            border: Border.all(
                              color: item == avatar
                                  ? p.usstRed
                                  : Colors.transparent,
                            ),
                          ),
                          child: Text(
                            item,
                            style: const TextStyle(fontSize: AppType.title2),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: const <AppAlertAction<bool>>[
            AppAlertAction<bool>(label: '取消', result: false),
            AppAlertAction<bool>(label: '保存', result: true),
          ],
        ),
      ),
    );
    final input = nicknameController.text.trim();
    nicknameController.dispose();
    if (saved != true || !_isCurrent(generation, account)) {
      return;
    }
    final profile = UserProfile(
      nickname: input.isEmpty ? (_snapshot?.studentName ?? '同学') : input,
      avatar: avatar,
    );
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
      _toast('请先登录教务系统');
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

  /// 入口卡片按等分列排：原来用 `Wrap` + 固定 `width: 104`，屏幕越宽右侧
  /// 留白越明显，且第三张卡片换行时机随屏宽漂移。
  Widget _grid(List<Widget> children) {
    return Row(
      children: <Widget>[
        for (var i = 0; i < children.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppSpace.md),
          Expanded(child: children[i]),
        ],
      ],
    );
  }

  /// iOS 风格分组卡片：白底圆角，行间内缩细线。
  Widget _group(List<Widget> children) {
    final p = context.palette;
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(const AppInsetDivider());
      }
      rows.add(children[i]);
    }
    // 用 Material 而不是 Container：ListTile 的水波纹画在最近的 Material 上，
    // 外面套一层带背景色的 DecoratedBox 会把它盖住（框架会直接 assert）。
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }

  Widget _rowTile({
    required IconData icon,
    required String title,
    String? subtitle,
    VoidCallback? onTap,
  }) {
    final p = context.palette;
    return ListTile(
      leading: Icon(icon, size: 20, color: p.usstRed),
      title: Text(
        title,
        style: TextStyle(
          fontSize: AppType.body,
          color: p.textPrimary,
          height: AppType.lineNormal,
        ),
      ),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
                height: AppType.lineNormal,
              ),
            ),
      trailing: Icon(Icons.chevron_right, size: 18, color: p.textMuted),
      onTap: onTap,
    );
  }

  Widget _entry(IconData icon, String label, {VoidCallback? onTap}) {
    final p = context.palette;
    return PressableScale(
      child: Material(
        color: p.card,
        borderRadius: BorderRadius.circular(AppRadius.card),
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadius.card),
          onTap: onTap,
          child: Container(
            // 宽度由外层 Expanded 给，别再写死 104
            constraints: const BoxConstraints(minHeight: 88),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpace.xs,
              vertical: AppSpace.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(icon, color: p.usstRed, size: 26),
                const SizedBox(height: AppSpace.sm),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: AppType.subhead),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
