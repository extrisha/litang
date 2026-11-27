import 'package:flutter/material.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/profile_store.dart';
import '../../../widgets/app_alert.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_pressable.dart';

/// 编辑昵称 / 头像的弹窗（按当前教务账号存本地）。
///
/// 从 `profile_page._editProfile` 抽出：弹窗自己持有 `TextEditingController`
/// 并在关闭后随 State 释放，页面只负责「拿返回值 → 存 → 更新状态」。
///
/// 返回 `null` = 用户取消；否则是校验过的新资料（昵称为空时回落到 [fallbackName]）。
Future<UserProfile?> showProfileEditDialog(
  BuildContext context, {
  required String initialNickname,
  required String initialAvatar,
  required String fallbackName,
}) {
  return showAppDialog<UserProfile>(
    context: context,
    builder: (_) => _ProfileEditDialog(
      initialNickname: initialNickname,
      initialAvatar: initialAvatar,
      fallbackName: fallbackName,
    ),
  );
}

class _ProfileEditDialog extends StatefulWidget {
  const _ProfileEditDialog({
    required this.initialNickname,
    required this.initialAvatar,
    required this.fallbackName,
  });

  final String initialNickname;
  final String initialAvatar;
  final String fallbackName;

  @override
  State<_ProfileEditDialog> createState() => _ProfileEditDialogState();
}

class _ProfileEditDialogState extends State<_ProfileEditDialog> {
  late final TextEditingController _nicknameController = TextEditingController(
    text: widget.initialNickname,
  );
  late String _avatar = widget.initialAvatar.isEmpty
      ? '🎓'
      : widget.initialAvatar;

  @override
  void dispose() {
    _nicknameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AppAlertDialog<UserProfile>(
      title: '编辑个人信息',
      width: 300,
      body: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _nicknameController,
              maxLength: 12,
              decoration: const InputDecoration(
                labelText: '昵称',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            const Text('头像', style: TextStyle(fontSize: AppType.subhead)),
            const SizedBox(height: AppSpace.sm),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final item in ProfileStore.avatars)
                  AppPressable(
                    tooltip: item,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    onTap: () => setState(() => _avatar = item),
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: item == _avatar ? p.redTint : p.surfaceMuted,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        border: Border.all(
                          color: item == _avatar
                              ? p.usstRed
                              : Colors.transparent,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpace.xxs),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            item,
                            style: const TextStyle(fontSize: AppType.title2),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: <AppAlertAction<UserProfile>>[
        const AppAlertAction<UserProfile>(label: '取消'),
        AppAlertAction<UserProfile>(
          label: '保存',
          dismiss: false,
          onPressed: () {
            final input = _nicknameController.text.trim();
            Navigator.of(context).pop(
              UserProfile(
                nickname: input.isEmpty ? widget.fallbackName : input,
                avatar: _avatar,
              ),
            );
          },
        ),
      ],
    );
  }
}
