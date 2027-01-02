import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_icons/phosphor_icons.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../app_palette.dart';
import '../../../app_tokens.dart';
import '../../../data/geo/campus_map_geometry.dart';
import '../../../data/geo/location_fix.dart';
import '../../../data/map_calibration.dart';
import '../../../data/map_survey_point.dart';
import '../../../widgets/app_choice_chip.dart';
import '../../../widgets/app_overlays.dart';
import '../../../widgets/app_spinner.dart';

/// 实地采样打点抽屉：支持静止 15 秒中位数采点或单次定位，标注入口/台阶/封路等。
Future<MapSurveyPoint?> showMapSurveyPointSheet(
  BuildContext context, {
  LatLng? initialFix,
  double? initialAccuracy,
  DateTime? initialFixAt,
}) {
  return showAppSheet<MapSurveyPoint>(
    context: context,
    builder: (_) => _MapSurveyPointSheet(
      initialFix: initialFix,
      initialAccuracy: initialAccuracy,
      initialFixAt: initialFixAt,
    ),
  );
}

class _MapSurveyPointSheet extends StatefulWidget {
  const _MapSurveyPointSheet({
    required this.initialFix,
    required this.initialAccuracy,
    required this.initialFixAt,
  });

  final LatLng? initialFix;
  final double? initialAccuracy;
  final DateTime? initialFixAt;

  @override
  State<_MapSurveyPointSheet> createState() => _MapSurveyPointSheetState();
}

class _MapSurveyPointSheetState extends State<_MapSurveyPointSheet> {
  static const int _stationarySeconds = 15;
  static const int _minEarlyFinishSamples = 5;

  final TextEditingController _noteController = TextEditingController();

  SurveyPointKind _kind = SurveyPointKind.entrance;
  String? _building;

  LatLng? _point;
  double? _accuracy;
  int _samplesCount = 0;
  double _spreadMeters = 0;

  bool _locatingOnce = false;
  bool _startingStationary = false;
  bool _sampling = false;
  int _remaining = 0;
  String? _statusError;

