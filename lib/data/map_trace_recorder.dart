import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import 'map_trace.dart';

/// 轨迹录制器：**采样、草稿、保存**三件事的唯一入口。
///
/// 从 `map_page` 里搬出来的（约 300 行）：原来 12 个字段、两个定时器、一个
/// 定位流订阅全挂在页面的 `State` 上，每一步回调都 `setState` + 弹 toast，
/// 页面因此既长又没法单独测。
///
/// 边界：
///   * 这里只管"点采到了没有、草稿存了没有、这段能不能保存成一条路线"；
///   * 起终点选择、镜头联动、Polyline 渲染归页面；
///   * 要给用户看的提示通过 [onNotice] 回调出去（页面接 `AppToast`）。
///
/// 页面用 `addListener` 订阅即可拿到每次变化（等价于原来的 `setState`）。
class TraceRecorder extends ChangeNotifier {
  TraceRecorder({required this.onNotice});

  /// 给用户的一句话（页面注入 `AppToast.show`）
  final void Function(String message) onNotice;

  static const Distance _distance = Distance();

  /// 单段上限：再多就该保存分段了
  static const int maxPoints = 20000;

  /// 恢复草稿时允许的断点距离（米）：离末点太远说明不是同一段路
  static const double resumeMaxGapMeters = 100;

  /// UI 刷新节流：点数变化先攒着，500 ms 刷一次
  static const Duration uiTick = Duration(milliseconds: 500);

  /// 草稿自动落盘间隔
  static const Duration draftInterval = Duration(seconds: 5);

  // ------------------------------------------------------------------ 状态

  TraceMode mode = TraceMode.walk;

  /// 已采到的点（**未套校准**：渲染时才 `MapCalibration.apply`）
  final List<LatLng> points = <LatLng>[];

  final List<({DateTime at, double accuracy})?> samples = [];

  DateTime? startedAt;

  bool recording = false;

  /// 正在开始/保存（按钮禁用）
  bool busy = false;

  /// 启动时的草稿读取还没结束
  bool draftLoading = true;

  /// 上次落盘失败（避免每 5 秒刷一条 toast）
  bool draftSaveFailed = false;

  int savedDraftPoints = 0;

  int _generation = 0;
  int _draftEpoch = 0;
  bool _dirty = false;
  bool _disposed = false;
  StreamSubscription<Position>? _subscription;
  Timer? _uiTimer;
  Timer? _saveTimer;

  /// 有新点但还没通知 UI（等价于页面原来的 `_traceDirty`）
  bool get dirty => _dirty;

  bool get hasPoints => points.isNotEmpty;

  // ------------------------------------------------------------------ 草稿

  void _notice(String message) {
    if (!_disposed) onNotice(message);
  }

  /// 启动时恢复未完成的草稿（页面在 `initState` 里调）。
  Future<void> restoreDraft() async {
    try {
      final draft = await MapTraces.loadDraft();
      if (_disposed || draft == null) return;
      points.addAll(draft.points);
      samples.addAll(draft.samples);
      mode = draft.mode;
      startedAt = draft.startedAt;
      savedDraftPoints = points.length;
    } catch (e) {
      debugPrint('[map] 恢复路线草稿失败: ${e.runtimeType}');
      _notice('草稿暂未恢复，请检查本地存储后重试');
    } finally {
      if (!_disposed) {
        draftLoading = false;
        _notify();
      }
    }
  }

  /// 把当前点写到草稿（点没变就跳过）。
  Future<void> persistDraft() async {
    if (points.isEmpty || points.length == savedDraftPoints) return;
    final count = points.length;
    final epoch = _draftEpoch;
    try {
      await MapTraces.saveDraft(
        MapTrace(
          fromName: '未标注',
          toName: '未标注',
          points: List.of(points),
          samples: List.of(samples),
          startedAt: startedAt ?? DateTime.now(),
          mode: mode,
        ),
      );
      if (_disposed || epoch != _draftEpoch) return;
      savedDraftPoints = count;
      draftSaveFailed = false;
    } catch (e) {
      debugPrint('[map] 写入路线草稿失败: ${e.runtimeType}');
      if (_disposed || epoch != _draftEpoch) return;
      if (!draftSaveFailed) {
        _notice('草稿暂未写入本地，请检查存储空间，保留此页面后重试');
      }
      draftSaveFailed = true;
    }
  }

  // ------------------------------------------------------------------ 录制

  /// 开始（或恢复）记录。
  ///
  /// [resume] 为 true 时不清空已有点，并校验"当前位置离草稿末点不远"。
  Future<void> start(TraceMode mode, {bool resume = false}) async {
    if (recording || busy) return;
    if (resume && points.length >= maxPoints) {
      _notice('本段已达到 $maxPoints 个点上限，请先保存这一段');
      return;
    }
    busy = true;
    _notify();
    final generation = ++_generation;
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (_disposed || generation != _generation) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _notice('未授予定位权限，无法记录路线；已有草稿会保留');
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        _notice('请先开启系统定位服务');
        return;
      }
      if (_disposed || generation != _generation) return;

