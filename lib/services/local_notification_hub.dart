import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

/// 全 App 唯一的本地通知插件实例与初始化入口。
///
/// 避免 `ReminderService` 与 `RollcallNotifications` 各自持有插件并用相同
/// Windows `guid` 初始化时互相覆盖点击回调。
class LocalNotificationHub {
  LocalNotificationHub._();

  static final LocalNotificationHub instance = LocalNotificationHub._();

  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();

  bool _initialized = false;
  bool _unavailable = false;
  bool _exactAlarmsRequested = false;
  Future<bool>? _pendingInit;

  void Function(String? payload)? _onTap;
  String? _pendingLaunchPayload;

  @visibleForTesting
  void debugReset() {
    _initialized = false;
    _unavailable = false;
    _exactAlarmsRequested = false;
    _pendingInit = null;
    _onTap = null;
    _pendingLaunchPayload = null;
  }

  static const WindowsInitializationSettings windowsInit =
      WindowsInitializationSettings(
        appName: '理堂',
        appUserModelId: 'LiTang.CampusAssistant.Desktop',
        guid: '8e9a7a4c-5f31-4b87-9d5e-1a4e5d2b7c01',
      );

  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.windows);

  /// 根据系统 UTC 偏移量推导合法的 IANA 时区名（绕过 Windows `icu.dll` 依赖）。
  @visibleForTesting
  static String resolveWindowsTimezoneName(Duration utcOffset) {
    if (utcOffset == const Duration(hours: 8)) {
      return 'Asia/Shanghai';
    }
    if (utcOffset == Duration.zero) {
      return 'UTC';
    }
    final totalMinutes = utcOffset.inMinutes;
    if (totalMinutes % 60 == 0) {
      final hours = totalMinutes ~/ 60;
      if (hours >= -12 && hours <= 14) {
        final posix = hours > 0 ? 'Etc/GMT-$hours' : 'Etc/GMT+${-hours}';
        if (tz.timeZoneDatabase.locations.containsKey(posix)) {
          return posix;
        }
      }
    }
    for (final entry in tz.timeZoneDatabase.locations.entries) {
      if (entry.value.currentTimeZone.offset == utcOffset) {
        return entry.key;
      }
    }
    return 'Asia/Shanghai';
  }

  void registerTapHandler(void Function(String? payload) handler) {
    _onTap = handler;
    final pending = _pendingLaunchPayload;
    if (pending != null) {
      _pendingLaunchPayload = null;
      handler(pending);
    }
  }

  Future<bool> ensureReady({bool requestExactAlarms = false}) async {
    if (_initialized) {
      if (requestExactAlarms && !_exactAlarmsRequested) {
        _exactAlarmsRequested = true;
        await _requestAndroidPermissions(exactAlarms: true);
      }
      return true;
    }
    if (_unavailable || !isSupported) return false;
    final inflight = _pendingInit;
    if (inflight != null) {
      final ok = await inflight;
      if (ok && requestExactAlarms && !_exactAlarmsRequested) {
        _exactAlarmsRequested = true;
        await _requestAndroidPermissions(exactAlarms: true);
      }
      return ok;
    }
    final future = _init(requestExactAlarms: requestExactAlarms);
    _pendingInit = future;
    try {
      return await future;
    } finally {
      _pendingInit = null;
    }
  }

  Future<bool> _init({required bool requestExactAlarms}) async {
    try {
      tz_data.initializeTimeZones();
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
        final tzName = resolveWindowsTimezoneName(
          DateTime.now().timeZoneOffset,
        );
        tz.setLocalLocation(tz.getLocation(tzName));
      } else {
        try {
          final info = await FlutterTimezone.getLocalTimezone();
          tz.setLocalLocation(tz.getLocation(info.identifier));
        } catch (_) {
          tz.setLocalLocation(tz.getLocation('Asia/Shanghai'));
        }
      }
      const settings = InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
        windows: windowsInit,
      );
      final ok = await plugin.initialize(
        settings: settings,
        onDidReceiveNotificationResponse: (response) =>
            _onTap?.call(response.payload),
      );
      if (ok == false) {
        _unavailable = true;
        return false;
      }
      try {
        final launch = await plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp ?? false) {
          final payload = launch?.notificationResponse?.payload;
          if (_onTap != null) {
            _onTap!(payload);
          } else if (payload != null) {
            _pendingLaunchPayload = payload;
          }
        }
      } catch (_) {
        // 忽略
      }
      if (requestExactAlarms) {
        _exactAlarmsRequested = true;
      }
      await _requestAndroidPermissions(exactAlarms: requestExactAlarms);
      _initialized = true;
      return true;
    } catch (_) {
      _unavailable = true;
      return false;
    }
  }

  Future<void> _requestAndroidPermissions({required bool exactAlarms}) async {
    final android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) return;
    try {
      await android.requestNotificationsPermission();
      if (exactAlarms) {
        await android.requestExactAlarmsPermission();
      }
    } catch (_) {
      // 权限被拒也能继续运行
    }
  }
}
