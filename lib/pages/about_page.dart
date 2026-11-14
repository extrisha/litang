import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../widgets/app_toast.dart';
import '../app_theme.dart';
import '../app_tokens.dart';
import '../build_info.dart';

/// 关于：只有作者信息与开源协议，不再兼做设置入口。
class AboutPage extends StatefulWidget {
  const AboutPage({super.key});

  @override
  State<AboutPage> createState() => _AboutPageState();
}

class _AboutPageState extends State<AboutPage> {
  late final Future<PackageInfo> _packageInfo = PackageInfo.fromPlatform();

  static const String _repoGithub = 'https://github.com/extrisha/litang';
  static const String _repoGitee = 'https://gitee.com/extrisha/litang';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('关于'),
        backgroundColor: AppColors.bg,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 32),
        children: <Widget>[
          Center(
            child: Column(
              children: <Widget>[
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    color: AppColors.usstRed,
                    borderRadius: BorderRadius.circular(AppRadius.xxl),
                  ),
                  alignment: Alignment.center,
                  child: const Text(
                    '理',
                    style: TextStyle(
                      fontSize: AppType.display,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '理堂',
                  style: TextStyle(
                    fontSize: AppType.title2,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                FutureBuilder<PackageInfo>(
                  future: _packageInfo,
                  builder: (context, snap) => Text(
                    snap.data == null ? '' : '版本 ${snap.data!.version}',
                    style: const TextStyle(
                      fontSize: AppType.footnote,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                // 同版本号重打包时靠这行区分：装的到底是哪一次构建
                if (BuildInfo.hasStamp) ...<Widget>[
                  const SizedBox(height: 2),
                  Text(
                    '构建于 ${BuildInfo.label}',
                    style: const TextStyle(
                      fontSize: AppType.caption2,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                const Text(
                  '上海理工大学校园助手 · 非官方个人项目',
                  style: TextStyle(
                    fontSize: AppType.caption1,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          _sectionTitle('作者'),
          _group(<Widget>[
            _row(
              icon: Icons.person_outline,
              title: 'Xtris',
              subtitle: '独立开发与维护',
            ),
            _row(
              icon: Icons.code,
              title: 'GitHub 仓库',
              subtitle: _repoGithub,
              onTap: () => _open(_repoGithub),
            ),
            _row(
              icon: Icons.link,
              title: 'Gitee 仓库',
              subtitle: _repoGitee,
              onTap: () => _open(_repoGitee),
            ),
          ]),
          _sectionTitle('开源协议'),
          _group(<Widget>[
            _row(
              icon: Icons.gavel_outlined,
              title: 'GNU General Public License v3.0',
              subtitle: '点击查看第三方开源许可',
              trailing: const Icon(
                Icons.chevron_right,
                size: 18,
                color: AppColors.textMuted,
              ),
              onTap: () => showLicensePage(
                context: context,
                applicationName: '理堂',
                applicationLegalese: 'GPL-3.0 · 作者 Xtris',
              ),
            ),
          ]),
          const SizedBox(height: 28),
          const Center(
            child: Text(
              '理堂与上海理工大学无隶属关系，\n所有数据来自学校公开系统，仅供个人学习使用。',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppType.caption1,
                height: 1.6,
                color: AppColors.textMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (!mounted) return;
      AppToast.show(context, '打不开链接');
    }
  }

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: AppType.footnote,
        fontWeight: FontWeight.w600,
        color: AppColors.textSecondary,
      ),
    ),
  );

  Widget _group(List<Widget> children) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      if (i > 0) {
        rows.add(
          const Divider(
            height: 0.6,
            thickness: 0.6,
            indent: 52,
            color: AppColors.pressOverlay,
          ),
        );
      }
      rows.add(children[i]);
    }
    // 用 Material 而不是 Container：ListTile 的水波纹画在最近的 Material 上，
    // 外面套一层带背景色的 DecoratedBox 会把它盖住（框架会直接 assert）。
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      clipBehavior: Clip.antiAlias,
      child: Column(children: rows),
    );
  }

  Widget _row({
    required IconData icon,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return ListTile(
      leading: Icon(icon, size: 20, color: AppColors.usstRed),
      title: Text(title, style: const TextStyle(fontSize: AppType.body)),
      subtitle: subtitle == null
          ? null
          : Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: AppType.caption1,
                color: AppColors.textSecondary,
              ),
            ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}
