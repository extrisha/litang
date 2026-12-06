import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../app_tokens.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_palette.dart';
import '../data/campus_labels.dart';
import '../data/geo/campus_label_search.dart';
import '../data/geo/campus_map_geometry.dart';
import '../data/geo/location_fix.dart';
import '../data/internal/internal_settings.dart';
import '../data/map_calibration.dart';
import '../data/map_focus.dart';
import '../data/map_survey_point.dart';
import '../data/map_trace.dart';
import '../data/map_trace_recorder.dart';
import '../data/walk_graph.dart';
import '../widgets/app_layout.dart';
import '../widgets/app_motion.dart';
import '../widgets/app_routes.dart';
import '../widgets/app_toast.dart';
import '../widgets/campus_tile_layer.dart';
import '../widgets/legal_documents.dart';
import 'map/widgets/map_action_buttons.dart';
import 'map/widgets/map_detail_card.dart';
import 'map/widgets/map_dialogs.dart';
import 'map/widgets/map_hud.dart';
import 'map/widgets/map_search_panel.dart';
import 'map/widgets/map_survey_sheet.dart';
import 'map_diagnostics_page.dart';

/// 是否启用地图功能（置 false 可在发版时整体下线）
const bool kMapFeatureEnabled = true;

/// 顶部搜索栏会盖住地图，适配视野时留出 padding。
const EdgeInsets _fitPadding = EdgeInsets.only(
  left: AppSpace.lg,
  top: 128,
  right: AppSpace.lg,
  bottom: 40,
);

