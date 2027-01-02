import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_motion.dart';
import 'app_spinner.dart';

/// 统一的「加载中 / 失败 / 空」三态占位。
///
/// 之所以要统一：多个页面在没有错误状态的情况下，把「请求失败」直接渲染成
/// 「暂无数据」——用户看到的是「你没有成绩/没有排名」，而真相是没取到。
/// 这种误导没法靠看代码发现，只能靠统一的结构强制区分。
///
/// 判定优先级：`loading` → `error` → `emptyText`。页面在开始请求时应先清空
/// `error`，否则会出现「正在加载但还显示上一次的错误」。
class AsyncStateView extends StatelessWidget {
  const AsyncStateView({
    super.key,
    this.loading = false,
    this.error,
    this.emptyText,
    this.onRetry,
    this.retryLabel = '重试',
    this.secondaryLabel,
    this.onSecondary,
    this.errorIcon = PhosphorIconsRegular.cloudSlash,
    this.emptyIcon = PhosphorIconsRegular.tray,
    this.compact = false,
    this.loadingText,
  });

  /// 正在加载
  final bool loading;

  /// 失败原因；非空时优先于空态展示
  final String? error;

  /// 确实没有数据时的文案；为 null 表示不展示空态
  final String? emptyText;

  /// 失败时的重试回调；为 null 则不显示按钮
  final VoidCallback? onRetry;

  final String retryLabel;

  /// 第二动作（如「在网页中打开」）。和 [onSecondary] 都存在时才显示。
  ///
  /// 有些页面的失败态除了重试还提供一条兜底路径，硬塞进 [onRetry] 会丢功能。
  final String? secondaryLabel;
  final VoidCallback? onSecondary;
  final IconData errorIcon;
  final IconData emptyIcon;

  /// 嵌在卡片内部时用更紧凑的间距
  final bool compact;

  /// 加载态下面的一行说明（可选）。
  ///
  /// 慢查询（比如全校排课要跨学期捞几千条）光一个菊花说明不了在等什么，
  /// 这里可以写「正在查询全校排课库…」；代价是这一态的跨页样式多一种写法，
  /// 所以只在确实需要解释等待原因时传。
  final String? loadingText;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (loading) {
      return MotionSwitcher(
        child: Padding(
          key: const ValueKey<String>('loading'),
          padding: EdgeInsets.symmetric(vertical: compact ? AppSpace.xl : 48),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                // iOS 菊花的默认形态是灰的：页面级"正在取数"一律用它，
                // 品牌红只留给按钮上的主动作。这样任何页面的加载态都长一样。
                const AppSpinner(),
                if (loadingText != null) ...<Widget>[
                  const SizedBox(height: AppSpace.md),
                  Text(
                    loadingText!,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: AppType.subhead,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    }

    final message = error ?? emptyText;
    if (message == null) {
      // 什么都不渲染时也要过一层 MotionSwitcher：否则「加载中 → 页面自己画正文」
      // 这条最常见的路径会直接硬切，前面两态的淡入等于白做。
      return const MotionSwitcher(
        child: SizedBox.shrink(key: ValueKey<String>('none')),
      );
    }

    final isError = error != null;
    final hasSecondary = onSecondary != null && secondaryLabel != null;
    return MotionSwitcher(
      child: Padding(
        key: ValueKey<String>('${isError ? 'error' : 'empty'}:$message'),
        padding: EdgeInsets.symmetric(
          horizontal: AppSpace.xxl,
          vertical: compact ? AppSpace.lg : 40,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              isError ? errorIcon : emptyIcon,
              size: compact ? 32 : 48,
              color: p.textSecondary,
            ),
            SizedBox(height: compact ? 8 : 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? AppType.footnote : AppType.body,
                color: p.textSecondary,
                height: AppType.lineNormal,
              ),
            ),
            if (isError && (onRetry != null || hasSecondary)) ...<Widget>[
              SizedBox(height: compact ? 10 : 16),
              // 用 Wrap 而不是 Row：窄屏 + 两个按钮时不会溢出
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  if (onRetry != null)
                    OutlinedButton.icon(
                      onPressed: onRetry,
                      icon: const Icon(
                        PhosphorIconsRegular.arrowClockwise,
                        size: 16,
                      ),
                      label: Text(retryLabel),
                    ),
                  if (hasSecondary)
                    FilledButton(
                      onPressed: onSecondary,
                      style: FilledButton.styleFrom(backgroundColor: p.usstRed),
                      child: Text(secondaryLabel!),
                    ),
                ],
              ),
            ] else if (!isError && hasSecondary) ...<Widget>[
              // 空态也能带一个动作（「重置筛选条件」「清除搜索」）：
              // 以前这种空态只能手写「图标 + 文案 + 按钮」，样式和这里对不齐
              SizedBox(height: compact ? 10 : 16),
              OutlinedButton(
                onPressed: onSecondary,
                child: Text(secondaryLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
