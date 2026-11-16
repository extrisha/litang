import 'package:flutter/material.dart';

import '../app_palette.dart';
import '../app_tokens.dart';

/// 详情页顶部的「标题卡」内容：大标题 + 副标题 + 标签行。
///
/// 迁移前同一个骨架在五个页面各写一遍（作业、学习通作业、学习通考试、
/// 一网畅学考试、论坛帖子），差异全在没人管的那几个数上：
///
/// | 页面 | 标题→副标题 | 副标题→标签 | 副标题字号 |
/// |---|---|---|---|
/// | 一网畅学作业 | 6 | 12 | footnote |
/// | 一网畅学考试 | 6 | 12 | footnote |
/// | 学习通作业 | 6 | 10 | footnote |
/// | 学习通考试 | 6 | 12 | footnote |
/// | 论坛帖子 | 4 | 8 | caption1 |
///
/// 现在只有一套：[AppSpace.tight]（6）和 [AppSpace.snug]（10），副标题统一
/// footnote。论坛那条"教师名"跟着降到同一档——它和课程名是同一类信息。
///
/// 只画内容，**不套 [AppCard]**：这几张卡的外面还要放正文、附件、动作栏，
/// 卡片壳留给调用方（和全站其它卡片的写法一致）。
class AppDetailHeader extends StatelessWidget {
  const AppDetailHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.extra,
    this.trailing,
    this.tags = const <Widget>[],
    this.titleMaxLines,
  });

  /// 主标题（课程名 / 作业名 / 考试名）：18 / w700
  final String title;

  /// 副标题（课程名 / 教师名）：footnote / 次要色
  final String? subtitle;

  /// 副标题下面的补充段落（学习通作业的"任务说明"这类多行文字）
  final String? extra;

  /// 标题行右侧的东西（评分徽章这类），和标题同一行、顶对齐
  final Widget? trailing;

  /// 标签行（状态、分数、类型）。用 [Wrap] 排，大字号下会换行而不是溢出。
  final List<Widget> tags;

  /// 标题最多几行；不传则不限（详情页标题通常要完整显示）
  final int? titleMaxLines;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final titleText = Text(
      title,
      maxLines: titleMaxLines,
      overflow: titleMaxLines == null ? null : TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: AppType.title3,
        fontWeight: FontWeight.w700,
        color: p.textPrimary,
        height: AppType.lineSnug,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (trailing == null)
          titleText
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(child: titleText),
              trailing!,
            ],
          ),
        if (subtitle != null) ...<Widget>[
          const SizedBox(height: AppSpace.tight),
          Text(
            subtitle!,
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
            ),
          ),
        ],
        if (extra != null) ...<Widget>[
          const SizedBox(height: AppSpace.snug),
          Text(
            extra!,
            style: TextStyle(
              fontSize: AppType.footnote,
              color: p.textSecondary,
              height: AppType.lineNormal,
            ),
          ),
        ],
        if (tags.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpace.snug),
          Wrap(spacing: AppSpace.xs, runSpacing: AppSpace.xs, children: tags),
        ],
      ],
    );
  }
}
