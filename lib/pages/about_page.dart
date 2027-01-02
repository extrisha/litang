import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import '../build_info.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_tile.dart';
import '../widgets/app_toast.dart';
import '../widgets/legal_documents.dart';

/// 关于：联系方式、隐私声明、免责声明与开源许可。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  /// 分组头：上方留白由页面里的 `SizedBox` 控（原来是 4/0/4/8）。
  static const EdgeInsets _groupHeaderPadding = EdgeInsets.fromLTRB(
    AppSpace.xs,
    0,
    AppSpace.xs,
    AppSpace.sm,
  );

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      // 栏底色/去 tint 由 appBarTheme 统一给
      appBar: AppBar(title: const Text('关于')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final hPad = AppLayout.horizontalInset(
            constraints.maxWidth,
            maxContentWidth: AppContentWidth.reading,
            minHorizontal: AppSpace.pageH,
          );
          return AppScrollList.children(
            padding: EdgeInsets.fromLTRB(
              hPad,
              AppSpace.xxl,
              hPad,
              AppSpace.xxxl,
            ),
            children: <Widget>[
              Center(
                child: Column(
                  children: <Widget>[
                    Container(
                      width: 76,
                      height: 76,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(AppRadius.xxl),
                        border: Border.all(color: p.border, width: 0.6),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 76,
                        height: 76,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(height: AppSpace.md),
                    const Text(
                      '理堂',
                      style: TextStyle(
                        fontSize: AppType.title2,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: AppSpace.xs),
                    FutureBuilder<PackageInfo>(
                      future: _packageInfo,
                      builder: (context, snap) => Text(
                        snap.data == null ? '' : '版本 ${snap.data!.version}',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    // 同版本号重打包时靠这行区分：装的到底是哪一次构建
                    if (BuildInfo.hasStamp) ...<Widget>[
                      const SizedBox(height: AppSpace.xxs),
                      Text(
                        '构建于 ${BuildInfo.label}',
                        style: TextStyle(
                          fontSize: AppType.caption2,
                          color: p.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.tight),
                    Text(
                      '上海理工大学校园助手 · 非官方个人学习项目',
                      style: TextStyle(
                        fontSize: AppType.caption1,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 28),
              const AppGroupHeader('联系方式', padding: _groupHeaderPadding),
              AppListGroup(
                children: <Widget>[
                  _row(
                    icon: PhosphorIconsRegular.envelope,
                    title: kLegalContactEmail,
                    subtitle: '意见反馈与侵权联系',
                    role: AppAccentRole.academic,
                    onTap: _openMail,
                  ),
                ],
              ),
              const AppGroupHeader('声明与协议', padding: _groupHeaderPadding),
              AppListGroup(
                children: <Widget>[
                  _row(
                    icon: PhosphorIconsRegular.shieldCheck,
                    title: '隐私声明',
                    subtitle: '凭据本地加密、权限用途与数据边界',
                    role: AppAccentRole.dorm,
                    onTap: () =>
                        showLegalDocumentSheet(context, kPrivacyPolicyDoc),
                  ),
                  _row(
                    icon: PhosphorIconsRegular.fileText,
                    title: '免责声明与使用须知',
                    subtitle: '非官方学习声明、数据来源与侵权联系',
                    role: AppAccentRole.dorm,
                    onTap: () =>
                        showLegalDocumentSheet(context, kDisclaimerDoc),
                  ),
                  _row(
                    icon: PhosphorIconsRegular.scales,
                    title: '开源协议与第三方许可',
                    subtitle: 'GNU General Public License v3.0',
                    role: AppAccentRole.dorm,
                    onTap: () => showLicensePage(
                      context: context,
                      applicationName: '理堂',
                      applicationLegalese: 'GNU GPL v3.0 · 个人学习项目，仅供学习交流使用',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 28),
              Center(
                child: Text(
                  '理堂为个人独立开发的非官方学习项目，与上海理工大学无任何隶属关系。\n'
                  '所有内容仅供个人学习与交流使用，如有侵权请联系 $kLegalContactEmail 删除。',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    height: AppType.lineLoose,
                    color: p.textMuted,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openMail() async {
    final uri = Uri(scheme: 'mailto', path: kLegalContactEmail);
    try {
      final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!ok && mounted) {
        AppToast.show(context, '未找到可用的邮件应用');
      }
    } catch (e) {
      debugPrint('[about] 打开邮件应用失败: $e');
      if (mounted) {
        AppToast.show(context, '未找到可用的邮件应用');
      }
    }
  }

  /// 分组里的可点行：走 [AppTile]，按下和「设置」「我的」一样是整行变暗 +
  /// 内容内收（裸 `ListTile` 在全局关了水波之后按下去几乎没反应）。
  Widget _row({
    required IconData icon,
    required String title,
    String? subtitle,
    AppAccentRole? role,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      role: role,
      trailing:
          trailing ??
          (onTap != null
              ? Icon(
                  PhosphorIconsRegular.caretRight,
                  size: 18,
                  color: context.palette.textMuted,
                )
              : null),
      onTap: onTap,
    );
  }
}
