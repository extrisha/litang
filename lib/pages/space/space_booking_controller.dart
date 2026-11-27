import 'package:flutter/foundation.dart';

import '../../data/app_exception.dart';
import '../../data/auth/jwgl_auth.dart';
import '../../data/date_format.dart';
import '../../data/jwc/space_booking_api.dart';
import '../../data/jwc/space_filters.dart';
import '../../data/request_guard.dart';
import '../../widgets/auth_gate.dart';

/// 空间预约主页面的业务与异步状态协调器（房间列表 / 当前预约 / 历史分页 / 筛选）。
class SpaceBookingController extends ChangeNotifier {
  SpaceBookingController({SpaceBookingApi? initialApi, this.onToast})
    : _injectedApi = initialApi,
      _api = initialApi,
      _selectedDate = DateTime.now();

  final SpaceBookingApi? _injectedApi;
  final void Function(String message)? onToast;

  SpaceBookingApi? _api;
  bool _loading = false;
  String? _error;
  String? _roomsError;
  String? _reservationsError;
  String? _historyError;
  bool _currentLoading = false;
  bool _historyLoading = false;
  int _historyPage = 0;
  bool _hasMoreHistory = false;
  bool _historyResetFailed = false;
  bool _disposed = false;
  bool _actionInFlight = false;

  final RequestGuard _initGuard = RequestGuard();
  final RequestGuard _roomsGuard = RequestGuard();
  final RequestGuard _currentGuard = RequestGuard();
  final RequestGuard _historyGuard = RequestGuard();

  List<SpaceRoom> _rooms = const <SpaceRoom>[];
  DateTime? _roomsDate;
  List<SpaceReservation> _currentReservations = const <SpaceReservation>[];
  List<SpaceReservation> _historyReservations = const <SpaceReservation>[];

  DateTime _selectedDate;
  String _selectedBuilding = SpaceRoomFilters.allBuildings;
  String _selectedCapacityFilter = SpaceRoomFilters.allCapacities;
  int _reservationFilterIndex = 0;

  SpaceBookingApi? get api => _api;
  bool get loading => _loading;
  String? get error => _error;
  String? get roomsError => _roomsError;
  String? get reservationsError => _reservationsError;
  String? get historyError => _historyError;
  bool get currentLoading => _currentLoading;
  bool get historyLoading => _historyLoading;
  bool get hasMoreHistory => _hasMoreHistory;
  bool get historyResetFailed => _historyResetFailed;
  List<SpaceRoom> get rooms => _rooms;
  DateTime get selectedDate => _selectedDate;
  String get selectedBuilding => _selectedBuilding;
  String get selectedCapacityFilter => _selectedCapacityFilter;
  int get reservationFilterIndex => _reservationFilterIndex;

  List<SpaceReservation> get reservations => SpaceReservationFilters.merged(
    _currentReservations,
    _historyReservations,
  );

  List<SpaceRoom> get filteredRooms => SpaceRoomFilters.apply(
    _rooms,
    building: _selectedBuilding,
    capacity: _selectedCapacityFilter,
  );

  List<String> get availableBuildings =>
      SpaceRoomFilters.availableBuildings(_rooms);

  int countForBuilding(String building) => SpaceRoomFilters.countForBuilding(
    _rooms,
    building,
    capacity: _selectedCapacityFilter,
  );

  int countForCapacity(String capacity) => SpaceRoomFilters.countForCapacity(
    _rooms,
    capacity,
    building: _selectedBuilding,
  );

  List<SpaceReservation> get sortedReservations =>
      SpaceReservationFilters.sorted(reservations);

  List<SpaceReservation> get filteredReservations =>
      SpaceReservationFilters.apply(
        sortedReservations,
        _reservationFilterIndex,
      );

  void setBuilding(String building) {
    if (_selectedBuilding == building) return;
    _selectedBuilding = building;
    _notify();
  }

  void setCapacity(String capacity) {
    if (_selectedCapacityFilter == capacity) return;
    _selectedCapacityFilter = capacity;
    _notify();
  }

  void resetRoomFilters() {
    _selectedBuilding = SpaceRoomFilters.allBuildings;
    _selectedCapacityFilter = SpaceRoomFilters.allCapacities;
    _notify();
  }

  void setReservationFilter(int index) {
    if (_reservationFilterIndex == index) return;
    _reservationFilterIndex = index;
    _notify();
  }

  void syncDateFromDetail(DateTime date) {
    if (_isSameDay(date, _selectedDate)) return;
    _selectedDate = date;
    _notify();
  }

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _message(Object error, String fallback) =>
      AppException.messageOf(error, fallback: fallback);

  Future<void> initAndLoad() async {
    final requestId = _initGuard.begin();
    _roomsGuard.invalidate();
    _currentGuard.invalidate();
    _historyGuard.invalidate();
    _loading = true;
    _error = null;
    _roomsError = null;
    _reservationsError = null;
    _historyError = null;
    _currentLoading = true;
    _historyLoading = true;
    _historyResetFailed = false;
    _notify();

    try {
      if (_injectedApi != null) {
        _api = _injectedApi;
      } else {
        final sessionOk = await JwglAuth.instance.ensureSession();
        if (_disposed || !_initGuard.isCurrent(requestId)) return;
        final client = JwglAuth.instance.client;
        if (!sessionOk || client == null) {
          _handleInitFailure(AuthGate.jwgl.messageFor('使用空间预约'));
          return;
        }
        if (_api == null || !identical(_api!.casClient, client)) {
          _api = SpaceBookingApi(client);
          _rooms = const <SpaceRoom>[];
          _roomsDate = null;
          _currentReservations = const <SpaceReservation>[];
          _historyReservations = const <SpaceReservation>[];
        }
      }
      final ok = await _api!.ensureAuthenticated();
      if (_disposed || !_initGuard.isCurrent(requestId)) return;
      if (!ok) {
        _handleInitFailure(
          _api!.lastLoginRequiredRelogin
              ? AuthGate.jwgl.expiredMessage
              : '统一身份认证（CAS）免密登录空间预约失败，请使用校园网访问',
        );
        return;
      }
      await Future.wait<void>(<Future<void>>[
        loadRooms(_selectedDate),
        loadCurrentReservations(),
        loadHistory(reset: true),
      ]);
    } catch (e) {
      if (_disposed || !_initGuard.isCurrent(requestId)) return;
      _handleInitFailure(_message(e, '空间预约加载失败，请使用校园网访问'));
    }
  }

