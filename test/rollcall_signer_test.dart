import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/auth/cas_client.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/internal/internal_settings.dart';
import 'package:project_usst/data/internal/rollcall_watch_store.dart';
import 'package:project_usst/data/lms/radar_target.dart';
import 'package:project_usst/data/lms/rollcall_model.dart';
import 'package:project_usst/services/rollcall_signer.dart';

class _FakeClient extends CasClient {
  String rosterBody = '{"student_rollcalls":[]}';
  int rosterStatus = 200;
  String putBody = '{"status_name":"已签到"}';
  int putStatus = 200;
  final List<(Uri, String, Map<String, dynamic>)> putCalls =
      <(Uri, String, Map<String, dynamic>)>[];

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
    putCalls.add((uri, method, data));
    return Response<String>(
      requestOptions: RequestOptions(path: '$uri'),
      statusCode: putStatus,
      data: putBody,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues(<String, String>{});
    tempDir = await Directory.systemTemp.createTemp('rollcall_signer_test');
    CacheStore.directoryOverride = () async => tempDir;
    CacheStore.clearMemory();
    await RollcallWatchStore.instance.debugReset();
  });

  tearDown(() async {
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
    await RollcallWatchStore.instance.debugReset();
    try {
      await tempDir.delete(recursive: true);
    } catch (_) {}
  });

  RollcallSigner makeSigner({
    required List<String> logs,
    required List<(String, String)> notifications,
    Future<DeviceLocation?> Function()? deviceLocation,
    String? Function()? studentId,
  }) {
    return RollcallSigner(
      log: logs.add,
      notify: (settings, title, body) async {
        notifications.add((title, body));
      },
      deviceLocation: deviceLocation ?? () async => null,
      studentId: studentId ?? () => '2023001',
    );
  }

  test('雷达签到在 auto 模式且有教师基准点时不调用本机定位', () async {
    final client = _FakeClient()
      ..rosterBody =
          '{"student_rollcalls":['
          '{"user_no":"2023001","status":"on_call_fine"},'
          '{"user_no":"2023002","status":"on_call_fine"}'
          ']}';
    final logs = <String>[];
    final notifications = <(String, String)>[];
    var gpsCalled = false;
    final signer = makeSigner(
      logs: logs,
      notifications: notifications,
      deviceLocation: () async {
        gpsCalled = true;
        return const DeviceLocation(latitude: 31.29, longitude: 121.55);
      },
    );

    const rollcall = Rollcall(
      id: '101',
      courseName: '高等数学',
      type: 'radar_rollcall',
      timeText: '10:00',
      isRadar: true,
      latitude: 31.291731,
      longitude: 121.556084,
    );
    const settings = InternalSettings(
      enabled: true,
      monitor: true,
      autoSign: true,
      dryRun: false,
      waitForMajority: false,
      radarMode: RadarLocationMode.auto,
    );

    final acted = await signer.submitRadar(client, rollcall, settings);
    expect(acted, isTrue);
    expect(gpsCalled, isFalse);
    expect(client.putCalls, hasLength(1));
    expect(
      await RollcallWatchStore.instance.stateOf('101'),
      RollcallWatchState.confirmed,
    );
  });

  test('缺少学号无法复核花名册时按 fail-closed 记为 unknown 而非 confirmed', () async {
    final client = _FakeClient()..rosterBody = '{"student_rollcalls":[]}';

    for (final id in <String?>['', null]) {
      await RollcallWatchStore.instance.clear();
      final logs = <String>[];
      final notifications = <(String, String)>[];
      final signer = makeSigner(
        logs: logs,
        notifications: notifications,
        studentId: () => id,
      );
      const rollcall = Rollcall(
        id: '102',
        courseName: '大学物理',
        type: 'self_registration',
        timeText: '10:00',
        isSelfRegistration: true,
      );
      const settings = InternalSettings(
        enabled: true,
        monitor: true,
        autoSign: true,
        dryRun: false,
        waitForMajority: false,
      );

      final acted = await signer.submitSelfRegistration(
        client,
        rollcall,
        settings,
      );
      expect(acted, isTrue);
      expect(
        await RollcallWatchStore.instance.stateOf('102'),
        RollcallWatchState.unknown,
      );
      expect(notifications.single.$1, contains('未确认'));
      expect(notifications.single.$2, contains('缺少学号'));
    }
  });

  test('数字口令：多口令时保留真实原因，单口令时提交并复核确认', () async {
    final client = _FakeClient()
      ..rosterBody =
          '{"student_rollcalls":['
          '{"user_no":"2023002","status":"on_call_fine","number_code":"1111"},'
          '{"user_no":"2023003","status":"attended","number_code":"2222"}'
          ']}';
    final logs = <String>[];
    final notifications = <(String, String)>[];
    final signer = makeSigner(logs: logs, notifications: notifications);
    const rollcall = Rollcall(
      id: '103',
      courseName: '线性代数',
      type: 'number_rollcall',
      timeText: '10:00',
      isNumber: true,
    );
    const settings = InternalSettings(
      enabled: true,
      monitor: true,
      autoSign: true,
      autoNumber: true,
      dryRun: false,
      waitForMajority: false,
    );

    final multiResult = await signer.submitNumber(client, rollcall, settings);
    expect(multiResult, isFalse);
    expect(client.putCalls, isEmpty);
    expect(logs.last, contains('多个不同的口令'));
    expect(notifications.single.$2, contains('多个不同的口令'));

    // 切换为单口令且复核花名册包含本人已签状态
    client.rosterBody =
        '{"student_rollcalls":['
        '{"user_no":"2023001","status":"on_call_fine","number_code":742}'
        ']}';
    final okResult = await signer.submitNumber(client, rollcall, settings);
    expect(okResult, isTrue);
    expect(client.putCalls, hasLength(1));
    expect(client.putCalls.single.$3['numberCode'], '0742');
    expect(
      await RollcallWatchStore.instance.stateOf('103'),
      RollcallWatchState.confirmed,
    );
  });
}
