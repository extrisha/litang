import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_pressable.dart';
import 'app_spinner.dart';

/// 统一的「可点行」。
///
/// 设置页这类列表里，之前同一个页面出现三种行为：
///   * 有的行整行可点（`ListTile.onTap`），
///   * 有的行只有右侧小按钮能点（`trailing: TextButton`，`onTap` 忘了传），
///   * 内部模式入口还挂在 `GestureDetector.onLongPress` 上，连点击反馈都没有。
///
/// 反馈走**视觉**，不依赖震动：按下时整行叠一层方向性渐变（靠手指那侧深、
/// 另一侧淡，和 [AppPressable] 同一套），并让内容轻微内收。
/// 有些人常年关着系统震动，靠 HapticFeedback 做的"反馈"等于没有。
class AppTile extends StatelessWidget {
  const AppTile({
    super.key,
    required this.title,
    this.icon,
    this.leading,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.destructive = false,
    this.iconColor,
    this.role,
    this.busy = false,
  });

  final String title;
  final IconData? icon;

  /// 可选自定义左侧组件（优先于 [icon]，如插件自定义图标徽章）。
  final Widget? leading;

  final String? subtitle;

  /// 右侧内容（"清理"这种动作按钮、开关、箭头）。它自己也是热区——
  /// 点它会走它自己的回调，不会和整行的 [onTap] 打架。
  final Widget? trailing;

  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// 破坏性操作：图标与标题都用危险色
  final bool destructive;

  final Color? iconColor;

  /// 可选的多强调色语义角色：在启用多强调色皮肤时为行前小图标着色。
  final AppAccentRole? role;

  /// 正在执行中：右侧换成菊花，并禁止重复点击
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final roleColor = context.skin.roleOf(role)?.fg;
    final accent = destructive
        ? palette.danger
        : (iconColor ?? roleColor ?? palette.usstRedText);
    final enabled = (onTap != null || onLongPress != null) && !busy;

    return AppPressable(
      // 整行是热区：点 title、点 subtitle、点图标都算；trailing 自己有自己的回调
      onTap: enabled ? onTap : null,
      onLongPress: busy ? null : onLongPress,
      // 行是通栏的，高亮不圆角：圆角会在卡片边缘露出四个小方块
      builder: (context, pressed) => PressScaleContent(
        pressed: pressed,
        child: Material(
          type: MaterialType.transparency,
          child: ListTile(
            splashColor: Colors.transparent,
            leading:
                leading ??
                (icon == null
                    ? null
                    : Icon(
                        icon,
                        size: 20,
                        color: enabled ? accent : palette.textMuted,
                      )),
            title: Text(
              title,
              style: TextStyle(
                fontSize: AppType.body,
                color: destructive ? palette.danger : palette.textPrimary,
              ),
            ),
            subtitle: subtitle == null
                ? null
                : Text(
                    subtitle!,
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: palette.textSecondary,
                    ),
                  ),
            trailing: busy ? const AppSpinner.inline() : trailing,
          ),
        ),
      ),
    );
  }
}