  final List<({double lat, double lng, double accuracy})> _rawSamples =
      <({double lat, double lng, double accuracy})>[];
  StreamSubscription<Position>? _sub;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final fix = widget.initialFix;
    final acc = widget.initialAccuracy;
    final at = widget.initialFixAt;
    if (fix != null &&
        acc != null &&
        at != null &&
        acc.isFinite &&
        acc > 0 &&
        acc <= 35 &&
        DateTime.now().difference(at) <= const Duration(seconds: 60)) {
      _point = fix;
      _accuracy = acc;
      _samplesCount = 1;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _locateOnce() async {
    if (_locatingOnce || _sampling) return;
    setState(() {
      _locatingOnce = true;
      _statusError = null;
    });
    try {
      final blocker = await MapLocationFixer.check();
      if (!mounted) return;
      if (blocker != null) {
        setState(() => _statusError = blocker.message);
        return;
      }
      final fix = await MapLocationFixer.collect();
      if (!mounted) return;
      if (fix == null || !fix.accuracy.isFinite || fix.accuracy <= 0) {
        setState(() => _statusError = '暂时拿不到有效定位，请到开阔处重试');
        return;
      }
      setState(() {
        _point = LatLng(fix.latitude, fix.longitude);
        _accuracy = fix.accuracy;
        _samplesCount = 1;
        _spreadMeters = 0;
      });
    } catch (e) {
      debugPrint('[map] 单次定位失败: $e');
      if (mounted) setState(() => _statusError = '单次定位失败，请检查定位开关');
    } finally {
      if (mounted) setState(() => _locatingOnce = false);
    }
  }

  Future<void> _startStationary() async {
    if (_sampling || _locatingOnce || _startingStationary) return;
    _startingStationary = true;
    try {
      setState(() {
        _statusError = null;
      });
      final blocker = await MapLocationFixer.check();
      if (!mounted) return;
      if (blocker != null) {
        setState(() => _statusError = blocker.message);
        return;
      }

      _rawSamples.clear();
      _timer?.cancel();
      await _sub?.cancel();
      if (!mounted) return;

      final settings = defaultTargetPlatform == TargetPlatform.android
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

      setState(() {
        _sampling = true;
        _remaining = _stationarySeconds;
      });

      _sub = Geolocator.getPositionStream(locationSettings: settings).listen(
        (p) {
          if (!mounted || !_sampling) return;
          if (!p.accuracy.isFinite || p.accuracy <= 0 || p.accuracy > 50) {
            return;
          }
          _rawSamples.add((
            lat: p.latitude,
            lng: p.longitude,
            accuracy: p.accuracy,
          ));
          setState(() {});
        },
        onError: (_) {
          if (!mounted) return;
          _finishStationary(error: 'GPS 采样中断，请保持在室外开阔处');
        },
        cancelOnError: true,
      );

      _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted || !_sampling) {
          timer.cancel();
          return;
        }
        setState(() => _remaining--);
        if (_remaining <= 0) {
          timer.cancel();
          _finishStationary();
        }
      });
    } catch (e) {
      debugPrint('[map] 静止采样启动失败: ${e.runtimeType}');
      _timer?.cancel();
      _timer = null;
      unawaited(_sub?.cancel() ?? Future<void>.value());
      _sub = null;
      if (mounted) {
        setState(() {
          _sampling = false;
          _statusError = '启动 GPS 采样失败，请检查定位权限后重试';
        });
      }
    } finally {
      _startingStationary = false;
    }
  }

  void _finishStationary({String? error}) {
    _timer?.cancel();
    _timer = null;
    unawaited(_sub?.cancel() ?? Future<void>.value());
    _sub = null;

    final summary = StationaryGpsFilter.summarize(_rawSamples);
    if (!mounted) return;
    setState(() {
      _sampling = false;
      if (summary != null) {
        _point = LatLng(summary.lat, summary.lng);
        _accuracy = summary.accuracy;
        _samplesCount = summary.count;
        _spreadMeters = summary.spreadMeters;
        _statusError = null;
      } else {
        _statusError = error ?? '未采集到精度 ≤50 m 的有效样本，请到开阔处重试';
      }
    });
  }

  void _submit() {
    final point = _point;
    final accuracy = _accuracy;
    if (point == null || accuracy == null || _sampling) return;
    final now = DateTime.now();
    final note = _noteController.text.trim();
    Navigator.of(context).pop(
      MapSurveyPoint(
        id: '${now.microsecondsSinceEpoch}',
        kind: _kind,
        lat: point.latitude,
        lng: point.longitude,
        accuracy: accuracy,
        samplesCount: _samplesCount < 1 ? 1 : _samplesCount,
        spreadMeters: _spreadMeters,
        building: _building,
        note: note.isEmpty ? null : note,
        savedAt: now,
      ),
    );
  }

  LatLng? _cachedNearbyPoint;
  (double, double) _cachedNearbyOffset = (0, 0);
  List<({String name, int meters})> _cachedNearby =
      const <({String name, int meters})>[];

  List<({String name, int meters})> _nearbyFor(LatLng? point) {
    if (point == null) return const <({String name, int meters})>[];
    final offset = MapCalibration.offsetMeters;
    if (_cachedNearbyPoint == point && _cachedNearbyOffset == offset) {
      return _cachedNearby;
    }
    _cachedNearbyPoint = point;
    _cachedNearbyOffset = offset;
    return _cachedNearby = <({String name, int meters})>[
      for (final item in CampusMapGeometry.nearestBuildings(
        MapCalibration.apply(point),
        limit: 5,
      ))
        (name: item.label.name, meters: item.meters),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final nearby = _nearbyFor(_point);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: bottomInset),
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(
            left: AppSpace.lg,
            top: AppSpace.xs,
            right: AppSpace.lg,
            bottom: AppSpace.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Text(
                '标注实地采样点',
                style: TextStyle(
                  fontSize: AppType.headline,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpace.sm),
              Container(
                padding: const EdgeInsets.all(AppSpace.md),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (_sampling)
                      Text(
                        '静止采点中… 还剩 $_remaining 秒 · 已收 ${_rawSamples.length} 个样本',
                        style: TextStyle(
                          fontSize: AppType.subhead,
                          fontWeight: FontWeight.w600,
                          color: p.usstRedText,
                        ),
                      )
                    else if (_point != null && _accuracy != null)
                      Text(
                        '${_point!.latitude.toStringAsFixed(6)}, '
                        '${_point!.longitude.toStringAsFixed(6)}\n'
                        '最优精度 ±${_accuracy!.toStringAsFixed(1)} m · '
                        '$_samplesCount 个样本'
                        '${_samplesCount > 1 ? ' · 散布 ${_spreadMeters.toStringAsFixed(1)} m' : ''}',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          height: AppType.lineNormal,
                          color: p.textPrimary,
                        ),
                      )
                    else
                      Text(
                        '尚未取点，建议站在门外或点位 3–5 m 开阔处做静止采点。',
                        style: TextStyle(
                          fontSize: AppType.footnote,
                          color: p.textSecondary,
                        ),
                      ),
                    if (_statusError != null) ...<Widget>[
                      const SizedBox(height: AppSpace.xs),
                      Text(
                        _statusError!,
                        style: TextStyle(
                          fontSize: AppType.caption1,
                          color: p.danger,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpace.sm),
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: _sampling
                                ? (_rawSamples.length >= _minEarlyFinishSamples
                                      ? () => _finishStationary()
                                      : null)
                                : (_locatingOnce ? null : _startStationary),
                            icon: Icon(
                              _sampling
                                  ? PhosphorIconsRegular.checkCircle
                                  : PhosphorIconsRegular.crosshair,
                              size: 16,
                            ),
                            label: Text(
                              _sampling
                                  ? (_rawSamples.length >=
                                            _minEarlyFinishSamples
                                        ? '完成采点'
                                        : '采集中…')
                                  : '静止采点（$_stationarySeconds 秒）',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppType.footnote,
                              ),
                            ),
                            style: FilledButton.styleFrom(
                              backgroundColor: p.usstRed,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpace.sm),
                        OutlinedButton(
                          onPressed: _sampling || _locatingOnce
                              ? null
                              : _locateOnce,
                          child: _locatingOnce
                              ? AppSpinner.inline(color: p.usstRedText)
                              : const Text(
                                  '单次定位',
                                  style: TextStyle(fontSize: AppType.footnote),
                                ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.md),
              Text(
                '点位类型',
                style: TextStyle(
                  fontSize: AppType.footnote,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpace.tight),
              Wrap(
                spacing: AppSpace.sm,
                runSpacing: AppSpace.sm,
                children: <Widget>[
                  for (final kind in SurveyPointKind.values)
                    AppChoiceChip(
                      label: kind.label,
                      selected: _kind == kind,
                      dense: true,
                      onTap: () => setState(() => _kind = kind),
                    ),
                ],
              ),
              if (nearby.isNotEmpty) ...<Widget>[
                const SizedBox(height: AppSpace.md),
                Text(
                  '关联建筑（可选）',
                  style: TextStyle(
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600,
                    color: p.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpace.tight),
                Wrap(
                  spacing: AppSpace.sm,
                  runSpacing: AppSpace.sm,
                  children: <Widget>[
                    for (final item in nearby)
                      AppChoiceChip(
                        label: '${item.name} (${item.meters}m)',
                        selected: _building == item.name,
                        dense: true,
                        onTap: () => setState(
                          () => _building = _building == item.name
                              ? null
                              : item.name,
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: AppSpace.md),
              TextField(
                controller: _noteController,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: '备注（可选）',
                  hintText: '如：正门 / 东侧 / 约8级台阶 / 施工围挡',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                  ),
                  isDense: true,
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              FilledButton(
                onPressed: _point != null && !_sampling ? _submit : null,
                style: FilledButton.styleFrom(
                  backgroundColor: p.usstRed,
                  padding: const EdgeInsets.symmetric(vertical: AppSpace.md),
                ),
                child: const Text('保存采样点'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
