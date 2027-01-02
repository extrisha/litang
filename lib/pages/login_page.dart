import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/auth/cas_client.dart';
import '../data/auth/jwgl_auth.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_notice.dart';
import '../widgets/app_spinner.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/legal_documents.dart';

/// 教务系统登录页（统一身份认证 CAS）。
class LoginPage extends StatefulWidget {
  const LoginPage({super.key, this.auth, this.client});

  final JwglAuth? auth;
  final CasClient? client;

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final TextEditingController _idController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _captchaController = TextEditingController();

  /// 多次输错密码后 CAS 会要求验证码；这里存着图片和本次提交要用的 token
  CasCaptchaRequired? _captcha;

  /// 整个登录流程复用同一个 client：验证码是跟会话绑定的，换 client 就失效
  CasClient? _client;

  bool _busy = false;
  String? _error;
  bool _remember = true;
  bool _obscurePassword = true;
  bool _agreedLegal = false;

  static const String _consentRequiredError = '请先阅读并勾选同意隐私声明与免责声明';

  @override
  void dispose() {
    final client = _client;
    if (_busy && client != null) {
      (widget.auth ?? JwglAuth.instance).cancelLoginFor(client);
    }
    _idController.dispose();
    _passwordController.dispose();
    _captchaController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    if (!_agreedLegal) {
      setState(() => _error = _consentRequiredError);
      return;
    }
    final username = _idController.text.trim();
    final password = _passwordController.text;
    if (username.isEmpty || password.isEmpty) {
      setState(() => _error = '请填写学号和密码');
      return;
    }
    final captcha = _captcha;
    final code = _captchaController.text.trim();
    if (captcha != null && code.isEmpty) {
      setState(() => _error = '请输入验证码');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final client = _client ??= widget.client ?? CasClient();
    try {
      await (widget.auth ?? JwglAuth.instance).login(
        username,
        password,
        client: client,
        challenge: captcha,
        captchaCode: code,
        remember: _remember,
      );
      if (!mounted) {
        return;
      }
      _busy = false;
      Navigator.of(context).pop(true);
    } on CasCaptchaRequired catch (error) {
      // 需要验证码：把图片换成本次响应里的，让用户直接填
      if (mounted) {
        setState(() {
          _captcha = error;
          _error = error.displayMessage;
          _captchaController.clear();
        });
      }
    } on CasLoginException catch (error) {
      if (mounted) {
        setState(() {
          // 验证码走不通（比如 token 过期）就退回普通登录，下一次重新拿会话，
          // 免得卡在同一个失效的 challenge 上反复失败
          _captcha = null;
          _captchaController.clear();
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = '网络异常，请稍后重试');
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('登录教务系统')),
      body: AppScrollList.children(
        maxContentWidth: AppContentWidth.form,
        padding: const EdgeInsets.fromLTRB(
          AppSpace.xxl,
          AppSpace.xxl,
          AppSpace.xxl,
          AppSpace.xxxl,
        ),
        children: <Widget>[
          Icon(
            PhosphorIconsRegular.graduationCap,
            size: 56,
            color: p.usstRedText,
          ),
          const SizedBox(height: AppSpace.md),
          const Text(
            '使用统一身份认证登录',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppType.title3,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 28),
          TextField(
            controller: _idController,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: '学号',
              prefixIcon: Icon(PhosphorIconsRegular.identificationCard),
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _passwordController,
            obscureText: _obscurePassword,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: '密码',
              prefixIcon: const Icon(PhosphorIconsRegular.lock),
              suffixIcon: IconButton(
                tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                icon: Icon(
                  _obscurePassword
                      ? PhosphorIconsRegular.eye
                      : PhosphorIconsRegular.eyeSlash,
                ),
                onPressed: () =>
                    setState(() => _obscurePassword = !_obscurePassword),
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          if (_captcha != null) ...<Widget>[
            const SizedBox(height: AppSpace.tight),
            AppNoticeBlock(
              tone: AppNoticeTone.warning,
              message: '密码错误次数过多，需要输入验证码',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SizedBox(height: AppSpace.snug),
                  Row(
                    children: <Widget>[
                      // 验证码图片是跟这次会话绑定的，直接用内存里的字节渲染
                      ClipRRect(
                        borderRadius: BorderRadius.circular(AppRadius.xs),
                        child: Image.memory(
                          _captcha!.image,
                          width: 108,
                          height: 40,
                          fit: BoxFit.cover,
                          gaplessPlayback: true,
                        ),
                      ),
                      const SizedBox(width: AppSpace.md),
                      Expanded(
                        child: TextField(
                          controller: _captchaController,
                          keyboardType: TextInputType.text,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _submit(),
                          decoration: const InputDecoration(
                            labelText: '验证码',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '看不清可以点「登录」换一张；验证码和本次登录会话绑定，不要重启 App',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
          SwitchListTile(
            value: _remember,
            onChanged: (value) => setState(() => _remember = value),
            contentPadding: EdgeInsets.zero,
            title: const Text('记住登录', style: TextStyle(fontSize: AppType.body)),
            subtitle: Text(
              '学号密码用系统级加密（Keystore/Keychain）保存在本机，仅用于自动登录',
              style: TextStyle(
                fontSize: AppType.caption1,
                color: p.textSecondary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: <Widget>[
                const Expanded(
                  child: LegalAgreementLinksText(
                    prefix: '我已阅读并同意',
                    fontSize: AppType.footnote,
                  ),
                ),
                const SizedBox(width: AppSpace.sm),
                Semantics(
                  label: '同意隐私声明与免责声明',
                  checked: _agreedLegal,
                  child: Checkbox(
                    value: _agreedLegal,
                    activeColor: p.usstRed,
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _agreedLegal = value ?? false;
                            if (_agreedLegal &&
                                _error == _consentRequiredError) {
                              _error = null;
                            }
                          }),
                  ),
                ),
              ],
            ),
          ),
          if (_error != null) ...<Widget>[
            const SizedBox(height: AppSpace.md),
            AppNoticeBlock(
              tone: AppNoticeTone.danger,
              dense: true,
              margin: EdgeInsets.zero,
              message: _error!,
            ),
          ],
          const SizedBox(height: AppSpace.xxl),
          // 最小高度 48（iOS 的主按钮档位），大字号下跟着文案长高
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: FilledButton(
              onPressed: (_busy || !_agreedLegal) ? null : _submit,
              style: FilledButton.styleFrom(backgroundColor: p.usstRed),
              child: _busy ? const AppSpinner.onBrand() : const Text('登录'),
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          Text(
            '理堂为非官方个人学习项目。账号密码仅用于直接向学校官方统一身份认证系统发起登录校验，'
            '绝不上传至开发者或任何第三方服务器，亦不写入日志；勾选「记住登录」后将通过系统密钥库'
            '（Android Keystore / iOS Keychain / Windows 凭据存储）加密保存于本机。',
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
              height: AppType.lineLoose,
            ),
          ),
        ],
      ),
    );
  }
}
