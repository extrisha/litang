import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../widgets/app_surfaces.dart';

/// 内部模式页里的白色分组卡片（标题 + 若干行控件）。
///
/// 单独抽出来是因为这个页面有六七组设置，重复写一遍 `Container + BorderRadius`
/// 很容易改了一处忘另一处。
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppCard(
      // **不要给左右内边距**：里面的 SwitchListTile / AppTile 按下时会整行变暗，
      // 卡片比行宽出 4px 的话，那 4px 就是一条没被染到的浅色竖边
      // （之前这里写的是 fromLTRB(4, 12, 4, 8)，按下时左右各露出 4px 白条）。
      // 行的内边距由 ListTile 自己给（16）。
      padding: const EdgeInsets.only(top: AppSpace.md, bottom: AppSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: Text(
              title,
              style: TextStyle(
                fontSize: AppType.subhead,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: AppSpace.xs),
          ...children,
        ],
      ),
    );
  }
}
