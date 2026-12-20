import 'package:flutter/material.dart';

import '../../app_palette.dart';
import '../../app_skin.dart';
import '../../app_tokens.dart';
import '../../data/ext/ext_models.dart';
import '../../widgets/app_surfaces.dart';

/// 白名单插件自身图标名到 Material Icons 的映射。
IconData extPackageSymbolIcon(String name) => switch (name) {
  'rate_review' => Icons.rate_review_outlined,
  'forum' => Icons.forum_outlined,
  'apps' => Icons.apps_rounded,
  'explore' => Icons.explore_outlined,
  'bookmark' => Icons.bookmark_outline,
  'star' => Icons.star_outline_rounded,
  'qr_code' => Icons.qr_code_rounded,
  'palette' => Icons.palette_outlined,
  'school' => Icons.school_outlined,
  'calendar' => Icons.calendar_today_outlined,
  'map' => Icons.map_outlined,
  'bolt' => Icons.bolt_rounded,
  'book' => Icons.menu_book_outlined,
  'sparkles' => Icons.auto_awesome_outlined,
  'layers' => Icons.layers_outlined,
  'tune' => Icons.tune_rounded,
  'widgets' => Icons.widgets_outlined,
  'code' => Icons.code_rounded,
  'coffee' => Icons.coffee_outlined,
  'brush' => Icons.brush_outlined,
  _ => Icons.extension_outlined,
};

AppAccentRole _resolveRole(ExtPackage package) {
  final roleName = package.icon?.role;
  if (roleName != null) {
    for (final role in AppAccentRole.values) {
      if (role.name == roleName) return role;
    }
  }
  if (package.isTheme) return AppAccentRole.grades;
  if (package.hasUi) return AppAccentRole.academic;
  return AppAccentRole.space;
}

/// 扩展自身图标渲染组件（支持 PNG/WebP 图片、Emoji 与白名单图标名）。
///
/// 仅用于扩展管理列表、安装/详情弹窗等插件内部场景；主导航槽位仍由 `navSlot.icon`
/// 单独声明并保持宿主统一的线框矢量风格。
class ExtPluginIcon extends StatelessWidget {
  const ExtPluginIcon({
    super.key,
    required this.package,
    this.enabled = true,
    this.size = 36,
  });

  final ExtPackage package;
  final bool enabled;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final role = _resolveRole(package);
    final roleColors = enabled ? context.skin.roleOf(role) : null;
    final icon = package.icon;

    if (icon != null &&
        icon.kind == ExtPackageIconKind.image &&
        icon.imageBytes != null) {
      final image = Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: p.surfaceSubtle,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: roleColors?.border ?? p.border, width: 0.8),
        ),
        clipBehavior: Clip.antiAlias,
        child: Image.memory(
          icon.imageBytes!,
          width: size,
          height: size,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.medium,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Icon(
            Icons.extension_outlined,
            size: size * 0.52,
            color: roleColors?.fg ?? p.textMuted,
          ),
        ),
      );
      return enabled ? image : Opacity(opacity: 0.45, child: image);
    }

    if (icon != null &&
        icon.kind == ExtPackageIconKind.emoji &&
        icon.emoji != null) {
      final bg = enabled ? (roleColors?.bg ?? p.surfaceMuted) : p.surfaceMuted;
      final border = enabled ? (roleColors?.border ?? p.border) : p.border;
      final box = Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: border, width: 0.8),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.xs),
            child: Text(
              icon.emoji!,
              style: const TextStyle(
                fontSize: AppType.title2,
                height: AppType.lineSingle,
              ),
            ),
          ),
        ),
      );
      return enabled ? box : Opacity(opacity: 0.5, child: box);
    }

    final symbol =
        icon?.kind == ExtPackageIconKind.symbol && icon?.symbolName != null
        ? extPackageSymbolIcon(icon!.symbolName!)
        : (package.isTheme
              ? Icons.palette_outlined
              : (package.hasUi
                    ? Icons.extension_outlined
                    : Icons.settings_ethernet));
    return AppIconBadge(
      icon: symbol,
      size: size,
      role: enabled ? role : null,
      tone: AppIconTone.neutral,
    );
  }
}
