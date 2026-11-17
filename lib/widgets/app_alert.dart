import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import 'app_pressable.dart';

/// 弹窗里的一个按钮。
///
/// [result] 是按下后 `Navigator.pop` 回传的值——调用方通常写成
/// `final ok = await showAppDialog<bool>(...)`，用 `AppAlertAction(result: true)`
/// 表示"确认"，就不用每次手写 `Navigator.pop(dialogContext, true)`。
class AppAlertAction<T> {
  const AppAlertAction({
    required this.label,
    this.result,
    this.destructive = false,
    this.color,
    this.onPressed,
    this.dismiss = true,
    this.isCancel,
  });

  final String label;

  /// 回传给 `showAppDialog` 的值
  final T? result;

  /// 破坏性操作（删除、退出）：文字用危险色
  final bool destructive;

  /// 自定义文字色，优先于 [destructive] 与「取消类」的默认取色。
  ///
  /// 「暂离」这类**警告级**确认按钮就是靠它拿到 `palette.warning` 的：
  /// 之前调用方传了颜色但这里没有入口，参数等于白传。
  final Color? color;

  /// 额外的副作用（回传值之外还要做的事）
  final VoidCallback? onPressed;

  /// 点下后是否关闭弹窗。`false` 用于「重试」「手动下载」这类原地继续的操作。
  final bool dismiss;

  /// 明确的「取消类」按钮：字重更粗、文字用次要色。
  ///
  /// 不传时退回按文案猜（`取消` / `关闭` / `知道了`）——那是历史实现，改文案就会
  /// 丢样式，所以新代码请显式传。
  final bool? isCancel;
}

/// iOS `UIAlertController` 观感的弹窗。
///
/// Material 的 `AlertDialog` 是「标题左对齐 + 按钮挤在右下角」，和 iOS 差得很远：
/// iOS 是 **270 宽的小卡片、标题与正文居中、按钮横向等分并用 0.5px 细线隔开**，
/// 破坏性操作用红字、取消按钮字重更粗。
///
/// 这个组件只管外观；转场动画（放大落位 + 淡入）仍由 `showAppDialog` 提供。
class AppAlertDialog<T> extends StatelessWidget {
  const AppAlertDialog({
    super.key,
    this.title,
    this.titleWidget,
    this.message,
    this.body,
    this.actions = const <AppAlertAction<Never>>[],
    this.width = 270,
  });

  /// 标题（居中、16pt semibold）
  final String? title;

  /// 需要图标 + 文字的标题时用它，替代 [title]
  final Widget? titleWidget;

  /// 正文（居中、13pt 次要色）；和 [body] 二选一
  final String? message;

  /// 复杂内容（输入框、列表等），替代 [message]
  final Widget? body;

  final List<AppAlertAction<T>> actions;

  final double width;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Center(
      child: SizedBox(
        width: width,
        child: Material(
          color: palette.card,
          borderRadius: BorderRadius.circular(AppRadius.card),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.xl,
                  AppSpace.lg,
                  AppSpace.lg,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (titleWidget != null)
                      DefaultTextStyle.merge(
                        style: TextStyle(
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                          height: AppType.lineSnug,
                        ),
                        textAlign: TextAlign.center,
                        child: titleWidget!,
                      )
                    else if (title != null)
                      Text(
                        title!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.headline,
                          fontWeight: FontWeight.w600,
                          color: palette.textPrimary,
                          height: AppType.lineSnug,
                        ),
                      ),
                    if (message != null) ...<Widget>[
                      const SizedBox(height: AppSpace.sm),
                      Text(
                        message!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: AppType.subhead,
                          color: palette.textSecondary,
                          height: AppType.lineNormal,
                        ),
                      ),
                    ],
                    if (body != null) ...<Widget>[
                      const SizedBox(height: AppSpace.md),
                      body!,
                    ],
                  ],
                ),
              ),
              if (actions.isNotEmpty) ..._buildActions(context),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildActions(BuildContext context) {
    final line = Divider(
      height: 0.5,
      thickness: 0.5,
      color: context.palette.border,
    );

    // 1~2 个按钮横排等分（iOS 的标准形态），3 个以上改竖排
    //
    // 高度不再写死 44：大字号下（2.5x 起）44 会把两行文案裁掉一半，而 Text
    // 被压住不会抛 overflow 异常，测试也抓不到。改成「最小高度」由 _button
    // 自己保证，文案变长时整行跟着长高。
    if (actions.length <= 2) {
      return <Widget>[
        line,
        IntrinsicHeight(
          child: Row(
            children: <Widget>[
              for (var i = 0; i < actions.length; i++) ...<Widget>[
                if (i > 0)
                  VerticalDivider(
                    width: 0.5,
                    thickness: 0.5,
                    color: context.palette.border,
                  ),
                Expanded(
                  child: _button(context, actions[i], isCancel: _isCancel(i)),
                ),
              ],
            ],
          ),
        ),
      ];
    }

    return <Widget>[
      for (var i = 0; i < actions.length; i++) ...<Widget>[
        line,
        SizedBox(
          width: double.infinity,
          child: _button(context, actions[i], isCancel: _isCancel(i)),
        ),
      ],
    ];
  }

  /// 取消类按钮：iOS 会把它加粗。约定「取消」永远放最后一个或第一个由调用方决定，
  /// 显式传了 [AppAlertAction.isCancel] 就用它，否则按文案猜（历史行为）。
  bool _isCancel(int index) {
    final explicit = actions[index].isCancel;
    if (explicit != null) return explicit;
    final label = actions[index].label;
    return label == '取消' || label == '关闭' || label == '知道了';
  }

  Widget _button(
    BuildContext context,
    AppAlertAction<T> action, {
    required bool isCancel,
  }) {
    final palette = context.palette;
    final color =
        action.color ??
        (action.destructive
            ? palette.danger
            : (isCancel ? palette.textSecondary : palette.usstRedText));
    return AppPressable(
      onTap: () {
        if (action.dismiss) {
          Navigator.of(context).pop(action.result);
        }
        action.onPressed?.call();
      },
      // 最小 44dp 的点击热区（iOS 的规范值）：文案在大字号下换行时，
      // 由内容决定实际高度，而不是被固定高度裁掉。
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
          child: Center(
            child: Text(
              action.label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: AppType.callout,
                fontWeight: isCancel ? FontWeight.w600 : FontWeight.w400,
                color: color,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
