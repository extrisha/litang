import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/web_cookie_bridge.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_progress.dart';

/// 学习通登录：开内嵌网页，登完把 cookie 读回来。
///
/// 优先走学校 CAS 单点登录（超星机构列表里「上海理工大学」的第二个入口），
/// 把教务 CAS cookie 注入 WebView，页面自己跳 ids6 并完成认证。
///
/// [hidden] 为 true 时只渲染 1×1 的 WebView，外面盖一个「正在登录」小提示；
/// SSO 或验证码超时会返回 false，由调用方切回可见登录页。
class ChaoxingLoginPage extends StatefulWidget {
  const ChaoxingLoginPage({
    super.key,
    this.username,
    this.password,
    this.hidden = false,
    this.hiddenTimeout = const Duration(seconds: 35),
  });

  /// 可选：教务保存的学号 / 密码，SSO 失败且落到超星登录页时自动填表。
  final String? username;
  final String? password;

  /// 隐藏 WebView 模式：只跑 SSO，不展示登录页。
  final bool hidden;

  /// 隐藏模式等待 SSO 的最长时长（弱网下避免过早中断）。
  final Duration hiddenTimeout;

  /// 学校专属的登录页：`fid=207` 是上海理工在超星那边的机构号。
  static const String loginUrl =
      'https://passport2.chaoxing.com/login?fid=207&newversion=true'
      '&refer=https%3A%2F%2Fi.chaoxing.com';

  /// 超星机构列表里第二个「上海理工大学」（schoolid=24960）的 CAS 入口。
  /// 该入口会 302/JS 跳到 ids6，认证后回到超星并种下 .chaoxing.com cookie。
  static const String ssoUrl =
      'https://tyrzfw.chaoxing.com/auth3/usst/cas/init?isLogout=0'
      '&refer=https%3A%2F%2Fi.chaoxing.com&casinfo=&casenc=&casfrom=login';

  /// 判断 URL 是否为超星官方登录页（防止恶意钓鱼 URL 匹配注入密码）。
  @visibleForTesting
  static bool isOfficialLoginPage(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    if (host != 'passport2.chaoxing.com') return false;
    return uri.path == '/login' || uri.path.startsWith('/login/');
  }

  /// 校验 WebView 导航目标是否在受信任的域名白名单内。
  @visibleForTesting
  static bool isAllowedNavigation(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    if (uri.scheme == 'about') return true;
    if (uri.scheme != 'http' && uri.scheme != 'https') return false;
    final host = uri.host.toLowerCase();
    return host == 'chaoxing.com' ||
        host.endsWith('.chaoxing.com') ||
        host == 'usst.edu.cn' ||
        host.endsWith('.usst.edu.cn');
  }

  /// 判断是否已进入登录后的业务页。
  @visibleForTesting
  static bool looksLoggedIn(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    if (host == 'passport2.chaoxing.com' ||
        host.endsWith('.passport2.chaoxing.com')) {
      return false;
    }
    if (host == 'i.chaoxing.com' ||
        host == 'mooc1.chaoxing.com' ||
        host == 'mooc2-ans.chaoxing.com') {
      return true;
    }
    // 认证/跳转网关不能当业务页：`tyrzfw.chaoxing.com` 是 SSO 网关，
    // 它的中转页也会触发 onPageFinished。以前这里只排除了 passport 和 auth，
    // 于是网关页一加载就被判成"已登录"，提前去读 cookie → 读到不完整的会话
    // → 提示「登录状态无效，请重新登录」。
    const gatewayHosts = <String>{'tyrzfw.chaoxing.com', 'sso.chaoxing.com'};
    if (gatewayHosts.contains(host)) return false;
    return host.endsWith('.chaoxing.com') &&
        !host.contains('passport') &&
        !host.contains('auth') &&
        !host.contains('tyrzfw') &&
        !host.contains('sso');
  }

  @override
  State<ChaoxingLoginPage> createState() => _ChaoxingLoginPageState();
}

