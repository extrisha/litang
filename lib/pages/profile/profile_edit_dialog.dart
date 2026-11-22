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
}) async {
  final p = context.palette;
  final nicknameController = TextEditingController(text: initialNickname);
  var avatar = initialAvatar.isEmpty ? '🎓' : initialAvatar;

  final saved = await showAppDialog<bool>(
    context: context,
    builder: (_) => StatefulBuilder(
      builder: (_, setDialogState) => AppAlertDialog<bool>(
        title: '编辑个人信息',
        width: 300,
        body: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              TextField(
                controller: nicknameController,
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
                      onTap: () => setDialogState(() => avatar = item),
                      child: Container(
                        width: 40,
                        height: 40,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: item == avatar ? p.redTint : p.surfaceMuted,
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          border: Border.all(
                            color: item == avatar
                                ? p.usstRed
                                : Colors.transparent,
                          ),
                        ),
                        child: Text(
                          item,
                          style: const TextStyle(fontSize: AppType.title2),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: const <AppAlertAction<bool>>[
          AppAlertAction<bool>(label: '取消', result: false),
          AppAlertAction<bool>(label: '保存', result: true),
        ],
      ),
    ),
  );

  final input = nicknameController.text.trim();
  nicknameController.dispose();
  if (saved != true) return null;
  return UserProfile(
    nickname: input.isEmpty ? fallbackName : input,
    avatar: avatar,
  );
}
