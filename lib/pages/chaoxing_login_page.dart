import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/chaoxing/chaoxing_auth.dart';
import '../data/chaoxing/web_cookie_bridge.dart';
import '../services/webview_env.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_progress.dart';
import '../widgets/app_spinner.dart';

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
    if (uri == null || uri.scheme != 'https') return false;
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
    // 它的中转页也会触发 onLoadStop。以前这里只排除了 passport 和 auth，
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
  InAppWebViewController? _controller;
  bool _ready = false;
  bool _supported = false;
  bool _loading = true;
  bool _finishing = false;
  bool _autoLoginAttempted = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final ok = await AppWebViewEnv.ensureInitialized();
    if (!mounted) return;
    setState(() {
      _ready = true;
      _supported = ok;
      if (!ok) _loading = false;
    });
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
    try {
      final current = (await controller.getUrl())?.toString();
      if (!mounted ||
          current == null ||
          !ChaoxingLoginPage.isOfficialLoginPage(current)) {
        return;
      }

      final userJs = jsonEncode(username);
      final passJs = jsonEncode(password);
      await controller.evaluateJavascript(
        source:
            '''
        (function () {
          var phone = document.getElementById('phone');
          var pwd = document.getElementById('pwd');
          if (phone) phone.value = $userJs;
          if (pwd) pwd.value = $passJs;
          if (typeof loginByPhoneAndPwd === 'function') {
            loginByPhoneAndPwd();
          }
        })();
      ''',
      );
    } catch (e) {
      // 页面结构变化/注入失败就退回手动登录，不阻塞用户。
      debugPrint('[chaoxing_login] 自动填表失败: ${e.runtimeType}');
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
        if (ModalRoute.of(context)?.isCurrent ?? true) {
          Navigator.of(context).pop(true);
        } else {
          setState(() => _finishing = false);
        }
      } else {
        setState(() {
          _finishing = false;
          _error = '登录状态无效，请重新登录';
        });
      }
    } catch (e) {
      debugPrint('[chaoxing_login] 读取登录状态失败: ${e.runtimeType}');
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
      body: !_ready
          ? const AppProgressBar()
          : !_supported
          ? _message(
              AppWebViewEnv.runtimeMissing
                  ? '系统缺少 Microsoft Edge WebView2 运行时，无法使用网页登录'
                  : '当前平台暂不支持内嵌网页登录',
            )
          : AppCenteredContainer(
              maxWidth: AppContentWidth.form,
              child: Column(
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
                        InAppWebView(
                          webViewEnvironment: AppWebViewEnv.environment,
                          initialUrlRequest: URLRequest(
                            url: WebUri(ChaoxingLoginPage.loginUrl),
                          ),
                          initialSettings: InAppWebViewSettings(
                            javaScriptEnabled: true,
                            useShouldOverrideUrlLoading: true,
                            supportMultipleWindows: false,
                          ),
                          onWebViewCreated: (controller) {
                            _controller = controller;
                            if (mounted) setState(() {});
                          },
                          shouldOverrideUrlLoading: (controller, action) async {
                            final url = action.request.url?.toString() ?? '';
                            return ChaoxingLoginPage.isAllowedNavigation(url)
                                ? NavigationActionPolicy.ALLOW
                                : NavigationActionPolicy.CANCEL;
                          },
                          onLoadStart: (controller, url) {
                            if (!mounted) return;
                            setState(() {
                              _loading = true;
                              if (!_finishing) _error = null;
                            });
                          },
                          onLoadStop: (controller, url) {
                            if (!mounted) return;
                            setState(() => _loading = false);
                            final currentUrl = url?.toString() ?? '';
                            if (!_finishing &&
                                ChaoxingLoginPage.looksLoggedIn(currentUrl)) {
                              unawaited(_finish());
                              return;
                            }
                            if (!_autoLoginAttempted &&
                                ChaoxingLoginPage.isOfficialLoginPage(
                                  currentUrl,
                                ) &&
                                (widget.username?.isNotEmpty ?? false) &&
                                (widget.password?.isNotEmpty ?? false)) {
                              _autoLoginAttempted = true;
                              unawaited(_autoFillAndSubmit());
                            }
                          },
                        ),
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
