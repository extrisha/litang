import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/web_cookie_bridge.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_progress.dart';

/// 学习通网页登录兜底：仅在 CAS 静默认证不可用（如超星账号未绑定学校 CAS）时，
/// 打开超星官方机构登录页，登录完成后把 cookie 读回来交给 [ChaoxingAuth]。
class ChaoxingLoginPage extends StatefulWidget {
  const ChaoxingLoginPage({super.key, this.username, this.password});

  /// 可选：教务保存的学号 / 密码，落到超星登录页时自动填表。
  final String? username;
  final String? password;

  /// 学校专属的登录页：`fid=207` 是上海理工在超星那边的机构号。
  static const String loginUrl =
      'https://passport2.chaoxing.com/login?fid=207&newversion=true'
      '&refer=https%3A%2F%2Fi.chaoxing.com';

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
    _controller!.loadRequest(Uri.parse(ChaoxingLoginPage.loginUrl));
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
        Navigator.of(context).pop(true);
      } else {
        setState(() {
          _finishing = false;
          _error = '登录状态无效，请重新登录';
        });
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _error = '读取登录状态失败，请重试';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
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

  Widget _message(String text) {
    final p = context.palette;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xxl),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: AppType.body, color: p.textSecondary),
        ),
      ),
    );
  }
}
