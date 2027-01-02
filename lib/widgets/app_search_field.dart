import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_skin.dart';
import '../app_tokens.dart';
import 'app_pressable.dart';

/// 页面级搜索框（白底 + 细边 + 放大镜 + 清空键）。
///
/// 统一前同一种东西至少有三种写法：首页用 `fill 12%` 的浅底、搜索页用带投影的
/// 白胶囊、「教室与排课」两个 tab 各写一份（参数还不一样：高 40 / 42、图标 17 / 18、
/// 字号 subhead / body）。现在这一个组件覆盖页面内的搜索框；首页那种"就地过滤"
/// 的浅底样式保留例外（它在列表顶栏里，视觉上要更轻）。
class AppSearchField extends StatelessWidget {
  const AppSearchField({
    super.key,
    required this.controller,
    this.hintText = '搜索',
    this.focusNode,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.tooltip = '清空搜索词',
    this.minHeight = 40,
    this.autofocus = false,
    this.boxShadow,
  });

  final TextEditingController controller;
  final String hintText;
  final FocusNode? focusNode;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final String tooltip;
  final double minHeight;
  final bool autofocus;
  final List<BoxShadow>? boxShadow;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final skin = context.skin;
    final filled = skin.searchFilled;
    final navNoticeRole = skin.roleOf(AppAccentRole.navNotice);
    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.only(left: AppSpace.snug, right: AppSpace.xs),
      decoration: BoxDecoration(
        color: filled ? p.surfaceMuted : p.card,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: filled ? p.borderStrong : p.border,
          width: 0.8,
        ),
        boxShadow: boxShadow,
      ),
      child: Row(
        children: <Widget>[
          Icon(
            PhosphorIconsRegular.magnifyingGlass,
            size: 17,
            color: filled
                ? (navNoticeRole?.fg ?? p.usstRedText)
                : p.textSecondary,
          ),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              autofocus: autofocus,
              cursorColor: p.usstRedText,
              textInputAction: TextInputAction.search,
              style: TextStyle(fontSize: AppType.body, color: p.textPrimary),
              decoration: InputDecoration(
                hintText: hintText,
                hintStyle: TextStyle(
                  fontSize: AppType.footnote,
                  color: p.textMuted,
                ),
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: onChanged,
              onSubmitted: onSubmitted,
            ),
          ),
          // 有内容才出现清空键：扩充为 36×40 透明热区，不增高搜索框又减少误触
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) {
                return const SizedBox(width: AppSpace.sm);
              }
              return AppPressable(
                tooltip: tooltip,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                onTap: () {
                  controller.clear();
                  if (onClear != null) {
                    onClear!();
                  } else {
                    onChanged?.call('');
                  }
                },
                child: SizedBox(
                  width: 44,
                  height: minHeight,
                  child: Center(
                    child: Icon(
                      PhosphorIconsFill.xCircle,
                      size: 16,
                      color: p.textMuted,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
