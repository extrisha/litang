import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';

/// 提示块的语气。**只有这五种**，别再在页面里现选底色。
enum AppNoticeTone { info, success, warning, danger, neutral }

/// 页面里的「有色提示块」：离线提示、登录失效、时段冲突、表单错误……
///
/// 之前这些是散在十个页面里的手拼 `Container`：底色用 `warningFaint` /
/// `warningBg` / `dangerBg` / `infoBg` 各一档，内边距 8 / 10 / 12，圆角
/// `xs` / `sm` / `md`，有的带 0.8 描边有的不带，图标 14/15/16——
/// 同样是"这条要你看一眼"，在四个页面里是四种块。
///
/// 现在按语义只留五档语气，块的样子只有一份：
///   * 底色 = 该语气的浅底，文字/图标 = 该语气的深色，外加 0.8px 同色描边；
///   * [dense] 用在卡片内部（caption1、8 内边距、小圆角），默认档给页面级提示；
///   * [child] 用来塞复杂内容（验证码那一行），[action] 是右侧动作（重试/重选）。
class AppNoticeBlock extends StatelessWidget {
  const AppNoticeBlock({
    super.key,
    this.title,
    this.message,
    this.child,
    this.icon,
    this.tone = AppNoticeTone.info,
    this.dense = false,
    this.action,
    this.margin,
  }) : assert(message != null || child != null, '提示块至少要有一句话或一段内容');

  final String? title;
  final String? message;

  /// 复杂内容（多行控件），会放在消息下面
  final Widget? child;

  /// 不传就按语气给一个默认图标
  final IconData? icon;

  final AppNoticeTone tone;

  /// 卡片内部用紧凑档
  final bool dense;

  /// 右侧动作（「重试」「重选」这类），自己带点击回调
  final Widget? action;

  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final (Color bg, Color fg, Color border) = switch (tone) {
      AppNoticeTone.info => (p.infoBg, p.info, p.info.withValues(alpha: 0.28)),
      AppNoticeTone.success => (
        p.successFaint,
        p.successText,
        p.successBorderSoft,
      ),
      AppNoticeTone.warning => (p.warningBg, p.warningText, p.warningBorder),
      AppNoticeTone.danger => (p.dangerBg, p.danger, p.dangerBorder),
      AppNoticeTone.neutral => (p.surfaceMuted, p.textSecondary, p.border),
    };
    final iconData =
        icon ??
        switch (tone) {
          AppNoticeTone.info => PhosphorIconsRegular.info,
          AppNoticeTone.success => PhosphorIconsRegular.checkCircle,
          AppNoticeTone.warning => PhosphorIconsRegular.warning,
          AppNoticeTone.danger => PhosphorIconsRegular.warningCircle,
          AppNoticeTone.neutral => PhosphorIconsRegular.info,
        };
    final textSize = dense ? AppType.caption1 : AppType.footnote;

    return Container(
      margin: margin,
      padding: EdgeInsets.all(dense ? AppSpace.sm : AppSpace.md),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(
          dense ? AppRadius.sm : AppRadius.md,
        ),
        border: Border.all(color: border, width: 0.8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(iconData, size: dense ? 14 : 16, color: fg),
          SizedBox(width: dense ? AppSpace.tight : AppSpace.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (title != null)
                  Text(
                    title!,
                    style: TextStyle(
                      fontSize: textSize,
                      fontWeight: FontWeight.w600,
                      height: AppType.lineSnug,
                      color: fg,
                    ),
                  ),
                if (title != null && (message != null || child != null))
                  const SizedBox(height: AppSpace.xxs),
                if (message != null)
                  Text(
                    message!,
                    style: TextStyle(
                      fontSize: textSize,
                      height: AppType.lineNormal,
                      color: fg,
                    ),
                  ),
                ?child,
              ],
            ),
          ),
          if (action != null) ...<Widget>[
            const SizedBox(width: AppSpace.sm),
            action!,
          ],
        ],
      ),
    );
  }
}
