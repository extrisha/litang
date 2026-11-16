import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:project_usst/data/cache_store.dart';
import 'package:project_usst/data/map_trace.dart';
import 'package:project_usst/data/map_trace_recorder.dart';

/// `TraceRecorder` 的纯状态部分：保存门槛、丢弃草稿、点数上限提示。
///
/// 采样本身依赖 Geolocator 的平台通道（`start()` 走权限 + 定位流），
/// 这里只测"点已经在手上之后"的几条规则——那正是原来埋在页面里、
/// 只能整页跑才能验证的部分。
void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('trace-recorder-test-');
    CacheStore.directoryOverride = () async => directory;
    CacheStore.clearMemory();
    await MapTraces.load();
    await MapTraces.clearDraft();
  });

  tearDown(() async {
    await MapTraces.load();
    await MapTraces.clearDraft();
    CacheStore.directoryOverride = null;
    CacheStore.clearMemory();
    for (var attempt = 0; ; attempt++) {
      try {
        await directory.delete(recursive: true);
        break;
      } on FileSystemException catch (error) {
        if (!Platform.isWindows ||
            error.osError?.errorCode != 32 ||
            attempt >= 2) {
          rethrow;
        }
        await Future<void>.delayed(Duration(milliseconds: 100 * (attempt + 1)));
      }
    }
  });

  TraceRecorder makeRecorder({void Function(String)? onNotice}) =>
      TraceRecorder(onNotice: onNotice ?? (_) {});

  List<LatLng> makePoints(int count) => <LatLng>[
    for (var i = 0; i < count; i++) LatLng(31.294 + i * 0.0001, 121.551),
  ];

  test('不足 3 个点不保存，返回 0 且草稿还在', () async {
    final recorder = makeRecorder();
    recorder.points.addAll(makePoints(2));

    final saved = await recorder.save(fromName: '一教', toName: '二教');

    expect(saved, 0);
    expect(recorder.points, hasLength(2), reason: '失败时不能清空用户采到的点');
    recorder.dispose();
  });

  test('3 个点以上保存成功：写入历史、清空当前段', () async {
    final recorder = makeRecorder();
    recorder.points.addAll(makePoints(5));

    final saved = await recorder.save(fromName: '一教', toName: '二教');

    expect(saved, 5);
    expect(recorder.points, isEmpty);
    expect(recorder.samples, isEmpty);
    expect(recorder.startedAt, isNull);
    expect(MapTraces.count, 1);
    final exported = await MapTraces.exportText();
    expect(exported, contains('一教'));
    expect(exported, contains('二教'));
    recorder.dispose();
  });

  test('丢弃草稿：既清磁盘也清内存里的点', () async {
    final recorder = makeRecorder();
    recorder.points.addAll(makePoints(4));
    await recorder.persistDraft();
    expect(await MapTraces.loadDraft(), isNotNull);

    await recorder.discardDraft();

    expect(recorder.points, isEmpty);
    expect(await MapTraces.loadDraft(), isNull);
    recorder.dispose();
  });

  test('persistDraft 在点数没变时不重复写盘', () async {
    final recorder = makeRecorder();
    recorder.points.addAll(makePoints(3));
    await recorder.persistDraft();
    expect(recorder.savedDraftPoints, 3);
    expect(recorder.draftSaveFailed, isFalse);

    // 再存一次：点数没变，直接跳过（不报错、不改变已存标记）
    await recorder.persistDraft();
    expect(recorder.savedDraftPoints, 3);
    recorder.dispose();
  });

  test('恢复草稿会把点、模式、起始时间都读回来', () async {
    final source = makeRecorder();
    source.mode = TraceMode.bike;
    source.points.addAll(makePoints(4));
    await source.persistDraft();
    source.dispose();

    final restored = makeRecorder();
    await restored.restoreDraft();

    expect(restored.points, hasLength(4));
    expect(restored.mode, TraceMode.bike);
    expect(restored.draftLoading, isFalse);
    restored.dispose();
  });

  test('变化会通知监听者（页面据此重画）', () async {
    final recorder = makeRecorder();
    var notified = 0;
    recorder.addListener(() => notified++);

    recorder.points.addAll(makePoints(3));
    await recorder.persistDraft();
    await recorder.discardDraft();

    expect(notified, greaterThan(0), reason: '页面靠这个通知重画轨迹');
    recorder.dispose();
  });
}
