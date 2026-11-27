import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../local_notification_hub.dart';

/// 已安装扩展专用的本地通知通道（与作业提醒、签到提醒隔离）。
class ExtNotifications {
  ExtNotifications._();

  static final ExtNotifications instance = ExtNotifications._();

  static const String _channelId = 'litang_extensions';
  static const String _channelName = '扩展通知';
  static const String _channelDesc = '已安装扩展发出的提醒';

  FlutterLocalNotificationsPlugin get _plugin =>
      LocalNotificationHub.instance.plugin;

  final Map<String, Set<int>> _activeIdsByPlugin = <String, Set<int>>{};
  bool _initialized = false;

  Future<bool> _ensureReady() async {
    final ok = await LocalNotificationHub.instance.ensureReady();
    if (ok) _initialized = true;
    return ok;
  }

  /// 生成稳定的通知 ID（高字节固定 `0x61`，避免与作业/签到通知冲突）。
  static int notificationIdFor(String pluginId, String tag) {
    var hash = 0x811c9dc5;
    final key = '$pluginId:$tag';
    for (var i = 0; i < key.length; i++) {
      hash ^= key.codeUnitAt(i);
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return 0x61000000 | (hash & 0x00FFFFFF);
  }

  Future<void> show({
    required String pluginId,
    required String tag,
    required String title,
    required String body,
  }) async {
    if (!await _ensureReady()) return;
    final id = notificationIdFor(pluginId, tag);
    (_activeIdsByPlugin[pluginId] ??= <int>{}).add(id);

    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.high,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        styleInformation: BigTextStyleInformation(''),
      ),
      iOS: DarwinNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );

    final payload = jsonEncode(<String, dynamic>{
      'kind': 'ext',
      'pluginId': pluginId,
      'tag': tag,
    });

    try {
      await _plugin.show(
        id: id,
        title: title,
        body: body,
        notificationDetails: details,
        payload: payload,
      );
    } catch (_) {
      // 通知展示失败不影响扩展主流程
    }
  }

  Future<void> cancelForPlugin(String pluginId) async {
    final ids = _activeIdsByPlugin.remove(pluginId);
    if (!_initialized || ids == null || ids.isEmpty) return;
    for (final id in ids) {
      try {
        await _plugin.cancel(id: id);
      } catch (_) {
        // 忽略
      }
    }
  }
}
