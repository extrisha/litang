import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/app_exception.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/internal/internal_settings.dart';
import 'package:project_usst/data/internal/rollcall_watch_store.dart';
import 'package:project_usst/data/lms/radar_target.dart';
import 'package:project_usst/data/lms/rollcall_model.dart';
import 'package:project_usst/data/sign/sign_target.dart';
import 'package:project_usst/data/widget_appearance.dart';
import 'package:project_usst/main.dart';
import 'package:project_usst/services/desktop_font_loader.dart';
import 'package:project_usst/services/dorm_electricity_service.dart';
import 'package:project_usst/services/local_notification_hub.dart';
import 'package:project_usst/services/reminder_service.dart';
import 'package:project_usst/services/rollcall_monitor.dart';
import 'package:project_usst/services/rollcall_signer.dart';
import 'package:project_usst/services/screen_control.dart';
import 'package:project_usst/services/update_service.dart';
import 'package:project_usst/services/weather_service.dart';
import 'package:project_usst/services/webview_env.dart';
import 'package:project_usst/services/widget_settings_store.dart';
import 'package:project_usst/services/widget_sync_service.dart';

class _FakeRollcallClient extends CasClient {
  String rosterBody = '{"student_rollcalls":[]}';
  int rosterStatus = 200;
  String putBody = '{"status_name":"已签到"}';
  int putStatus = 200;
  int putCount = 0;

  @override
  Future<Response<String>> getApi(
    Uri uri, {
    Map<String, String>? headers,
  }) async => Response<String>(
    requestOptions: RequestOptions(path: '$uri'),
    statusCode: rosterStatus,
    data: rosterBody,
  );

  @override
  Future<Response<String>> sendJson(
    Uri uri, {
    String method = 'POST',
    Map<String, dynamic> data = const <String, dynamic>{},
  }) async {
    putCount++;
    return Response<String>(
      requestOptions: RequestOptions(path: '$uri'),
      statusCode: putStatus,
      data: putBody,
    );
  }
}

class _StubAdapter implements HttpClientAdapter {
  _StubAdapter(this.handler);

