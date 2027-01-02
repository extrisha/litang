import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../app_palette.dart';
import '../app_tokens.dart';
import '../data/date_format.dart';
import '../data/map_calibration.dart';
import '../data/map_survey_point.dart';
import '../data/map_trace.dart';
import '../widgets/app_alert.dart';
import '../widgets/app_overlays.dart';
import '../widgets/app_scroll_list.dart';
import '../widgets/app_surfaces.dart';
import '../widgets/app_toast.dart';

/// 定位诊断页：同时显示「纯 GPS」与「系统融合定位」两路结果，
/// 采样 30 秒后给出各自的均值、散布和两者中心距，用于判断漂移来自哪一路。
///
/// 入口：地图页长按右下角定位按钮。
class MapDiagnosticsPage extends StatefulWidget {
  const MapDiagnosticsPage({super.key});

  @override
  State<MapDiagnosticsPage> createState() => _MapDiagnosticsPageState();
}

class _MapDiagnosticsPageState extends State<MapDiagnosticsPage> {
  static const Distance _distance = Distance();
  static const Duration _sampleDuration = Duration(seconds: 30);

  StreamSubscription<Position>? _gpsSub;
  StreamSubscription<Position>? _fusedSub;

  Position? _gps;
  Position? _fused;

  bool _sampling = false;
  int _remaining = 0;
  Timer? _ticker;

  final List<Position> _gpsSamples = <Position>[];
  final List<Position> _fusedSamples = <Position>[];

  String? _error;
  bool _calibrationLoadFailed = false;
  bool _tracesLoadFailed = false;
  bool _surveyLoadFailed = false;
  String _report = '';

  @override
  void initState() {
    super.initState();
    _subscribe();
    _loadCalibration();
    _loadTraces();
    _loadSurveyPoints();
  }

  void _clearLoadErrorIfResolved() {
    if (!_calibrationLoadFailed && !_tracesLoadFailed && !_surveyLoadFailed) {
      _error = null;
    }
  }

  void _loadCalibration() {
    MapCalibration.load().then(
      (_) {
        if (mounted) {
          setState(() {
            _calibrationLoadFailed = false;
            _clearLoadErrorIfResolved();
          });
        }
      },
      onError: (Object _) {
        if (mounted) {
          setState(() {
            _calibrationLoadFailed = true;
            _error ??= '标定记录读取失败，请检查本地存储后重试';
          });
        }
      },
    );
  }

  void _loadTraces() {
    MapTraces.load().then(
      (_) {
        if (mounted) {
          setState(() {
            _tracesLoadFailed = false;
            _clearLoadErrorIfResolved();
          });
        }
      },
      onError: (Object _) {
        if (mounted) {
          setState(() {
            _tracesLoadFailed = true;
            _error ??= '路线历史读取失败，请检查本地存储后重试';
          });
        }
      },
    );
  }

  void _loadSurveyPoints() {
    MapSurveyPoints.load().then(
      (_) {
        if (mounted) {
          setState(() {
            _surveyLoadFailed = false;
            _clearLoadErrorIfResolved();
          });
        }
      },
      onError: (Object _) {
        if (mounted) {
          setState(() {
            _surveyLoadFailed = true;
            _error ??= '采集点读取失败，请检查本地存储后重试';
          });
        }
      },
    );
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _gpsSub?.cancel();
    _fusedSub?.cancel();
    super.dispose();
  }

