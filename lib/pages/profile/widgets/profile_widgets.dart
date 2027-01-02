import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../../../app_palette.dart';
import '../../../app_skin.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_pressable.dart';
import '../../../widgets/app_surfaces.dart';
import '../../../widgets/app_tile.dart';

/// 「我的」页顶部那张用户卡：头像 + 昵称 + 学号 / 学院班级。
///
/// 从 `profile_page._userCard` 抽出。原来它外面还套着 `AnimatedBuilder`
/// 监听登录态——那是页面的事，这里只吃「渲染需要的五个值」。
class ProfileUserCard extends StatelessWidget {
  const ProfileUserCard({
    super.key,
    required this.nickname,
    required this.avatar,
    required this.loggedIn,
    required this.studentId,
    required this.collegeLine,
    required this.onTap,
  });

  final String nickname;
  final String avatar;
  final bool loggedIn;

  /// 学号（未登录时不用）
  final String? studentId;

  /// 「学院 · 班级」；未登录时不显示
  final String collegeLine;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final avatarWidget = CircleAvatar(
      radius: 27,
      backgroundColor: p.redTint,
      child: Padding(
        padding: const EdgeInsets.all(AppSpace.xs),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            // 默认头像只在这一处兜底：页面传空串（还没设过头像）就落到 🎓
            avatar.isEmpty ? '🎓' : avatar,
            style: const TextStyle(fontSize: AppType.title1),
          ),
        ),
      ),
    );
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.md,
      ),
      child: Row(
        children: <Widget>[
          if (skin.usesMultiAccent)
            Container(
              padding: const EdgeInsets.all(AppSpace.xxs),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: p.usstRedText.withValues(alpha: 0.45),
                  width: 1.5,
                ),
              ),
              child: avatarWidget,
            )
          else
            avatarWidget,
          const SizedBox(width: AppSpace.md),
          Expanded(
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
                    '学号 ${studentId ?? ''}',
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
                    collegeLine,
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
          const SizedBox(width: AppSpace.sm),
          Icon(PhosphorIconsRegular.caretRight, size: 18, color: p.textMuted),
        ],
      ),
    );
  }
}

/// 页面底部的「退出登录」（整宽、危险色文字）。
class ProfileLogoutButton extends StatelessWidget {
  const ProfileLogoutButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return SizedBox(
      width: double.infinity,
      child: TextButton(
        onPressed: onPressed,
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
}

/// 等分列的一行入口卡片（3 个格子在窄屏也不换行、不留右侧空白）。
///
/// 原来用 `Wrap` + 固定 `width: 104`：屏幕越宽右侧留白越明显，第三张卡片
/// 换行时机还随屏宽漂移。
class ProfileEntryRow extends StatelessWidget {
  const ProfileEntryRow({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        for (var i = 0; i < children.length; i++) ...<Widget>[
          if (i > 0) const SizedBox(width: AppSpace.md),
          Expanded(child: children[i]),
        ],
      ],
    );
  }
}

/// 一格入口：图标 + 文字，整格可点。
class ProfileEntryCard extends StatelessWidget {
  const ProfileEntryCard({
    super.key,
    required this.icon,
    required this.label,
    this.role,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final AppAccentRole? role;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final roleColors = context.skin.roleOf(role);
    // 白卡片固定不动、只缩内容：以前整个 Material 一起缩，按下时左右会露出
    // 背后那块白卡片的两条边。
    return PressableCard(
      borderRadius: AppRadius.card,
      color: p.card,
      constraints: const BoxConstraints(minHeight: 88),
      // 宽度由外层 Expanded 给，别再写死 104
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.xs,
        vertical: AppSpace.md,
      ),
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          if (roleColors != null)
            AppIconBadge(icon: icon, role: role, size: 36)
          else
            Icon(icon, color: p.usstRedText, size: 26),
          const SizedBox(height: AppSpace.sm),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: AppType.subhead),
          ),
        ],
      ),
    );
  }
}

/// 分组里的一行（`AppTile` + 右箭头）。
class ProfileRowTile extends StatelessWidget {
  const ProfileRowTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.role,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final AppAccentRole? role;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // 统一走 AppTile：按下会变暗 + 轻微缩小。之前这里是裸 ListTile，全局关了
    // 水波纹之后只剩 8% 的 highlight，按下去几乎看不出反应。
    return AppTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      role: role,
      onTap: onTap,
      trailing: Icon(
        PhosphorIconsRegular.caretRight,
        size: 18,
        color: context.palette.textMuted,
      ),
    );
  }
}
