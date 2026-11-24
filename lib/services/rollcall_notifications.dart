import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'local_notification_hub.dart';

/// 签到监控用的本地通知通道（和作业提醒分开，方便单独关）。
class RollcallNotifications {
  RollcallNotifications._();

  static final RollcallNotifications instance = RollcallNotifications._();

  static const String _channelId = 'litang_rollcall';
  static const String _channelName = '签到提醒';
  static const String _channelDesc = '有新的课堂签到时提醒';

  /// 固定 id：新签到覆盖旧通知，不在通知栏堆一排。
  static const int _notificationId = 0x5A17;

  FlutterLocalNotificationsPlugin get _plugin =>
      LocalNotificationHub.instance.plugin;

  bool _initialized = false;

  Future<bool> _ensureReady() async {
    final ok = await LocalNotificationHub.instance.ensureReady();
    if (ok) _initialized = true;
    return ok;
  }

  /// 弹一条签到提醒。同一时间只留最新一条。
  Future<void> show({required String title, required String body}) async {
    if (!await _ensureReady()) return;
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        _channelId,
        _channelName,
        channelDescription: _channelDesc,
        importance: Importance.max,
        priority: Priority.high,
        category: AndroidNotificationCategory.reminder,
        onlyAlertOnce: true,
        styleInformation: BigTextStyleInformation(''),
      ),
      iOS: DarwinNotificationDetails(),
      windows: WindowsNotificationDetails(),
    );
    try {
      await _plugin.show(
        id: _notificationId,
        title: title,
        body: body,
        notificationDetails: details,
      );
    } catch (_) {
      // 弹不出来不影响监控主流程
    }
  }

  Future<void> cancelAll() async {
    if (!_initialized) return;
    try {
      await _plugin.cancel(id: _notificationId);
    } catch (_) {
      // 忽略
    }
  }
}