  void _handleInitFailure(String message) {
    final hasData = _rooms.isNotEmpty || reservations.isNotEmpty;
    _loading = false;
    _currentLoading = false;
    _historyLoading = false;
    _error = message;
    _notify();
    if (hasData) {
      onToast?.call('刷新失败：$message，当前显示上次加载的数据');
    } else {
      debugPrint('[space] 加载失败：$message');
    }
  }

  Future<void> changeDate(DateTime date) async {
    _selectedDate = date;
    _rooms = const <SpaceRoom>[];
    _roomsDate = null;
    _notify();
    if (_api == null) return initAndLoad();
    await loadRooms(date);
  }

  Future<void> loadRooms(DateTime date) async {
    final requestId = _roomsGuard.begin();
    _loading = true;
    _roomsError = null;
    _notify();

    final api = _api;
    if (api == null) {
      _rooms = const <SpaceRoom>[];
      _roomsDate = null;
      _roomsError = AuthGate.jwgl.expiredMessage;
      _loading = false;
      _notify();
      return;
    }

    try {
      final rooms = await api.fetchRooms(date: DateFmt.ymd(date));
      if (_disposed || !_roomsGuard.isCurrent(requestId)) return;
      _rooms = rooms;
      _roomsDate = date;
    } catch (e) {
      if (_disposed || !_roomsGuard.isCurrent(requestId)) return;
      final message = _message(e, '获取空间预约数据失败，请使用校园网访问');
      final sameDateWithData =
          _roomsDate != null &&
          _isSameDay(_roomsDate!, date) &&
          _rooms.isNotEmpty;
      if (sameDateWithData) {
        _roomsError = message;
        onToast?.call('刷新失败：$message，当前显示上次加载的数据');
      } else {
        // 切日期失败时不能保留上一天的列表，否则变成「新日期 + 旧房间」
        _rooms = const <SpaceRoom>[];
        _roomsDate = null;
        _roomsError = message;
      }
    } finally {
      if (!_disposed && _roomsGuard.isCurrent(requestId)) {
        _loading = false;
        _notify();
      }
    }
  }

  Future<void> loadCurrentReservations() async {
    final api = _api;
    if (api == null) return;
    final requestId = _currentGuard.begin();
    _currentLoading = true;
    _reservationsError = null;
    _notify();
    try {
      final items = await api.fetchCurrentReservations();
      if (_disposed || !_currentGuard.isCurrent(requestId)) return;
      _currentReservations = items;
    } catch (e) {
      if (_disposed || !_currentGuard.isCurrent(requestId)) return;
      _reservationsError = _message(e, '当前预约加载失败，请使用校园网访问');
    } finally {
      if (!_disposed && _currentGuard.isCurrent(requestId)) {
        _currentLoading = false;
        _notify();
      }
    }
  }

  Future<void> loadHistory({bool reset = false}) async {
    final api = _api;
    if (api == null) return;
    if (!reset && _historyLoading) return;
    final requestId = _historyGuard.begin();
    final page = reset ? 1 : _historyPage + 1;
    _historyLoading = true;
    _historyError = null;
    _notify();
    try {
      final result = await api.fetchReservationHistory(page: page);
      if (_disposed || !_historyGuard.isCurrent(requestId)) return;
      final unique = <String, SpaceReservation>{
        if (!reset)
          for (final item in _historyReservations) item.id: item,
        for (final item in result.items) item.id: item,
      };
      _historyReservations = unique.values.toList();
      _historyPage = result.page;
      _hasMoreHistory = result.hasMore;
      _historyResetFailed = false;
    } catch (e) {
      if (_disposed || !_historyGuard.isCurrent(requestId)) return;
      _historyError = _message(e, '历史预约加载失败，请使用校园网访问');
      _historyResetFailed = reset;
    } finally {
      if (!_disposed && _historyGuard.isCurrent(requestId)) {
        _historyLoading = false;
        _notify();
      }
    }
  }

  void maybeLoadMoreHistory() {
    if (!_hasMoreHistory || _historyLoading || _historyError != null) return;
    if (_api == null) return;
    if (reservations.isEmpty && _historyReservations.isEmpty) return;
    loadHistory();
  }

  Future<void> performReservationAction({
    required Future<bool> Function(SpaceBookingApi api) action,
    required String successMessage,
    required String failureMessage,
  }) async {
    final api = _api;
    if (api == null || _actionInFlight) return;
    _actionInFlight = true;
    try {
      final ok = await action(api);
      if (_disposed) return;
      if (ok) {
        onToast?.call(successMessage);
        await initAndLoad();
      } else {
        onToast?.call(failureMessage);
      }
    } finally {
      _actionInFlight = false;
    }
  }

  Future<void> invalidateTokenAndReload() async {
    _api?.invalidateToken();
    await initAndLoad();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _initGuard.invalidate();
    _roomsGuard.invalidate();
    _currentGuard.invalidate();
    _historyGuard.invalidate();
    super.dispose();
  }
}
