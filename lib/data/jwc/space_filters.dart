import 'space_booking_api.dart';

/// 研讨间列表的**纯筛选逻辑**。
///
/// 这些判定原来写在 `space_booking_page` 的 `_SpaceBookingPageState` 里当私有
/// 方法——要测"6 人间会不会同时出现在两个档位里"得先构造整个 State（1800 行的
/// 页面、还有登录态和 API）。它们不碰 `context`、不改状态，属于"数据怎么筛"，
/// 所以挪到 data 层；页面只负责把结果画出来。
class SpaceRoomFilters {
  SpaceRoomFilters._();

  /// 「不限场馆」的哨兵值（chip 与下拉共用）
  static const String allBuildings = '全部场馆';

  /// 「不限人数」的哨兵值
  static const String allCapacities = '全部';

  /// 人数档位。chip 与下拉面板都从这里取，别再各写一份字面量列表。
  static const List<String> capacityOptions = <String>[
    allCapacities,
    '单人间',
    '1~4人',
    '3~6人',
  ];

  /// 场馆的展示顺序：先按学校的固定顺序，再补接口里多出来的楼。
  static const List<String> buildingOrder = <String>[
    allBuildings,
    '湛恩',
    '334号',
    '复兴',
    '1100号',
  ];

  /// 容量分档（互斥，以 `maxNum` 为准）。
  ///
  /// 原来的三个分支互相重叠：6 人间同时满足「1~4人」的 `minNum <= 2 &&
  /// maxNum <= 6` 与「3~6人」的 `maxNum >= 5 && minNum <= 6`，同一间房会同时
  /// 出现在两个筛选结果里。改成单一分档后，chip 上的间数和列表才对得上。
  static String capacityBucket(SpaceRoom r) {
    final isSingle =
        r.maxNum == 1 || r.name.contains('静音舱') || r.roomType.contains('单人');
    if (isSingle) return '单人间';
    if (r.maxNum >= 5) return '3~6人';
    return '1~4人';
  }

  static bool matchesBuilding(SpaceRoom r, String building) {
    if (building == allBuildings || building == '全部房间' || building == '全部') {
      return true;
    }
    return r.shortBuildingName == building ||
        r.buildingName.contains(building) ||
        r.name.contains(building);
  }

  /// 同时应用「场馆 + 人数」两个条件。
  static List<SpaceRoom> apply(
    List<SpaceRoom> rooms, {
    required String building,
    required String capacity,
  }) {
    return rooms
        .where(
          (r) =>
              matchesBuilding(r, building) &&
              (capacity == allCapacities || capacityBucket(r) == capacity),
        )
        .toList();
  }

  /// 下拉里能选的场馆（按 [buildingOrder] 排，再补多出来的）。
  static List<String> availableBuildings(List<SpaceRoom> rooms) {
    final present = <String>{allBuildings};
    for (final r in rooms) {
      if (r.shortBuildingName != '其他') present.add(r.shortBuildingName);
    }
    final result = <String>[];
    for (final b in buildingOrder) {
      if (present.contains(b)) result.add(b);
    }
    for (final b in present) {
      if (!result.contains(b)) result.add(b);
    }
    return result;
  }

  /// 某个场馆下有几间（**同时应用人数筛选**）。
  ///
  /// 不叠加人数就会出现：选了「1~4人」后 chip 写着「全部场馆 · 37 间」，
  /// 下面却只列出十几间。
  static int countForBuilding(
    List<SpaceRoom> rooms,
    String building, {
    required String capacity,
  }) {
    return rooms
        .where(
          (r) =>
              matchesBuilding(r, building) &&
              (capacity == allCapacities || capacityBucket(r) == capacity),
        )
        .length;
  }

  /// 某个人数档位下有几间（**同时应用场馆筛选**），理由同上。
  static int countForCapacity(
    List<SpaceRoom> rooms,
    String capacity, {
    required String building,
  }) {
    return rooms
        .where(
          (r) =>
              matchesBuilding(r, building) &&
              (capacity == allCapacities || capacityBucket(r) == capacity),
        )
        .length;
  }

  /// 人数 chip 上的短文案（「1~4人」→「1~4 人」，加一个空格更透气）
  static String capacityLabel(String value) => switch (value) {
    allCapacities => '人数',
    '单人间' => '单人间',
    '1~4人' => '1~4 人',
    '3~6人' => '3~6 人',
    _ => value,
  };

  /// 场馆短名（下拉 chip 一行放得下；面板里仍给全称 + 间数）
  static String buildingShortName(String building) => switch (building) {
    '334号' => '334号南校区',
    '复兴' => '复兴路校区',
    '1100号' => '1100号校区',
    _ => building,
  };
}

/// 预约列表的**纯筛选/排序逻辑**（同样不碰 UI）。
class SpaceReservationFilters {
  SpaceReservationFilters._();

  /// 「全部 / 进行中 / 已结束」三个子标签的取值
  static const int all = 0;
  static const int active = 1;
  static const int past = 2;

  /// 当前预约 + 历史分页按 id 去重合并。
  static List<SpaceReservation> merged(
    List<SpaceReservation> current,
    List<SpaceReservation> history,
  ) {
    final unique = <String, SpaceReservation>{};
    for (final item in <SpaceReservation>[...current, ...history]) {
      unique.putIfAbsent(item.id, () => item);
    }
    return unique.values.toList();
  }

  /// 排序：使用中 → 待使用（时间正序）→ 已结束（时间倒序）。
  ///
  /// 服务端给的是「当前预约 + 历史分页」两段拼接，顺序并不稳定；不排序时刚
  /// 取消的旧预约可能排在最前，用户要翻半天才找到马上要用的那条。
  /// 日期/时间都是补零的 `YYYY-MM-DD`、`HH:mm`，字符串比较即时间顺序。
  static List<SpaceReservation> sorted(List<SpaceReservation> reservations) {
    int rank(SpaceReservation r) {
      if (r.isInProgress) return 0;
      if (r.isUpcoming) return 1;
      return 2;
    }

    final list = List<SpaceReservation>.of(reservations);
    list.sort((a, b) {
      final rankDiff = rank(a).compareTo(rank(b));
      if (rankDiff != 0) return rankDiff;
      final keyA = '${a.date} ${a.beginTime}';
      final keyB = '${b.date} ${b.beginTime}';
      // 进行中/待使用：越早越靠前；历史：越新越靠前
      return rank(a) == 2 ? keyB.compareTo(keyA) : keyA.compareTo(keyB);
    });
    return list;
  }

  /// 三个子标签的过滤。
  static List<SpaceReservation> apply(
    List<SpaceReservation> sortedReservations,
    int filterIndex,
  ) {
    if (filterIndex == active) {
      return sortedReservations
          .where((r) => r.isUpcoming || r.isInProgress)
          .toList();
    }
    if (filterIndex == past) {
      return sortedReservations
          .where((r) => r.isFinished || r.isCancelled)
          .toList();
    }
    return sortedReservations;
  }

  static int activeCount(List<SpaceReservation> reservations) =>
      reservations.where((r) => r.isUpcoming || r.isInProgress).length;

  static int pastCount(List<SpaceReservation> reservations) =>
      reservations.where((r) => r.isFinished || r.isCancelled).length;
}