  final Future<ResponseBody> Function(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  )
  handler;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) => handler(options, requestStream, cancelFuture);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('1. 非支持平台能力守卫', () {
    test('桌面端跳过 HomeWidget 原生调用，不抛 MissingPluginException', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final temp = await Directory.systemTemp.createTemp('litang-l10-widget-');
      CacheStore.directoryOverride = () async => temp;
      CacheStore.clearMemory();
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      expect(WidgetSyncService.isSupported, isFalse);
      await WidgetSyncService.notifyAndroidWidgets();
      await WidgetSyncService.writeWeatherSummary(WeatherSummary.fallback());
      await WidgetSyncService.instance.syncTodayWidget();

      final snap = await WidgetSettingsStore.load();
      expect(snap.appearance, isA<WidgetAppearance>());
      await WidgetSettingsStore.save(
        const WidgetAppearance(),
        previous: const WidgetAppearance(),
      );
      final weatherRes = await WidgetSettingsStore.refreshWeatherStatus(
        fetcher: () async =>
            (summary: WeatherSummary.fallback(), error: 'offline'),
      );
      expect(weatherRes.error, 'offline');
    });

    test('ScreenControl / LocalNotificationHub / AppWebViewEnv 平台守卫', () async {
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        ReminderService.instance.resetForTesting();
        LocalNotificationHub.instance.debugReset();
      });

      for (final p in <TargetPlatform>[
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = p;
        expect(ScreenControl.isSupported, isFalse, reason: '$p 不应支持调亮');
      }

      for (final p in <TargetPlatform>[
        TargetPlatform.macOS,
        TargetPlatform.linux,
      ]) {
        debugDefaultTargetPlatformOverride = p;
        expect(LocalNotificationHub.isSupported, isFalse);
        expect(AppWebViewEnv.isSupported, isFalse);

        final temp = await Directory.systemTemp.createTemp('litang-l10-rem-');
        ReminderService.directoryOverride = () async => temp;
        await ReminderService.instance.setReminderEnabled('tron:1', false);
        expect(
          await ReminderService.instance.isReminderEnabled('tron:1'),
          isFalse,
        );
        ReminderService.instance.resetForTesting();
        if (await temp.exists()) await temp.delete(recursive: true);
      }
    });

    test('DesktopFontLoader 在非 Windows 跳过，且对 0 字节字体安全忽略并保持幂等', () async {
      final temp = await Directory.systemTemp.createTemp('litang-l10-font-');
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        DesktopFontLoader.resetForTesting();
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      await File('${temp.path}${Platform.pathSeparator}empty.otf')
          .writeAsBytes(const <int>[]);
      DesktopFontLoader.fontDirOverride = temp;

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await DesktopFontLoader.loadIfAvailable();
      expect(DesktopFontLoader.loadedFamily, isNull);

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await DesktopFontLoader.loadIfAvailable();
      expect(DesktopFontLoader.loadedFamily, isNull);

      DesktopFontLoader.loadedFamily = DesktopFontLoader.familyName;
      await DesktopFontLoader.loadIfAvailable();
      expect(DesktopFontLoader.loadedFamily, DesktopFontLoader.familyName);
    });

    test('AppWebViewEnv.clearWindowsBrowsingData 在未初始化过 WebView 时也能解析并清理磁盘缓存', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      final supportTemp = await Directory.systemTemp.createTemp(
        'litang-l10-wv-',
      );
      AppWebViewEnv.supportDirectoryOverride = () async => supportTemp;
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        AppWebViewEnv.debugReset();
        if (await supportTemp.exists()) {
          await supportTemp.delete(recursive: true);
        }
      });

      final lsDir = Directory(
        '${supportTemp.path}${Platform.pathSeparator}webview2${Platform.pathSeparator}EBWebView${Platform.pathSeparator}Default${Platform.pathSeparator}Local Storage',
      );
      await lsDir.create(recursive: true);
      await File('${lsDir.path}${Platform.pathSeparator}token.ldb')
          .writeAsString('secret');

      await AppWebViewEnv.clearWindowsBrowsingData();
      expect(await lsDir.exists(), isFalse);
    });
  });

  group('2. 屏幕亮度收敛与桌面端嵌套 Navigator', () {
    test('并发调用 setMaxBrightness(false) 必须等队列真正收敛到 false 后才完成', () async {
      ScreenControl.resetForTesting();
      addTearDown(ScreenControl.resetForTesting);

      final gate = Completer<void>();
      final applied = <bool>[];
      ScreenControl.debugOverride = (max) async {
        applied.add(max);
        if (applied.length == 1) {
          await gate.future;
        }
      };

      final f1 = ScreenControl.setMaxBrightness(true);
      final f2 = ScreenControl.setMaxBrightness(false);
      var f2Completed = false;
      unawaited(f2.then((_) => f2Completed = true));

      await Future<void>.delayed(Duration.zero);
      expect(f2Completed, isFalse);

      gate.complete();
      await Future.wait<void>(<Future<void>>[f1, f2]);
      expect(f2Completed, isTrue);
      expect(applied, <bool>[true, false]);
    });

    testWidgets('Windows 桌面端挂载 CampusApp 不触发重复 NavigatorObserver 断言', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.reset();
      });

      try {
        await tester.pumpWidget(const CampusApp());
        await tester.pump();
        expect(tester.takeException(), isNull);
        // 推进 25 秒，消耗 RootScaffold 的 2s 更新检查与 JwglAuth.restore 的 20s 定时器
        await tester.pump(const Duration(seconds: 25));
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('3. 内部模式签到红线（Fail-Closed）与监控生命周期', () {
    late Directory tempDir;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      tempDir = await Directory.systemTemp.createTemp('litang-l10-rc-');
      CacheStore.directoryOverride = () async => tempDir;
      CacheStore.clearMemory();
      await RollcallWatchStore.instance.debugReset();
      InternalMode.instance.debugReset();
      RollcallMonitor.instance.debugReset();
    });

    tearDown(() async {
      RollcallMonitor.instance.debugReset();
      InternalMode.instance.debugReset();
      await RollcallWatchStore.instance.debugReset();
      CacheStore.directoryOverride = null;
      CacheStore.clearMemory();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('过半闸门严格拦截未过半/空名单/读不到名单，且 200 未进花名册记 unknown', () async {
      final client = _FakeRollcallClient();
      final logs = <String>[];
      final notifications = <(String, String)>[];
      final signer = RollcallSigner(
        log: logs.add,
        notify: (_, title, body) async => notifications.add((title, body)),
        deviceLocation: () async => null,
        studentId: () => '2023001',
      );
      const rollcall = Rollcall(
        id: 'rc-gate',
        courseName: '操作系统',
        type: 'self_registration',
        timeText: '08:00',
        isSelfRegistration: true,
      );
      const settings = InternalSettings(
        enabled: true,
        monitor: true,
        autoSign: true,
        dryRun: false,
        waitForMajority: true,
      );

      // 读不到名单（非 JSON） -> fail-closed 不提交
      client.rosterBody = 'invalid';
      expect(
        await signer.submitSelfRegistration(client, rollcall, settings),
        isFalse,
      );
      expect(client.putCount, 0);

      // 0/0 -> fail-closed 不提交
      client.rosterBody = '{"student_rollcalls":[]}';
      expect(
        await signer.submitSelfRegistration(client, rollcall, settings),
        isFalse,
      );
      expect(client.putCount, 0);

      // 1/2 未过半 -> 不提交
      client.rosterBody =
          '{"student_rollcalls":['
          '{"user_no":"2023002","status":"on_call_fine"},'
          '{"user_no":"2023003","status":"absent"}'
          ']}';
      expect(
        await signer.submitSelfRegistration(client, rollcall, settings),
        isFalse,
      );
      expect(client.putCount, 0);

      // 2/3 过半 -> 提交，但花名册仍未出现本人 -> 200 不轻信，记 unknown
      client.rosterBody =
          '{"student_rollcalls":['
          '{"user_no":"2023002","status":"on_call_fine"},'
          '{"user_no":"2023003","status":"on_call_fine"},'
          '{"user_no":"2023004","status":"absent"}'
          ']}';
      expect(
        await signer.submitSelfRegistration(client, rollcall, settings),
        isTrue,
      );
      expect(client.putCount, 1);
      expect(
        await RollcallWatchStore.instance.stateOf('rc-gate'),
        RollcallWatchState.unknown,
      );
    });

    test('提交前若 canSubmit 变为 false，则取消 PUT 且不写已处理记录', () async {
      final client = _FakeRollcallClient()
        ..rosterBody =
            '{"student_rollcalls":['
            '{"user_no":"2023002","status":"on_call_fine"}'
            ']}';
      var allow = true;
      final signer = RollcallSigner(
        log: (_) {},
        notify: (_, _, _) async {},
        deviceLocation: () async {
          allow = false;
          return const DeviceLocation(latitude: 31.29, longitude: 121.55);
        },
        studentId: () => '2023001',
        canSubmit: (SignKind _) => allow,
      );
      const rollcall = Rollcall(
        id: 'rc-abort',
        courseName: '计算机网络',
        type: 'radar_rollcall',
        timeText: '14:00',
        isRadar: true,
      );
      const settings = InternalSettings(
        enabled: true,
        monitor: true,
        autoSign: true,
        dryRun: false,
        waitForMajority: false,
        radarMode: RadarLocationMode.device,
      );

      final acted = await signer.submitRadar(client, rollcall, settings);
      expect(acted, isFalse);
      expect(client.putCount, 0);
      expect(await RollcallWatchStore.instance.stateOf('rc-abort'), isNull);
    });

    test('RollcallMonitor.onAppPaused 立即停止定时器，debugReset 不泄漏监听器', () async {
      InternalMode.instance.debugSet(
        const InternalSettings(enabled: true, monitor: true),
      );
      await RollcallMonitor.instance.syncWithSettings();
      expect(RollcallMonitor.instance.running, isTrue);

      RollcallMonitor.instance.onAppPaused();
      await Future<void>.delayed(Duration.zero);
      expect(RollcallMonitor.instance.running, isFalse);

      RollcallMonitor.instance.debugReset();
      InternalMode.instance.debugSet(
        const InternalSettings(enabled: true, monitor: true),
      );
      await Future<void>.delayed(Duration.zero);
      expect(RollcallMonitor.instance.running, isFalse);
    });
  });

  group('4. UpdateService 安全性与清理', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('litang-l10-upd-');
      UpdateService.tempDirectoryOverride = () async => tempDir;
    });

    tearDown(() async {
      UpdateService.tempDirectoryOverride = null;
      UpdateService.downloadDioFactoryOverride = null;
      UpdateService.windowsExecutablePathOverride = null;
      UpdateService.windowsInstalledOverride = null;
      debugDefaultTargetPlatformOverride = null;
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('缺少或非法 SHA-256 时在下载前即以 AppFailure.parse 拒绝', () async {
      var httpCalled = false;
      UpdateService.downloadDioFactoryOverride = () =>
          Dio()
            ..httpClientAdapter = _StubAdapter((_, _, _) async {
              httpCalled = true;
              return ResponseBody.fromBytes(const <int>[1, 2, 3], 200);
            });

      await expectLater(
        () => UpdateService.download(
          const UpdateInfo(
            version: '1.0.0',
            versionCode: 999,
            notes: '',
            githubUrl: 'https://example.com/app.apk',
            giteeUrl: '',
            sha256: 'not-a-valid-sha256',
          ),
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.parse,
          ),
        ),
      );
      expect(httpCalled, isFalse);
    });

    test('SHA-256 校验失败与流式中断均清理临时文件且保留 parse 错误类型', () async {
      final bytes = utf8.encode('hello-update-binary');
      final goodSha = sha256.convert(bytes).toString();
      final badSha = '0' * 64;

      UpdateService.downloadDioFactoryOverride = () => Dio()
        ..httpClientAdapter = _StubAdapter(
          (_, _, _) async => ResponseBody.fromBytes(bytes, 200),
        );

      // 校验失败：删除临时文件并抛出 AppFailure.parse
      await expectLater(
        () => UpdateService.download(
          UpdateInfo(
            version: '1.0.1',
            versionCode: 999,
            notes: '',
            githubUrl: 'https://example.com/bad.apk',
            giteeUrl: '',
            sha256: badSha,
          ),
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.failure,
            'failure',
            AppFailure.parse,
          ),
        ),
      );
      expect(tempDir.listSync(), isEmpty);

      // 中途断流：删除部分文件
      UpdateService.downloadDioFactoryOverride = () =>
          Dio()
            ..httpClientAdapter = _StubAdapter((_, _, _) async {
              final controller = StreamController<Uint8List>();
              controller.add(Uint8List.fromList(const <int>[1, 2, 3]));
              controller.addError(const SocketException('dropped'));
              unawaited(controller.close());
              return ResponseBody(controller.stream, 200);
            });

      await expectLater(
        () => UpdateService.download(
          UpdateInfo(
            version: '1.0.2',
            versionCode: 999,
            notes: '',
            githubUrl: 'https://example.com/drop.apk',
            giteeUrl: '',
            sha256: goodSha,
          ),
        ),
        throwsA(isA<AppException>()),
      );
      expect(tempDir.listSync(), isEmpty);

      // 正常校验通过
      UpdateService.downloadDioFactoryOverride = () => Dio()
        ..httpClientAdapter = _StubAdapter(
          (_, _, _) async => ResponseBody.fromBytes(bytes, 200),
        );
      final savedPath = await UpdateService.download(
        UpdateInfo(
          version: '1.0.3',
          versionCode: 999,
          notes: '',
          githubUrl: 'https://example.com/ok.apk',
          giteeUrl: '',
          sha256: goodSha,
        ),
      );
      expect(File(savedPath).existsSync(), isTrue);
    });

    test('candidateUrls 拒绝明文 HTTP；windowsSetupArgs/formatWindowsArgs 正确转义', () {
      final urls = UpdateService.candidateUrls(
        const UpdateInfo(
          version: '1.0.0',
          versionCode: 10,
          notes: '',
          githubUrl: 'http://insecure.example.com/app.apk',
          giteeUrl: 'http://insecure.example.com/g.apk',
          sha256: '',
        ),
      );
      expect(urls, isEmpty);

      final args = UpdateService.windowsSetupArgs(
        installDir: r'C:\Program Files\LiTang\',
      );
      expect(args.last, r'/DIR=C:\Program Files\LiTang');
      expect(
        UpdateService.formatWindowsArgs(<String>[r'/DIR=C:\My App\']),
        r'"/DIR=C:\My App\\"',
      );
    });

    test('isWindowsInstalled 识别可执行文件同级 .installed 标记', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      UpdateService.windowsExecutablePathOverride =
          '${tempDir.path}${Platform.pathSeparator}litang.exe';
      expect(UpdateService.isWindowsInstalled(), isFalse);
      await File('${tempDir.path}${Platform.pathSeparator}.installed')
          .writeAsString('');
      expect(UpdateService.isWindowsInstalled(), isTrue);
    });
  });

  group('5. 天气码表与文案 Dart ↔ Kotlin 一致性', () {
    test('WeatherFetcher.kt 与 WeatherService 的雨雪码表、四舍五入与提示文案一致', () {
      final ktFile = File(
        'android/app/src/main/kotlin/com/example/project_usst/WeatherFetcher.kt',
      );
      expect(ktFile.existsSync(), isTrue);
      final kt = ktFile.readAsStringSync();

      for (final code in <int>[
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        15,
        16,
        17,
        19,
        21,
        22,
        23,
        24,
        25,
        26,
        27,
        28,
      ]) {
        expect(WeatherService.isCmaWet(code), isTrue);
        expect(kt, contains('$code'));
      }
      for (final snowCode in <int>[13, 14, 15, 16, 17, 26, 27, 28]) {
        expect(WeatherService.isCmaSnow(snowCode), isTrue);
      }
      expect(kt, contains('roundToInt()'));
      expect(kt, contains('isNull("dayText")'));
      expect(kt, contains('isNull("nightText")'));
      for (final phrase in <String>['今日全天无雨', '带伞', '稍后带伞', '有降水', '全天干爽']) {
        expect(kt, contains(phrase));
      }
    });

    test('夜间降雪返回 snow 图标且非有限温区不崩溃', () {
      final nightSnow = WeatherService.parseCma(<String, dynamic>{
        'code': 0,
        'data': <String, dynamic>{
          'daily': <Map<String, dynamic>>[
            <String, dynamic>{
              'high': double.nan,
              'low': 1.6,
              'dayCode': 1,
              'dayText': '多云',
              'nightCode': 14,
              'nightText': '小雪',
            },
          ],
        },
      });
      expect(nightSnow.hasRainOrSnow, isTrue);
      expect(nightSnow.iconType, 'snow');
      expect(nightSnow.umbrellaAdvice, '稍后带伞');
      expect(nightSnow.tempRange, '--° ~ --°C');
    });
  });

  group('6. 宿舍电费服务与缓存边界', () {
    test('302 POST 重定向切换为 GET 且按 host 隔离内部 Cookie', () async {
      final seenRequests = <(String, String, String?)>[];
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options, _, _) async {
          seenRequests.add((
            options.method,
            options.uri.toString(),
            options.headers['Cookie']?.toString(),
          ));
          if (options.uri.host == 'ids6.usst.edu.cn' &&
              options.method == 'GET') {
            return ResponseBody.fromString(
              "<input type='hidden' name='lt' value='LT-1'>"
              "<input type='hidden' name='execution' value='e1s1'>",
              200,
              headers: <String, List<String>>{
                Headers.contentTypeHeader: <String>['text/html'],
                'set-cookie': <String>['CASTGC=TGT-SECRET; Path=/'],
              },
            );
          }
          if (options.uri.host == 'ids6.usst.edu.cn' &&
              options.method == 'POST') {
            return ResponseBody.fromString(
              '',
              302,
              headers: <String, List<String>>{
                'location': <String>['https://ssgl.usst.edu.cn/default.aspx'],
              },
            );
          }
          if (options.uri.path == '/default.aspx') {
            return ResponseBody.fromString(
              'ok',
              200,
              headers: <String, List<String>>{
                'set-cookie': <String>['ASP.NET_SessionId=S123; Path=/'],
              },
            );
          }
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'Success': true,
              'Data': <String, dynamic>{
                'SSDZ': '二公寓237',
                'SurplusZM': 12.5,
                'SurplusZMMoney': 8.2,
                'HasKT': false,
              },
            }),
            200,
          );
        });

      final service = DormElectricityService(dio: dio);
      final info = await service.fetch(username: '2023001', password: 'pw');
      expect(info.dormAddress, '二公寓237');
      expect(info.zmKwh, '12.5');
      expect(seenRequests[2].$1, 'GET');
      expect(seenRequests[2].$3 ?? '', isNot(contains('CASTGC')));
      expect(seenRequests[3].$3, contains('ASP.NET_SessionId=S123'));
    });

    test('withSession 遇到 HTML 登录页自动重新走 SSO，DioException 映射为 DormElectricityException', () async {
      var ssoCalls = 0;
      var apiCalls = 0;
      final dio = Dio()
        ..httpClientAdapter = _StubAdapter((options, _, _) async {
          if (options.uri.path == '/default.aspx') {
            ssoCalls++;
            return ResponseBody.fromString('ok', 200);
          }
          apiCalls++;
          if (apiCalls == 1) {
            return ResponseBody.fromString(
              '<html>authserver login</html>',
              200,
            );
          }
          return ResponseBody.fromString(
            jsonEncode(<String, dynamic>{
              'Success': true,
              'Data': <String, dynamic>{'SSDZ': '一公寓101'},
            }),
            200,
          );
        });

      final sessionService = DormElectricityService.withSession(
        (_) => 'ASP.NET_SessionId=old',
        (_, _) {},
        dio: dio,
      );
      final info = await sessionService.refresh();
      expect(ssoCalls, 1);
      expect(info.dormAddress, '一公寓101');

      final failingDio = Dio()
        ..httpClientAdapter = _StubAdapter(
          (options, _, _) => throw DioException.connectionError(
            requestOptions: options,
            reason: 'timeout',
          ),
        );
      await expectLater(
        () => DormElectricityService(dio: failingDio).refresh(),
        throwsA(isA<DormElectricityException>()),
      );
    });

    test('DormElectricityCache.load 竞态时旧读取不覆盖新写入', () async {
      FlutterSecureStorage.setMockInitialValues(<String, String>{});
      final temp = await Directory.systemTemp.createTemp('litang-l10-dorm-');
      CacheStore.directoryOverride = () async => temp;
      CacheStore.clearMemory();
      DormElectricityCache.resetMemoryForTest();
      addTearDown(() async {
        DormElectricityCache.resetMemoryForTest();
        CacheStore.directoryOverride = null;
        CacheStore.clearMemory();
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      final oldInfo = const DormElectricity(
        dormAddress: '旧宿舍',
        zmKwh: '1',
        zmMoney: '1',
        ktKwh: '',
        ktMoney: '',
        hasAirConditioner: false,
      );
      final newInfo = const DormElectricity(
        dormAddress: '新宿舍',
        zmKwh: '99',
        zmMoney: '50',
        ktKwh: '',
        ktMoney: '',
        hasAirConditioner: false,
      );
      await CacheStore.write(
        'dorm_electricity_v1_u1',
        oldInfo.toCacheJson(),
        secure: true,
      );
      CacheStore.clearMemory();

      final loadFuture = DormElectricityCache.load('u1');
      DormElectricityCache.put('u1', newInfo);
      await loadFuture;
      expect(DormElectricityCache.dataFor('u1')?.dormAddress, '新宿舍');
    });
  });

  group('7. ReminderService 清理', () {
    test('clearAll 清空内存与磁盘提醒状态并重置 pendingTarget', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final temp = await Directory.systemTemp.createTemp('litang-l10-clr-');
      ReminderService.directoryOverride = () async => temp;
      addTearDown(() async {
        debugDefaultTargetPlatformOverride = null;
        ReminderService.instance.resetForTesting();
        if (await temp.exists()) await temp.delete(recursive: true);
      });

      await ReminderService.instance.setReminderEnabled('tron:42', false);
      expect(
        await ReminderService.instance.isReminderEnabled('tron:42'),
        isFalse,
      );
      ReminderService.pendingTarget.value = <String, dynamic>{'kind': 'tron'};

      await ReminderService.instance.clearAll();
      expect(ReminderService.pendingTarget.value, isNull);
      expect(
        await ReminderService.instance.isReminderEnabled('tron:42'),
        isTrue,
      );
      expect(File('${temp.path}/reminder_state.json').existsSync(), isFalse);
    });
  });
}