  Future<void> _subscribe() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => _error = '没有定位权限');
        return;
      }
      if (!await Geolocator.isLocationServiceEnabled()) {
        if (!mounted) return;
        setState(() => _error = '系统定位服务未开启');
        return;
      }
      if (!mounted) return;

      final gpsSettings = defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
              intervalDuration: const Duration(seconds: 1),
              forceLocationManager: true,
            )
          : const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
            );

      _gpsSub = Geolocator.getPositionStream(locationSettings: gpsSettings)
          .listen(
            (p) {
              if (!mounted) return;
              setState(() {
                _gps = p;
                _error = null;
              });
              if (_sampling && p.accuracy.isFinite && p.accuracy > 0) {
                _gpsSamples.add(p);
              }
            },
            onError: (Object _) {
              if (mounted) setState(() => _error = 'GPS 定位中断，请检查系统定位服务');
            },
            cancelOnError: false,
          );

      _fusedSub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 0,
            ),
          ).listen(
            (p) {
              if (!mounted) return;
              setState(() {
                _fused = p;
                _error = null;
              });
              if (_sampling && p.accuracy.isFinite && p.accuracy > 0) {
                _fusedSamples.add(p);
              }
            },
            onError: (Object _) {
              if (mounted) setState(() => _error = '融合定位中断，请检查系统定位服务');
            },
            cancelOnError: false,
          );
    } catch (e) {
      debugPrint('[map] 订阅定位失败: $e');
      if (mounted) setState(() => _error = '订阅定位失败，请检查系统定位权限后重试');
    }
  }

  void _startSampling() {
    if (_sampling) return;
    _gpsSamples.clear();
    _fusedSamples.clear();
    setState(() {
      _sampling = true;
      _remaining = _sampleDuration.inSeconds;
      _report = '';
    });
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() => _remaining--);
      if (_remaining <= 0) {
        timer.cancel();
        _finishSampling();
      }
    });
  }

  void _finishSampling() {
    setState(() {
      _sampling = false;
      _report = _buildReport();
    });
  }

  ({
    int count,
    double lat,
    double lng,
    double spread,
    double worst,
    double accuracy,
  })
  _stats(List<Position> samples) {
    if (samples.isEmpty) {
      return (count: 0, lat: 0, lng: 0, spread: 0, worst: 0, accuracy: 0);
    }
    var lat = 0.0;
    var lng = 0.0;
    for (final p in samples) {
      lat += p.latitude;
      lng += p.longitude;
    }
    lat /= samples.length;
    lng /= samples.length;

    final center = LatLng(lat, lng);
    var worst = 0.0;
    var sum = 0.0;
    for (final p in samples) {
      final d = _distance.as(
        LengthUnit.Meter,
        center,
        LatLng(p.latitude, p.longitude),
      );
      sum += d;
      if (d > worst) worst = d;
    }
    final accuracy = samples.map((p) => p.accuracy).reduce(math.min);
    return (
      count: samples.length,
      lat: lat,
      lng: lng,
      spread: sum / samples.length,
      worst: worst,
      accuracy: accuracy,
    );
  }

  String _buildReport() {
    final gps = _stats(_gpsSamples);
    final fused = _stats(_fusedSamples);
    final lines = <String>[
      '【定位诊断】',
      'GPS直连: n=${gps.count}, 平均偏离 ${gps.spread.toStringAsFixed(1)} m, '
          '最大偏离 ${gps.worst.toStringAsFixed(1)} m, '
          '最优精度 ${gps.accuracy.toStringAsFixed(1)} m',
      if (gps.count > 0)
        '  均值 ${gps.lat.toStringAsFixed(6)}, ${gps.lng.toStringAsFixed(6)}',
      '融合定位: n=${fused.count}, 平均偏离 ${fused.spread.toStringAsFixed(1)} m, '
          '最大偏离 ${fused.worst.toStringAsFixed(1)} m, '
          '最优精度 ${fused.accuracy.toStringAsFixed(1)} m',
      if (fused.count > 0)
        '  均值 ${fused.lat.toStringAsFixed(6)}, ${fused.lng.toStringAsFixed(6)}',
    ];
    if (gps.count > 0 && fused.count > 0) {
      final d = _distance.as(
        LengthUnit.Meter,
        LatLng(gps.lat, gps.lng),
        LatLng(fused.lat, fused.lng),
      );
      lines.add('两路中心相距: ${d.toStringAsFixed(1)} m');
    }
    return lines.join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.bg,
      appBar: AppBar(title: const Text('定位诊断')),
      body: AppScrollList.children(
        padding: const EdgeInsets.all(AppSpace.lg),
        children: <Widget>[
          Text(
            '站在一个固定的位置别动，点“开始采样”，30 秒后把报告发出来。\n'
            '两路中心差得多，说明系统融合定位把点带偏了；两路都偏同一个方向，'
            '才说明是地图本身的问题。',
            style: TextStyle(
              fontSize: AppType.subhead,
              height: AppType.lineLoose,
              color: p.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpace.lg),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.md),
              child: Text(_error!, style: TextStyle(color: p.danger)),
            ),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    const Expanded(
                      child: Text(
                        '纯 GPS（forceLocationManager）',
                        style: TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.snug),
                if (_gps == null)
                  Text(
                    '等待定位…',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textMuted,
                    ),
                  )
                else ...<Widget>[
                  Text(
                    '${_gps!.latitude.toStringAsFixed(6)}, ${_gps!.longitude.toStringAsFixed(6)}',
                    style: const TextStyle(
                      fontSize: AppType.headline,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '精度 ±${_gps!.accuracy.toStringAsFixed(1)} m · '
                    '${math.max(0, DateTime.now().difference(_gps!.timestamp).inSeconds)} 秒前',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.md),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: p.mapAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpace.sm),
                    const Expanded(
                      child: Text(
                        '系统融合定位（GPS+Wi-Fi+基站）',
                        style: TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpace.snug),
                if (_fused == null)
                  Text(
                    '等待定位…',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textMuted,
                    ),
                  )
                else ...<Widget>[
                  Text(
                    '${_fused!.latitude.toStringAsFixed(6)}, ${_fused!.longitude.toStringAsFixed(6)}',
                    style: const TextStyle(
                      fontSize: AppType.headline,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '精度 ±${_fused!.accuracy.toStringAsFixed(1)} m · '
                    '${math.max(0, DateTime.now().difference(_fused!.timestamp).inSeconds)} 秒前',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          FilledButton(
            onPressed: _sampling ? null : _startSampling,
            style: FilledButton.styleFrom(
              backgroundColor: p.usstRed,
              padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
            ),
            child: Text(
              _sampling ? '采样中… 还剩 $_remaining 秒' : '开始采样（30 秒）',
              style: const TextStyle(fontSize: AppType.callout),
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '定位校准',
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                if (_calibrationLoadFailed)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '标定记录读取失败，请检查本地存储后重试',
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.danger,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadCalibration,
                        child: const Text('重试'),
                      ),
                    ],
                  )
                else ...<Widget>[
                  Text(
                    MapCalibration.describe(),
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      height: AppType.lineNormal,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: AppSpace.xs),
                  Text(
                    '在地图页长按你所在的真实位置即可校准（需室外、精度 ≤25 m）。',
                    style: TextStyle(
                      fontSize: AppType.caption1,
                      color: p.textMuted,
                    ),
                  ),
                  if (MapCalibration.active) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    for (var i = 0; i < MapCalibration.samples.length; i++)
                      _calibrationRow(i, MapCalibration.samples[i]),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(
                                text: MapCalibration.exportForSurvey(),
                              ),
                            );
                            if (!context.mounted) return;
                            AppToast.show(context, '标定点已复制，可直接粘贴发送');
                          },
                          icon: const Icon(
                            PhosphorIconsRegular.export,
                            size: 16,
                          ),
                          label: const Text('导出标定点'),
                        ),
                        TextButton(
                          onPressed: () async {
                            final confirmed = await showAppDialog<bool>(
                              context: context,
                              builder: (_) => const AppAlertDialog<bool>(
                                title: '清除全部标定点',
                                message: '确定清除所有已保存的定位校准点吗？清除后无法恢复。',
                                actions: <AppAlertAction<bool>>[
                                  AppAlertAction<bool>(
                                    label: '取消',
                                    result: false,
                                  ),
                                  AppAlertAction<bool>(
                                    label: '清除',
                                    result: true,
                                    destructive: true,
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !mounted) return;
                            try {
                              await MapCalibration.clear();
                            } catch (_) {
                              if (mounted) {
                                setState(() => _error = '标定点清除失败，请检查存储后重试');
                              }
                              return;
                            }
                            if (!mounted) return;
                            setState(() {});
                          },
                          child: const Text('清除全部'),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '路线采集',
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                if (_tracesLoadFailed)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '路线历史读取失败，请检查本地存储后重试',
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.danger,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadTraces,
                        child: const Text('重试'),
                      ),
                    ],
                  )
                else ...<Widget>[
                  Text(
                    MapTraces.count == 0
                        ? '还没有记录。在地图页点「录制」按钮开始走，走完再点一次停止。'
                        : '已记录 ${MapTraces.count} 条路线，可导出后发给开发方用于优化推荐。',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      height: AppType.lineNormal,
                      color: p.textSecondary,
                    ),
                  ),
                  if (MapTraces.count > 0)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton.icon(
                          onPressed: () async {
                            try {
                              await Clipboard.setData(
                                ClipboardData(
                                  text: await MapTraces.exportText(),
                                ),
                              );
                            } catch (_) {
                              if (context.mounted) {
                                AppToast.show(context, '路线导出失败，请检查本地存储后重试');
                              }
                              return;
                            }
                            if (!context.mounted) return;
                            AppToast.show(context, '路线记录已复制，可直接粘贴发送');
                          },
                          icon: const Icon(
                            PhosphorIconsRegular.export,
                            size: 16,
                          ),
                          label: const Text('导出路线记录'),
                        ),
                        TextButton(
                          onPressed: () async {
                            final confirmed = await showAppDialog<bool>(
                              context: context,
                              builder: (_) => const AppAlertDialog<bool>(
                                title: '清除全部路线',
                                message: '确定清除所有已保存的采集路线吗？建议先导出备份，清除后无法恢复。',
                                actions: <AppAlertAction<bool>>[
                                  AppAlertAction<bool>(
                                    label: '取消',
                                    result: false,
                                  ),
                                  AppAlertAction<bool>(
                                    label: '清除',
                                    result: true,
                                    destructive: true,
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !mounted) return;
                            try {
                              await MapTraces.clear();
                            } catch (_) {
                              if (mounted) {
                                setState(() => _error = '路线清除失败，请检查存储后重试');
                              }
                              return;
                            }
                            if (!mounted) return;
                            setState(() {});
                          },
                          child: const Text('清除全部'),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpace.xl),
          AppCard(
            padding: const EdgeInsets.all(AppSpace.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  '采集点（入口 / 台阶 / 封路）',
                  style: TextStyle(
                    fontSize: AppType.subhead,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                if (_surveyLoadFailed)
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '采集点读取失败，请检查本地存储后重试',
                          style: TextStyle(
                            fontSize: AppType.footnote,
                            color: p.danger,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _loadSurveyPoints,
                        child: const Text('重试'),
                      ),
                    ],
                  )
                else ...<Widget>[
                  Text(
                    MapSurveyPoints.count == 0
                        ? '还没有记录。开启内部模式「地图采样工具」后，在地图右下角点标注按钮即可实地打点。'
                        : '已采集 ${MapSurveyPoints.count} 个点位，可导出 JSONL 后回电脑更新路网。',
                    style: TextStyle(
                      fontSize: AppType.footnote,
                      height: AppType.lineNormal,
                      color: p.textSecondary,
                    ),
                  ),
                  if (MapSurveyPoints.count > 0) ...<Widget>[
                    const SizedBox(height: AppSpace.sm),
                    for (var i = 0; i < MapSurveyPoints.points.length; i++)
                      _surveyRow(i, MapSurveyPoints.points[i]),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: <Widget>[
                        TextButton.icon(
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: MapSurveyPoints.exportText()),
                            );
                            if (!context.mounted) return;
                            AppToast.show(context, '采集点已复制，可直接粘贴发送');
                          },
                          icon: const Icon(
                            PhosphorIconsRegular.export,
                            size: 16,
                          ),
                          label: const Text('导出采集点'),
                        ),
                        TextButton(
                          onPressed: () async {
                            final confirmed = await showAppDialog<bool>(
                              context: context,
                              builder: (_) => const AppAlertDialog<bool>(
                                title: '清除全部采集点',
                                message: '确定清除所有已保存的实地采集点吗？建议先导出备份，清除后无法恢复。',
                                actions: <AppAlertAction<bool>>[
                                  AppAlertAction<bool>(
                                    label: '取消',
                                    result: false,
                                  ),
                                  AppAlertAction<bool>(
                                    label: '清除',
                                    result: true,
                                    destructive: true,
                                  ),
                                ],
                              ),
                            );
                            if (confirmed != true || !mounted) return;
                            try {
                              await MapSurveyPoints.clear();
                            } catch (e) {
                              debugPrint('[map] 采集点清除失败: $e');
                              if (mounted) {
                                setState(() => _error = '采集点清除失败，请检查存储后重试');
                              }
                              return;
                            }
                            if (!mounted) return;
                            setState(() {});
                          },
                          child: const Text('清除全部'),
                        ),
                      ],
                    ),
                  ],
                ],
              ],
            ),
          ),
          if (_report.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpace.xl),
            AppCard(
              padding: const EdgeInsets.all(AppSpace.md),
              bordered: true,
              child: SelectableText(
                _report,
                style: const TextStyle(
                  fontSize: AppType.footnote,
                  height: AppType.lineReading,
                ),
              ),
            ),
            const SizedBox(height: AppSpace.sm),
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _report));
                if (!context.mounted) return;
                AppToast.show(context, '报告已复制');
              },
              icon: const Icon(PhosphorIconsRegular.copy, size: 16),
              label: const Text('复制报告'),
            ),
          ],
        ],
      ),
    );
  }

  /// 单个标定点：显示时间、精度、偏移，并允许单独删除。
  Widget _calibrationRow(int index, MapCalibrationSample sample) {
    final (east, north) = MapCalibration.offsetOf(sample);
    final time = DateFmt.hm(sample.savedAt);
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            '第 ${index + 1} 个 · $time · 精度 ${sample.accuracy.toStringAsFixed(0)} m · '
            '偏移 东${east.toStringAsFixed(0)} 北${north.toStringAsFixed(0)} m',
            style: TextStyle(
              fontSize: AppType.caption1,
              height: AppType.lineNormal,
              color: context.palette.textSecondary,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(PhosphorIconsRegular.trash, size: 18),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          // 空 BoxConstraints 会把热区压到 18dp；删除是危险操作，热区要够大
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          tooltip: '删除这个标定点',
          onPressed: () async {
            try {
              await MapCalibration.removeAt(index);
            } catch (_) {
              if (mounted) setState(() => _error = '标定点删除失败，请检查存储后重试');
              return;
            }
            if (!mounted) return;
            setState(() {});
          },
        ),
      ],
    );
  }

  Widget _surveyRow(int index, MapSurveyPoint point) {
    final time = DateFmt.hm(point.savedAt);
    final detail = <String>[
      if (point.building != null) point.building!,
      if (point.note != null) point.note!,
    ].join(' · ');
    return Row(
      children: <Widget>[
        Expanded(
          child: Text(
            '${point.kind.label}${detail.isEmpty ? '' : '（$detail）'} · '
            '$time · ±${point.accuracy.toStringAsFixed(0)} m (${point.samplesCount} 点)',
            style: TextStyle(
              fontSize: AppType.caption1,
              height: AppType.lineNormal,
              color: context.palette.textSecondary,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(PhosphorIconsRegular.trash, size: 18),
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          tooltip: '删除这个采集点',
          onPressed: () async {
            try {
              await MapSurveyPoints.removeAt(index);
            } catch (e) {
              debugPrint('[map] 采集点删除失败: $e');
              if (mounted) setState(() => _error = '采集点删除失败，请检查存储后重试');
              return;
            }
            if (!mounted) return;
            setState(() {});
          },
        ),
      ],
    );
  }
}