      final sampler = TraceSampler(mode);
      var checkResumePoint = resume && points.isNotEmpty;
      this.mode = mode;
      recording = true;
      if (!resume) {
        _draftEpoch++;
        points.clear();
        samples.clear();
        savedDraftPoints = 0;
        startedAt = DateTime.now();
      }
      _notify();

      _uiTimer = Timer.periodic(uiTick, (_) {
        if (!recording || !_dirty) return;
        _dirty = false;
        _notify();
      });
      _saveTimer = Timer.periodic(
        draftInterval,
        (_) => unawaited(persistDraft()),
      );
      _subscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 2,
            ),
          ).listen(
            (p) {
              if (_disposed || !recording || generation != _generation) return;
              if (points.length >= maxPoints) {
                unawaited(pause());
                _notice('本段已达到 $maxPoints 个点，已暂停，请先保存这一段');
                return;
              }
              final point = LatLng(p.latitude, p.longitude);
              if (!sampler.accept(point, p.timestamp, p.accuracy)) return;
              if (checkResumePoint) {
                checkResumePoint = false;
                if (_distance.as(LengthUnit.Meter, points.last, point) >
                    resumeMaxGapMeters) {
                  unawaited(pause());
                  _notice('当前位置离草稿末点较远，请先保存这一段再开始新路线');
                  return;
                }
              }
              points.add(point);
              samples.add((at: p.timestamp, accuracy: p.accuracy));
              _dirty = true;
              if (points.length >= maxPoints) {
                unawaited(pause());
                _notice('本段已达到 $maxPoints 个点，已暂停，请先保存这一段');
              }
            },
            onError: (Object e) {
              debugPrint('[map] 路线记录定位流异常: ${e.runtimeType}');
              if (_disposed || generation != _generation) return;
              unawaited(pause());
              _notice('定位中断，已保留草稿；恢复定位后可继续记录');
            },
            onDone: () {
              if (recording && generation == _generation) {
                unawaited(pause());
                _notice('定位已停止，已保留草稿');
              }
            },
            cancelOnError: true,
          );
      _notice('开始记录路线，走完再点一次停止');
    } catch (e) {
      debugPrint('[map] 启动路线记录失败: ${e.runtimeType}');
      await pause();
      _notice('无法开始记录，请检查定位权限');
    } finally {
      if (!_disposed) {
        busy = false;
        _notify();
      }
    }
  }

  /// 暂停：停订阅、停定时器、草稿落盘。
  Future<void> pause() async {
    _generation++;
    recording = false;
    _uiTimer?.cancel();
    _saveTimer?.cancel();
    final subscription = _subscription;
    _subscription = null;
    _notify();
    final cancelled = subscription?.cancel();
    await persistDraft();
    // 草稿先落盘，原生定位服务的资源回收不能无限阻塞保存界面。
    if (cancelled != null) {
      try {
        await cancelled.timeout(const Duration(seconds: 2));
      } catch (_) {
        debugPrint('Location cleanup delayed; trace already paused and saved.');
      }
    }
  }

  /// 保存成一条路线（页面已确认起点/终点）。
  ///
  /// 返回保存到的点数；不足 3 个点时不保存，返回 0。
  Future<int> save({required String fromName, required String toName}) async {
    final snapshot = List<LatLng>.of(points);
    if (snapshot.length < 3) return 0;
    await MapTraces.add(
      MapTrace(
        fromName: fromName,
        toName: toName,
        points: snapshot,
        samples: List.of(samples),
        startedAt: startedAt ?? DateTime.now(),
        mode: mode,
      ),
    );
    await MapTraces.clearDraft();
    _draftEpoch++;
    if (!_disposed) {
      points.clear();
      samples.clear();
      startedAt = null;
      savedDraftPoints = 0;
      _notify();
    }
    return snapshot.length;
  }

  /// 丢弃草稿（用户选了「丢弃」）。
  Future<void> discardDraft() async {
    _draftEpoch++;
    await MapTraces.clearDraft();
    if (_disposed) return;
    points.clear();
    samples.clear();
    startedAt = null;
    savedDraftPoints = 0;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    // 页面退出：先保住草稿，再拆订阅（不能 await，所以 fire-and-forget）
    _generation++;
    unawaited(persistDraft());
    _uiTimer?.cancel();
    _saveTimer?.cancel();
    unawaited(_subscription?.cancel() ?? Future<void>.value());
    _subscription = null;
    _disposed = true;
    super.dispose();
  }
}