class _ChaoxingLoginPageState extends State<ChaoxingLoginPage> {
  static final bool _supported =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  WebViewController? _controller;
  bool _loading = true;
  bool _finishing = false;
  bool _autoLoginAttempted = false;
  Timer? _hiddenTimeout;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!_supported) {
      _loading = false;
      return;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (NavigationRequest request) {
            return ChaoxingLoginPage.isAllowedNavigation(request.url)
                ? NavigationDecision.navigate
                : NavigationDecision.prevent;
          },
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _loading = true;
              if (!_finishing) _error = null;
            });
          },
          onPageFinished: (url) {
            if (!mounted) return;
            setState(() => _loading = false);
            // 登录成功后超星会跳到 i.chaoxing.com（或课程首页），这时抓一次 cookie
            if (!_finishing && ChaoxingLoginPage.looksLoggedIn(url)) {
              _finish();
              return;
            }
            if (!_autoLoginAttempted &&
                ChaoxingLoginPage.isOfficialLoginPage(url) &&
                (widget.username?.isNotEmpty ?? false) &&
                (widget.password?.isNotEmpty ?? false)) {
              _autoLoginAttempted = true;
              _autoFillAndSubmit();
            }
          },
        ),
      );
    _start();
    if (widget.hidden) {
      _hiddenTimeout = Timer(widget.hiddenTimeout, _closeHidden);
    }
  }

  /// 关闭隐藏模式这一页。
  ///
  /// **只有自己还是栈顶时才 pop**：25 秒的定时器可能在用户已经打开别的页面之后
  /// 才到点，`Navigator.pop()` 弹掉的是"栈顶"而不是"自己"——那就把用户正在看的
  /// 页面弹掉了（曾经表现为「刷新后页面消失、只剩正在登录提示」）。
  /// 不是栈顶就等一会儿再试，最多 [_maxCloseRetries] 次。
  int _closeRetries = 0;

  static const int _maxCloseRetries = 60;

  void _closeHidden() {
    if (!mounted || _finishing) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      if (_closeRetries++ >= _maxCloseRetries) {
        debugPrint('[chaoxing] 隐藏登录页一直不在栈顶，放弃自动关闭');
        return;
      }
      _hiddenTimeout?.cancel();
      _hiddenTimeout = Timer(const Duration(milliseconds: 800), _closeHidden);
      return;
    }
    _finishing = true;
    Navigator.of(context).pop(false);
  }

  @override
  void dispose() {
    _hiddenTimeout?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    final controller = _controller;
    if (controller == null) return;
    final cas = JwglAuth.instance.client;
    if (cas != null && cas.jar.cookies.isNotEmpty) {
      await _injectCasCookies(cas.jar.cookies);
      if (!mounted) return;
      await controller.loadRequest(Uri.parse(ChaoxingLoginPage.ssoUrl));
      return;
    }
    await controller.loadRequest(Uri.parse(ChaoxingLoginPage.loginUrl));
  }

  /// 把教务 CAS 的 cookie 注入 WebView，让 SSO 页能直接拿到 ids6 登录态。
  ///
  /// Android 的 WebViewCookieManager 只能按 host 设 cookie，所以 `.usst.edu.cn`
  /// 这种域 cookie 要按 CAS 实际使用的 ids6 host 注入。
  Future<void> _injectCasCookies(List<CasCookie> cookies) async {
    try {
      final manager = WebViewCookieManager();
      for (final cookie in cookies) {
        final String targetUrl;
        if (cookie.domain.startsWith('.')) {
          if (cookie.matchesHost('ids6.usst.edu.cn')) {
            targetUrl = 'https://ids6.usst.edu.cn/';
          } else if (cookie.matchesHost('tyrzfw.chaoxing.com')) {
            targetUrl = 'https://tyrzfw.chaoxing.com/';
          } else if (cookie.matchesHost('i.chaoxing.com')) {
            targetUrl = 'https://i.chaoxing.com/';
          } else {
            continue;
          }
        } else {
          if (cookie.domain.isEmpty) continue;
          targetUrl = 'https://${cookie.domain}/';
        }
        final domain = defaultTargetPlatform == TargetPlatform.android
            ? targetUrl
            : cookie.domain;
        await manager.setCookie(
          WebViewCookie(
            name: cookie.name,
            value: cookie.value,
            domain: domain,
            path: cookie.path,
          ),
        );
      }
    } catch (_) {
      // 注入失败就退回普通登录页
    }
  }

  /// 用教务保存的学号/密码填超星官方登录页并提交。
  ///
  /// 这样超星自己的 JS 仍会做 AES 加密、验证码和双因子判断；
  /// 我们只模拟用户输入，不复制对方的登录协议。
  Future<void> _autoFillAndSubmit() async {
    final controller = _controller;
    final username = widget.username;
    final password = widget.password;
    if (controller == null ||
        username == null ||
        password == null ||
        username.isEmpty ||
        password.isEmpty) {
      return;
    }

    // 执行前二次核实当前加载的实际 URL，防范竞态跳转
    final current = await controller.currentUrl();
    if (current == null || !ChaoxingLoginPage.isOfficialLoginPage(current)) {
      return;
    }

    final userJs = jsonEncode(username);
    final passJs = jsonEncode(password);
    try {
      await controller.runJavaScript('''
        (function () {
          var phone = document.getElementById('phone');
          var pwd = document.getElementById('pwd');
          if (phone) phone.value = $userJs;
          if (pwd) pwd.value = $passJs;
          if (typeof loginByPhoneAndPwd === 'function') {
            loginByPhoneAndPwd();
          }
        })();
      ''');
    } catch (_) {
      // 页面结构变化/注入失败就退回手动登录，不阻塞用户。
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    setState(() {
      _finishing = true;
      _error = null;
    });
    try {
      final cookies = await WebCookieBridge.read();
      if (cookies.isEmpty) {
        if (widget.hidden) {
          if (mounted) Navigator.of(context).pop(false);
          return;
        }
        if (mounted) {
          setState(() {
            _finishing = false;
            _error = '还没读到登录状态，请先完成登录';
          });
        }
        return;
      }
      final ok = await ChaoxingAuth.instance.loginWithCookies(cookies);
      if (!mounted) return;
      if (ok) {
        _hiddenTimeout?.cancel();
        Navigator.of(context).pop(true);
      } else if (widget.hidden) {
        Navigator.of(context).pop(false);
      } else {
        setState(() {
          _finishing = false;
          _error = '登录状态无效，请重新登录';
        });
      }
    } catch (_) {
      if (!mounted) return;
      if (widget.hidden) {
        Navigator.of(context).pop(false);
        return;
      }
      setState(() {
        _finishing = false;
        _error = '读取登录状态失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.hidden) {
      return _hiddenBuild();
    }
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(
        title: const Text('登录学习通'),
        actions: <Widget>[
          if (_controller != null)
            TextButton(
              onPressed: _finishing ? null : _finish,
              child: _finishing ? const AppSpinner.inline() : const Text('完成'),
            ),
        ],
      ),
      body: !_supported
          ? _message('网页登录只能在手机 App 内使用')
          : Column(
              children: <Widget>[
                if (_error != null)
                  AppNoticeBlock(
                    margin: const EdgeInsets.fromLTRB(
                      AppSpace.md,
                      AppSpace.sm,
                      AppSpace.md,
                      0,
                    ),
                    tone: AppNoticeTone.warning,
                    dense: true,
                    message: _error!,
                  ),
                if (_loading) const AppProgressBar(),
                Expanded(
                  child: Stack(
                    children: <Widget>[
                      if (_controller != null)
                        WebViewWidget(controller: _controller!),
                      if (_finishing)
                        Positioned.fill(
                          child: ColoredBox(
                            // 品牌图上的白色蒙层：40% 白，和全站其它半透明白同源
                            color: Colors.white.withValues(alpha: 0.4),
                            child: Center(child: AppSpinner()),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _hiddenBuild() {
    if (!_supported) {
      return const SizedBox.shrink();
    }
    final p = context.palette;
    // 背景必须**透明**：这层是不透明 Scaffold 的话，SSO 期间（最长 25 秒）
    // 整页会被盖成一块底色 + 中间一个小提示，看起来像「页面消失了」。
    // 透明之后下面那一页照常可见，只有中间的小胶囊浮在上面。
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: <Widget>[
          if (_controller != null)
            Positioned(
              left: 0,
              top: 0,
              width: 1,
              height: 1,
              child: WebViewWidget(controller: _controller!),
            ),
          Center(
            child: Material(
              color: p.card,
              elevation: 8,
              borderRadius: BorderRadius.circular(AppRadius.card),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    AppSpinner(),
                    SizedBox(width: 10),
                    Text(
                      '正在登录学习通…',
                      style: TextStyle(fontSize: AppType.subhead),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _message(String text) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
        ),
      ),
    );
  }
}