/// 校园地图：军工路 516 号校区官方手绘示意图（0.4.0 底图），
/// 已用 36 个 OSM 控制点配准到 WGS-84，支持搜索、GPS 定位与课表联动。
class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  CampusLabel? _selected;
  CampusLabel? _origin;
  CampusLabel? _pending;
  String _query = '';
  bool _showLabels = true;
  bool _showWalkGraph = false;

  MapCamera? _camera;
  double _zoom = kMapInitialZoom;

  /// 底图就绪标志：未就绪前收到的课表跳转先暂存在 [_pending]。
  bool _ready = false;

  /// 防止软回弹触发的 move 再次进入 `_handlePosition` 形成递归。
  bool _clamping = false;
  double? _lastBuildZoom;
  LatLng? _lastBuildCenter;

  LatLng? _userLocation;

  /// 未经校准的原始 GPS 点，用于标定时算偏差。
  LatLng? _rawFix;
  DateTime? _rawFixAt;
  double? _userHeading;

  /// 系统上报的定位精度（米），用来画精度圈。
  double? _accuracyMeters;
  bool _locating = false;

  /// A* 算出的步行路线。
  WalkRoute? _route;

  String? _cachedSearchQuery;
  List<CampusLabel> _cachedSearchResults = const <CampusLabel>[];
  String _cachedWalkGraphKey = '';
  List<Polyline> _cachedWalkGraphPolylines = const <Polyline>[];

  List<CampusLabel> _searchResultsFor(String query) {
    if (_cachedSearchQuery == query) return _cachedSearchResults;
    _cachedSearchQuery = query;
    return _cachedSearchResults = CampusLabelSearch.search(query);
  }

  List<Polyline> _walkGraphPolylinesFor(Color color) {
    final (east, north) = MapCalibration.offsetMeters;
    final edges = WalkGraph.edges;
    final key = '${color.toARGB32()}:${edges.length}:$east:$north';
    if (_cachedWalkGraphKey == key) return _cachedWalkGraphPolylines;
    _cachedWalkGraphKey = key;
    return _cachedWalkGraphPolylines = <Polyline>[
      for (final (a, b) in edges)
        Polyline(
          points: <LatLng>[MapCalibration.apply(a), MapCalibration.apply(b)],
          strokeWidth: 2,
          color: color,
        ),
    ];
  }

  late final TraceRecorder _traceRecorder;
  AnimationController? _flying;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    InternalMode.instance.settings.addListener(_onInternalChanged);
    MapFocus.target.addListener(_onMapFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onMapFocus());
    MapCalibration.load().then((_) {
      if (mounted) setState(() {});
    }, onError: (Object _) => _toast('标定数据暂未读取完成，请检查本地存储后重试'));
    MapSurveyPoints.load().then((_) {
      if (mounted) setState(() {});
    }, onError: (Object _) => _toast('采集点暂未读取完成，请检查本地存储后重试'));
    // 路网与轨迹在后台加载，加载完不影响既有交互
    WalkGraph.load().then((_) {
      if (mounted) setState(() {});
    });
    MapTraces.load().then((_) {
      if (mounted) setState(() {});
    }, onError: (Object _) => _toast('路线历史暂未读取完成，请检查本地存储后重试'));
    _traceRecorder = TraceRecorder(onNotice: _toast)
      ..addListener(_onTraceChanged);
    _traceRecorder.restoreDraft();
  }

  void _onTraceChanged() {
    if (mounted) setState(() {});
  }

  void _onInternalChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_traceRecorder.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    InternalMode.instance.settings.removeListener(_onInternalChanged);
    _traceRecorder
      ..removeListener(_onTraceChanged)
      ..dispose();
    MapFocus.target.removeListener(_onMapFocus);
    _stopFlying();
    _mapController.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------- 焦点与相机

  void _onMapFocus() {
    if (!mounted) return;
    final place = MapFocus.target.value;
    if (place == null) return;
    MapFocus.consume();
    final label = CampusMapGeometry.resolvePlace(place);
    if (label == null) return;
    if (_ready) {
      _focusLabel(label);
    } else {
      _pending = label;
    }
  }

  void _handleReady() {
    _ready = true;
    _camera = _mapController.camera;

    final pending = _pending;
    if (pending != null) {
      _pending = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusLabel(pending);
      });
      return;
    }
    // 首帧就要把标签算出来，否则要等用户拖动才出现
    _lastBuildCenter = _camera?.center;
    _lastBuildZoom = _camera?.zoom;
    if (mounted) setState(() {});
  }

  void _handlePosition(MapCamera camera, bool hasGesture) {
    _camera = camera;
    _zoom = camera.zoom;
    if (!_ready) return;
    if (hasGesture && _flying != null) {
      _stopFlying();
    }

    // 手势中心留在校区主体；额外外扩会让高缩放视口整屏落到海报外
    if (hasGesture && !_clamping && !kCampusBounds.contains(camera.center)) {
      _clamping = true;
      _mapController.move(
        CampusMapGeometry.clampToCampusBounds(camera.center),
        camera.zoom,
      );
      _clamping = false;
    }

    final moved =
        _lastBuildCenter == null ||
        CampusMapGeometry.distance.as(
              LengthUnit.Meter,
              _lastBuildCenter!,
              camera.center,
            ) >
            60;
    final zoomed =
        _lastBuildZoom == null || (_lastBuildZoom! - camera.zoom).abs() > 0.12;
    if (!moved && !zoomed) return;

    _lastBuildCenter = camera.center;
    _lastBuildZoom = camera.zoom;
    if (mounted) setState(() {});
  }

  void _stopFlying() {
    final flying = _flying;
    if (flying == null) return;
    _flying = null;
    flying.stop();
    flying.dispose();
  }

  void _flyTo(LatLng destination, double zoom) {
    if (!_ready) return;
    _stopFlying();
    if (AppMotion.reduce(context)) {
      _mapController.move(destination, zoom);
      return;
    }
    final camera = _mapController.camera;
    final latTween = Tween<double>(
      begin: camera.center.latitude,
      end: destination.latitude,
    );
    final lngTween = Tween<double>(
      begin: camera.center.longitude,
      end: destination.longitude,
    );
    final zoomTween = Tween<double>(begin: camera.zoom, end: zoom);

    final controller = AnimationController(
      duration: AppMotion.mapFly,
      vsync: this,
    );
    _flying = controller;
    final animation = controller.drive(
      CurveTween(curve: AppMotion.mapFlyCurve),
    );

    controller.addListener(() {
      if (!mounted) return;
      _mapController.move(
        LatLng(latTween.evaluate(animation), lngTween.evaluate(animation)),
        zoomTween.evaluate(animation),
      );
    });
    // 不在 status 回调里 dispose 自己；由下一次 _flyTo、手势拖动或 dispose() 回收
    controller.forward();
  }

  void _focusLabel(CampusLabel label) {
    final switching =
        _selected == null || !CampusLabelLayout.isSame(_selected!, label);
    setState(() {
      _selected = label;
      if (switching) _route = null;
      _query = '';
      _searchController.clear();
      _searchFocus.unfocus();
    });
    _flyTo(LatLng(label.lat, label.lng), math.max(_zoom, kMapFocusZoom));
    final origin = _origin;
    if (origin != null &&
        !CampusLabelLayout.isSame(origin, label) &&
        WalkGraph.isLoaded) {
      _routeTo(label);
    }
  }

  void _handleMapTap(LatLng point) {
    if (_query.isNotEmpty || _searchFocus.hasFocus) {
      _searchFocus.unfocus();
      if (_query.isNotEmpty) {
        _searchController.clear();
        setState(() => _query = '');
      }
      return;
    }
    final best = CampusMapGeometry.findNearbyLabel(point);
    if (best != null) {
      _focusLabel(best);
    } else if (_selected != null) {
      setState(() => _selected = null);
    }
  }

  // ---------------------------------------------------------------- 定位与校准

  Future<void> _locateUser() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final blocker = await MapLocationFixer.check();
      if (!mounted) return;
      if (blocker != null) {
        _toast(blocker.message);
        await MapLocationFixer.openSettings(blocker);
        return;
      }

      final last = await MapLocationFixer.lastKnown();
      if (!mounted) return;
      if (last != null) {
        _applyFix(
          last.latitude,
          last.longitude,
          last.accuracy,
          last.heading,
          fly: false,
          measuredAt: last.measuredAt,
        );
      }

      final fix = await MapLocationFixer.collect();
      if (!mounted) return;
      if (fix == null) {
        if (last != null) {
          final point =
              _userLocation ??
              MapCalibration.apply(LatLng(last.latitude, last.longitude));
          final meters = CampusMapGeometry.distance.as(
            LengthUnit.Meter,
            point,
            kCampusCenter,
          );
          if (meters <= 2500) {
            _flyTo(point, math.max(_zoom, 18.0));
            _toast('只拿到上次的定位记录，精度可能较差');
          } else {
            _toast('当前不在上理主要校区范围内（上次定位记录）');
          }
        } else {
          _toast('暂时拿不到定位，请到室外或稍后再试');
        }
        return;
      }
      _applyFix(fix.latitude, fix.longitude, fix.accuracy, fix.heading);
    } catch (_) {
      if (mounted) _toast('获取定位失败，请确认系统定位已开启');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _applyFix(
    double latitude,
    double longitude,
    double accuracy,
    double heading, {
    bool fly = true,
    DateTime? measuredAt,
  }) {
    if (!mounted) return;
    final raw = LatLng(latitude, longitude);
    _rawFix = raw;
    _rawFixAt = measuredAt ?? DateTime.now();
    final point = MapCalibration.apply(raw);
    setState(() {
      _userLocation = point;
      _accuracyMeters = accuracy;
      _userHeading = heading > 0 ? heading : null;
    });
    if (!fly) return;

    final meters = CampusMapGeometry.distance.as(
      LengthUnit.Meter,
      point,
      kCampusCenter,
    );
    final accuracyText = (accuracy.isFinite && accuracy >= 1)
        ? '（精度约 ${accuracy.round()} 米）'
        : '';
    final poor = !accuracy.isFinite || accuracy > 35;
    final calibrated = MapCalibration.active ? '，已套用校准' : '';
    if (meters <= 2500) {
      _flyTo(point, math.max(_zoom, 18.0));
      _toast(
        '已定位到当前位置$accuracyText$calibrated${poor ? '，建议到室外或开启 Wi-Fi 扫描' : ''}',
      );
    } else {
      // 地图只有校园范围，镜头不做无意义的越界移动
      _toast('当前不在上理主要校区范围内$accuracyText');
    }
  }

  /// 长按地图：把一个已知点存成校准样本（偏差 = 你指的位置 − 系统定位）。
  Future<void> _handleMapLongPress(LatLng point) async {
    if (!InternalMode.instance.settings.value.mapSurveyEnabled) return;
    final raw = _rawFix;
    final accuracy = _accuracyMeters;
    if (raw == null || accuracy == null) {
      _toast('先点右下角定位，拿到当前位置再校准');
      return;
    }
    if (_rawFixAt == null ||
        DateTime.now().difference(_rawFixAt!) > const Duration(minutes: 1)) {
      _toast('这次定位已过期，请重新定位后再校准');
      return;
    }
    if (!accuracy.isFinite || accuracy <= 0) {
      _toast('当前定位精度异常，请到室外再校准');
      return;
    }
    if (accuracy > 25) {
      _toast('当前精度约 ${accuracy.round()} m，请到室外再校准');
      return;
    }

    final snapped = CampusMapGeometry.snapToBuildingCorner(point);
    final snapMeters = CampusMapGeometry.distance.as(
      LengthUnit.Meter,
      point,
      snapped,
    );
    final offsetMeters = CampusMapGeometry.distance.as(
      LengthUnit.Meter,
      MapCalibration.apply(raw),
      snapped,
    );

    final confirmed = await showCalibrationConfirmDialog(
      context,
      snapMeters: snapMeters,
      offsetMeters: offsetMeters,
    );
    if (!confirmed || !mounted) return;

    try {
      await MapCalibration.add(
        MapCalibrationSample(
          gpsLat: raw.latitude,
          gpsLng: raw.longitude,
          mapLat: snapped.latitude,
          mapLng: snapped.longitude,
          accuracy: accuracy,
          savedAt: DateTime.now(),
        ),
      );
    } catch (_) {
      _toast('校准点未保存，请检查存储空间后重试');
      return;
    }
    if (!mounted) return;
    setState(() => _userLocation = MapCalibration.apply(raw));
    _toast('已记录第 ${MapCalibration.count} 个校准点：${MapCalibration.describe()}');
  }

  // ---------------------------------------------------------------- 步行路线与采集

  void _toggleOrigin(CampusLabel label) {
    final origin = _origin;
    if (origin != null && CampusLabelLayout.isSame(origin, label)) {
      _clearOrigin();
      return;
    }
    if (WalkGraph.isLoaded && WalkGraph.connectorFor(label.name) == null) {
      _toast('该建筑尚无可用的道路接点，暂不能设为起点');
      return;
    }
    setState(() {
      _origin = label;
      _route = null;
    });
    _toast('已设「${label.name}」为起点，点击或搜索目标建筑即可规划路线');
  }

  void _clearOrigin() {
    setState(() {
      _origin = null;
      _route = null;
    });
    _toast('已取消自定义起点');
  }

  void _routeTo(CampusLabel label) {
    final origin = _origin;
    if (origin != null) {
      if (CampusLabelLayout.isSame(origin, label)) {
        _toast('起点和终点是同一地点');
        return;
      }
      if (!WalkGraph.isLoaded) {
        _toast('路网数据还在加载，稍后再试');
        return;
      }
      final fromConnector = WalkGraph.connectorFor(origin.name);
      if (fromConnector == null) {
        _toast('起点「${origin.name}」尚无可用的道路接点');
        return;
      }
      final toConnector = WalkGraph.connectorFor(label.name);
      if (toConnector == null) {
        _toast('该建筑尚无可用的道路接点，请结合现场入口通行');
        return;
      }
      final start = WalkGraph.nodeAt(fromConnector);
      final target = WalkGraph.nodeAt(toConnector);
      final route = WalkGraph.route(
        start,
        target,
        fromNode: fromConnector,
        toNode: toConnector,
      );
      if (route == null) {
        _toast('没找到可走的路线');
        return;
      }
      setState(() => _route = route);
      final calStart = MapCalibration.apply(start);
      final calTarget = MapCalibration.apply(target);
      _flyTo(
        LatLng(
          (calStart.latitude + calTarget.latitude) / 2,
          (calStart.longitude + calTarget.longitude) / 2,
        ),
        math.max(_zoom, 17.2),
      );
      final approx =
          WalkGraph.hasApproximateConnector(origin.name) ||
          WalkGraph.hasApproximateConnector(label.name);
      _toast(
        approx
            ? '已导航至附近道路，建筑入口请现场确认 · ${route.distanceText}'
            : '${origin.name} → ${label.name} · 步行 ${route.distanceText} · ${route.durationText}',
      );
      return;
    }

    final start = _rawFix;
    if (start == null) {
      _toast('先点右下角定位，才能从当前位置算路线');
      return;
    }
    if (CampusMapGeometry.distance.as(LengthUnit.Meter, start, kCampusCenter) >
        2500) {
      _toast('当前不在上理主要校区范围内，无法规划校内步行路线');
      return;
    }
    if (!WalkGraph.isLoaded) {
      _toast('路网数据还在加载，稍后再试');
      return;
    }
    final connector = WalkGraph.connectorFor(label.name);
    if (connector == null) {
      _toast('该建筑尚无可用的道路接点，请结合现场入口通行');
      return;
    }
    final target = WalkGraph.nodeAt(connector);
    final route = WalkGraph.route(start, target, toNode: connector);
    if (route == null) {
      _toast('没找到可走的路线');
      return;
    }
    setState(() => _route = route);
    final calStart = MapCalibration.apply(start);
    final calTarget = MapCalibration.apply(target);
    _flyTo(
      LatLng(
        (calStart.latitude + calTarget.latitude) / 2,
        (calStart.longitude + calTarget.longitude) / 2,
      ),
      math.max(_zoom, 17.2),
    );
    _toast(
      WalkGraph.hasApproximateConnector(label.name)
          ? '已导航至附近道路，建筑入口请现场确认 · ${route.distanceText}'
          : '步行 ${route.distanceText} · ${route.durationText}',
    );
  }

  Future<void> _openSurveyPointSheet() async {
    final point = await showMapSurveyPointSheet(
      context,
      initialFix: _rawFix,
      initialAccuracy: _accuracyMeters,
      initialFixAt: _rawFixAt,
    );
    if (point == null || !mounted) return;
    try {
      await MapSurveyPoints.add(point);
    } catch (e) {
      debugPrint('[map] 采集点保存失败: $e');
      if (mounted) _toast('采集点未保存，请检查存储空间后重试');
      return;
    }
    if (!mounted) return;
    setState(() {});
    _toast('已记录${point.kind.label}（精度 ±${point.accuracy.round()} m）');
  }

  Future<void> _chooseTraceMode() async {
    if (_traceRecorder.busy || _traceRecorder.draftLoading) return;
    if (_traceRecorder.points.isNotEmpty) {
      final action = await showTraceDraftDialog(
        context,
        pointCount: _traceRecorder.points.length,
      );
      if (!mounted || action == null) return;
      switch (action) {
        case TraceDraftAction.resume:
          return _traceRecorder.start(_traceRecorder.mode, resume: true);
        case TraceDraftAction.save:
          return _stopTrace();
        case TraceDraftAction.discard:
          try {
            await _traceRecorder.discardDraft();
          } catch (_) {
            _toast('草稿清除失败，请检查存储空间后重试');
            return;
          }
          if (!mounted) return;
      }
    }
    final mode = await showTraceModeDialog(context);
    if (mode == null || !mounted) return;
    await _traceRecorder.start(mode);
  }

  Future<void> _stopTrace() async {
    if (_traceRecorder.busy) return;
    setState(() => _traceRecorder.busy = true);
    try {
      await _traceRecorder.pause();
      if (!mounted) return;
      final points = List<LatLng>.from(_traceRecorder.points);
      if (points.length < 3) {
        _toast('轨迹不足 3 个点，已保留草稿，可继续记录或丢弃');
        return;
      }

      final from = await showBuildingPickerDialog(
        context,
        title: '这次从哪里出发？',
        candidates: CampusMapGeometry.nearestBuildings(
          MapCalibration.apply(points.first),
        ),
      );
      if (from == null || !mounted) return;
      final to = await showBuildingPickerDialog(
        context,
        title: '走到哪栋楼？',
        candidates: CampusMapGeometry.nearestBuildings(
          MapCalibration.apply(points.last),
        ),
      );
      if (to == null || !mounted) return;

      final saved = await _traceRecorder.save(
        fromName: from.name,
        toName: to.name,
      );
      if (!mounted) return;
      if (saved == 0) {
        _toast('轨迹不足 3 个点，已保留草稿，可继续记录或丢弃');
        return;
      }
      _toast('已保存：${from.name} → ${to.name}（$saved 个点）');
    } catch (_) {
      _toast('保存失败，当前记录仍保留，请检查存储空间后重试');
    } finally {
      if (mounted) setState(() => _traceRecorder.busy = false);
    }
  }

  void _toast(String message) {
    if (mounted) AppToast.show(context, message);
  }

  Future<void> _openExternalNavigation(CampusLabel label) async {
    final name = Uri.encodeComponent(label.name);
    final geoUri = Uri.parse(
      'geo:${label.lat},${label.lng}?q=${label.lat},${label.lng}($name)',
    );
    try {
      if (await canLaunchUrl(geoUri)) {
        await launchUrl(geoUri);
      } else if (mounted) {
        _toast('未找到可用的外部地图应用');
      }
    } catch (_) {
      if (mounted) _toast('无法拉起外部地图应用');
    }
  }

  List<Marker> _buildLabelMarkers() {
    final camera = _camera;
    if (camera == null) {
      return const <Marker>[];
    }
    final placed = CampusLabelLayout.placeVisible(
      labels: kCampusLabels,
      showLabels: _showLabels,
      zoom: _zoom,
      visibleBounds: camera.visibleBounds,
      screenSize: MediaQuery.sizeOf(context),
      projectToScreen: camera.latLngToScreenOffset,
      selected: _selected,
    );
    if (placed.isEmpty) {
      return const <Marker>[];
    }
    final fade = CampusLabelLayout.fadeOpacity(_zoom);
    return <Marker>[
      for (final item in placed)
        Marker(
          point: item.point,
          width: item.width,
          height: CampusLabelLayout.chipHeight,
          alignment: Alignment.center,
          child: Opacity(
            opacity: item.selected ? 1 : fade,
            child: MapLabelChip(
              label: item.label,
              selected: item.selected,
              onTap: () => _focusLabel(item.label),
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!kMapFeatureEnabled) {
      return Scaffold(
        appBar: AppBar(title: const Text('校园地图')),
        body: const Center(child: Text('校园地图功能维护中')),
      );
    }

    final selected = _selected;
    final origin = _origin;
    final userLocation = _userLocation;
    final surveyMode = InternalMode.instance.settings.value.mapSurveyEnabled;
    final isOrigin =
        selected != null &&
        origin != null &&
        CampusLabelLayout.isSame(origin, selected);
    final isWide = AppLayout.isWide(context);

    Positioned buildOverlay({
      double narrowInset = 14,
      double wideInset = AppSpace.md,
      double? top,
      double? bottom,
      required Widget child,
    }) => Positioned(
      left: isWide ? wideInset : narrowInset,
      right: isWide ? null : narrowInset,
      width: isWide ? AppContentWidth.mapOverlay : null,
      top: top,
      bottom: bottom,
      child: child,
    );

    final hasTraceBanner =
        _traceRecorder.recording || _traceRecorder.points.isNotEmpty;
    final searchMaxHeight = math
        .max(
          120.0,
          MediaQuery.sizeOf(context).height -
              MediaQuery.paddingOf(context).vertical -
              MediaQuery.viewInsetsOf(context).bottom -
              108 -
              16,
        )
        .clamp(120.0, 360.0)
        .toDouble();
    return Scaffold(
      backgroundColor: p.card,
      body: SafeArea(
        child: Stack(
          children: <Widget>[
            Positioned.fill(child: _buildMap()),
            buildOverlay(
              narrowInset: 0,
              wideInset: 0,
              top: 0,
              child: MapTopBar(
                showLabels: _showLabels,
                onToggleLabels: () {
                  setState(() => _showLabels = !_showLabels);
                  _toast(_showLabels ? '已显示地点标签' : '已隐藏地点标签');
                },
                showWalkGraphToggle: surveyMode,
                showWalkGraph: _showWalkGraph,
                onToggleWalkGraph: () {
                  setState(() => _showWalkGraph = !_showWalkGraph);
                  _toast(_showWalkGraph ? '已显示路网预览' : '已隐藏路网预览');
                },
                searchController: _searchController,
                searchFocus: _searchFocus,
                onQueryChanged: (value) =>
                    setState(() => _query = value.trim()),
                onClearQuery: () {
                  _searchController.clear();
                  setState(() => _query = '');
                },
              ),
            ),
            if (_query.isNotEmpty)
              buildOverlay(
                top: 108,
                child: MapSearchResultsPanel(
                  results: _searchResultsFor(_query),
                  maxHeight: searchMaxHeight,
                  onTapLabel: _focusLabel,
                ),
              ),
            if (_query.isEmpty && hasTraceBanner)
              buildOverlay(
                narrowInset: 0,
                top: 104,
                child: MapTraceStatusBanner(
                  recording: _traceRecorder.recording,
                  modeLabel: _traceRecorder.mode.label,
                  pointCount: _traceRecorder.points.length,
                ),
              ),
            if (_query.isEmpty && !hasTraceBanner && origin != null)
              buildOverlay(
                top: 104,
                child: MapOriginBanner(
                  originName: origin.name,
                  onClear: _clearOrigin,
                ),
              ),
            if (_query.isEmpty)
              Positioned(
                left: 14,
                right: 76,
                bottom: selected == null ? 18 : 172,
                child: Align(
                  alignment: Alignment.bottomLeft,
                  child: MapAttributionBadge(
                    onTap: () => showMapAttributionDialog(context),
                  ),
                ),
              ),
            Positioned(
              right: 14,
              bottom: isWide || selected == null ? 24 : 172,
              child: MapActionButtons(
                showSurveyTools: surveyMode,
                recording: _traceRecorder.recording,
                traceBusy: _traceRecorder.busy,
                draftLoading: _traceRecorder.draftLoading,
                locating: _locating,
                hasUserLocation: userLocation != null,
                onAddSurveyPoint: _openSurveyPointSheet,
                onRecord: _traceRecorder.recording
                    ? _stopTrace
                    : _chooseTraceMode,
                onLocate: _locateUser,
                onLocateLongPress: () async {
                  if (!InternalMode.instance.settings.value.enabled) return;
                  await Navigator.of(context)
                      .push(appRoute<void>((_) => const MapDiagnosticsPage()));
                  if (mounted && _rawFix != null) {
                    setState(
                      () => _userLocation = MapCalibration.apply(_rawFix!),
                    );
                  }
                },
              ),
            ),
            if (selected != null)
              buildOverlay(
                bottom: 16,
                child: MapDetailCard(
                  label: selected,
                  distanceText: isOrigin
                      ? '当前起点'
                      : origin != null
                      ? CampusMapGeometry.formatDistanceTo(
                          LatLng(origin.lat, origin.lng),
                          selected,
                          prefix: '距起点约',
                        )
                      : userLocation == null
                      ? null
                      : CampusMapGeometry.formatDistanceTo(
                          userLocation,
                          selected,
                        ),
                  routeText: _route == null
                      ? null
                      : origin != null
                      ? '从 ${origin.name} 出发 · ${_route!.distanceText} · ${_route!.durationText}'
                      : '步行 ${_route!.distanceText} · ${_route!.durationText}',
                  isOrigin: isOrigin,
                  onClose: () => setState(() => _selected = null),
                  onClearRoute: () => setState(() => _route = null),
                  onWalkRoute: isOrigin ? null : () => _routeTo(selected),
                  onSetOrigin: () => _toggleOrigin(selected),
                  onNavigateExternal: () => _openExternalNavigation(selected),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildMap() {
    final p = context.palette;
    final surveyMode = InternalMode.instance.settings.value.mapSurveyEnabled;
    return Semantics(
      container: true,
      label: '校园地图画布',
      child: FlutterMap(
        mapController: _mapController,
        options: MapOptions(
          initialCameraFit: CameraFit.bounds(
            bounds: kCampusBounds,
            padding: _fitPadding,
          ),
          minZoom: kMapMinZoom,
          maxZoom: kMapMaxZoom,
          // 边界用软回弹实现：不用 CameraConstraint，避免每次 rebuild 触发 debug 断言
          backgroundColor: p.card,
          interactionOptions: const InteractionOptions(
            flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
          ),
          onMapReady: _handleReady,
          onPositionChanged: _handlePosition,
          onTap: (_, point) => _handleMapTap(point),
          onLongPress: (_, point) => _handleMapLongPress(point),
        ),
        children: <Widget>[
          const CampusTileLayer(),
          if (surveyMode && _showWalkGraph && WalkGraph.isLoaded)
            PolylineLayer(
              polylines: _walkGraphPolylinesFor(
                p.mapAccent.withValues(alpha: 0.45),
              ),
            ),
          if (_userLocation != null &&
              _accuracyMeters != null &&
              _accuracyMeters!.isFinite &&
              _accuracyMeters! > 0)
            CircleLayer(
              circles: <CircleMarker>[
                CircleMarker(
                  point: _userLocation!,
                  radius: _accuracyMeters!,
                  useRadiusInMeter: true,
                  color: p.mapAccent.withValues(alpha: 0.10),
                  borderColor: p.mapAccent.withValues(alpha: 0.40),
                  borderStrokeWidth: 1,
                ),
              ],
            ),
          MarkerLayer(markers: _buildLabelMarkers()),
          if (_route != null)
            PolylineLayer(
              polylines: <Polyline>[
                Polyline(
                  points: _route!.points.map(MapCalibration.apply).toList(),
                  strokeWidth: 4,
                  color: p.usstRed,
                  borderStrokeWidth: 1.5,
                  borderColor: Colors.white,
                ),
              ],
            ),
          if (_origin != null)
            MarkerLayer(
              markers: <Marker>[
                buildMapOriginMarker(
                  context,
                  point: LatLng(_origin!.lat, _origin!.lng),
                ),
              ],
            ),
          if (_traceRecorder.points.length > 1)
            PolylineLayer(
              polylines: <Polyline>[
                Polyline(
                  points: _traceRecorder.points
                      .map(MapCalibration.apply)
                      .toList(),
                  strokeWidth: 4,
                  color: p.mapAccent,
                ),
              ],
            ),
          if (surveyMode && MapSurveyPoints.points.isNotEmpty)
            MarkerLayer(
              markers: <Marker>[
                for (final sp in MapSurveyPoints.points)
                  buildMapSurveyMarker(
                    context,
                    point: sp,
                    displayPoint: MapCalibration.apply(LatLng(sp.lat, sp.lng)),
                  ),
              ],
            ),
          if (_userLocation != null)
            MarkerLayer(
              markers: <Marker>[
                buildMapUserMarker(
                  context,
                  point: _userLocation!,
                  heading: _userHeading,
                ),
              ],
            ),
        ],
      ),
    );
  }
}
