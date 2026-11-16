import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/jwc/space_booking_api.dart';
import 'package:project_usst/data/jwc/space_filters.dart';

SpaceRoom _room({
  String id = 'r',
  String name = '研讨间 101',
  String roomType = '',
  int minNum = 1,
  int maxNum = 4,
  String buildingName = '湛恩图书馆',
  int status = 0,
}) {
  return SpaceRoom(
    id: id,
    name: name,
    floor: '1F',
    roomType: roomType,
    minNum: minNum,
    maxNum: maxNum,
    devices: '',
    status: status,
    buildingName: buildingName,
  );
}

SpaceReservation _res({
  required String id,
  required String date,
  required String beginTime,
  required int status,
}) {
  return SpaceReservation(
    id: id,
    roomName: '研讨间 101',
    date: date,
    beginTime: beginTime,
    endTime: '10:00',
    status: status,
    statusDesc: switch (status) {
      0 => '待使用',
      1 => '使用中',
      2 => '已完成',
      _ => '已取消',
    },
    isLeader: true,
    qrCode: '',
  );
}

void main() {
  group('容量分档互斥', () {
    test('单人：maxNum 为 1、名字带静音舱、类型带单人', () {
      expect(SpaceRoomFilters.capacityBucket(_room(maxNum: 1)), '单人间');
      expect(SpaceRoomFilters.capacityBucket(_room(name: '静音舱 A')), '单人间');
      expect(SpaceRoomFilters.capacityBucket(_room(roomType: '单人卡座')), '单人间');
    });

    test('3~6 人按 maxNum>=5 判定，其余归 1~4 人', () {
      expect(SpaceRoomFilters.capacityBucket(_room(maxNum: 5)), '3~6人');
      expect(SpaceRoomFilters.capacityBucket(_room(maxNum: 6)), '3~6人');
      expect(SpaceRoomFilters.capacityBucket(_room(maxNum: 4)), '1~4人');
      expect(SpaceRoomFilters.capacityBucket(_room(maxNum: 2)), '1~4人');
    });

    test('同一间房只会落进一个档位（6 人间不再同时出现在两个筛选里）', () {
      final six = _room(maxNum: 6);
      final hits = SpaceRoomFilters.capacityOptions
          .where((c) => c != SpaceRoomFilters.allCapacities)
          .where((c) => SpaceRoomFilters.capacityBucket(six) == c)
          .toList();
      expect(hits, hasLength(1));
      expect(hits.single, '3~6人');
    });
  });

  group('场馆匹配', () {
    test('三个"全部"哨兵值都放行', () {
      final room = _room(buildingName: '湛恩图书馆');
      for (final all in <String>['全部场馆', '全部房间', '全部']) {
        expect(SpaceRoomFilters.matchesBuilding(room, all), isTrue);
      }
    });

    test('短名 / 全名包含 / 房间名包含 任一命中即可', () {
      final room = _room(name: '湛恩 302 研讨间', buildingName: '湛恩图书馆');
      expect(room.shortBuildingName.isNotEmpty, isTrue);
      expect(
        SpaceRoomFilters.matchesBuilding(room, room.shortBuildingName),
        isTrue,
      );
      expect(SpaceRoomFilters.matchesBuilding(room, '湛恩'), isTrue);
      expect(SpaceRoomFilters.matchesBuilding(room, '复兴'), isFalse);
    });
  });

  group('筛选与计数', () {
    final rooms = <SpaceRoom>[
      _room(id: 'a', name: '湛恩 101', maxNum: 4, buildingName: '湛恩图书馆'),
      _room(id: 'b', name: '湛恩 静音舱', maxNum: 1, buildingName: '湛恩图书馆'),
      _room(id: 'c', name: '334号 201', maxNum: 6, buildingName: '334号南校区'),
    ];

    test('apply 同时应用场馆与人数', () {
      final only334 = SpaceRoomFilters.apply(
        rooms,
        building: '334号',
        capacity: SpaceRoomFilters.allCapacities,
      );
      expect(only334.map((r) => r.id), <String>['c']);

      final onlySingle = SpaceRoomFilters.apply(
        rooms,
        building: SpaceRoomFilters.allBuildings,
        capacity: '单人间',
      );
      expect(onlySingle.map((r) => r.id), <String>['b']);
    });

    test('countForBuilding 叠加人数条件（数字必须和列表对得上）', () {
      expect(
        SpaceRoomFilters.countForBuilding(
          rooms,
          '湛恩',
          capacity: SpaceRoomFilters.allCapacities,
        ),
        2,
      );
      expect(
        SpaceRoomFilters.countForBuilding(rooms, '湛恩', capacity: '单人间'),
        1,
        reason: '选了单人间后，湛恩 chip 上的间数要跟着变',
      );
    });

    test('countForCapacity 叠加场馆条件', () {
      expect(
        SpaceRoomFilters.countForCapacity(
          rooms,
          '3~6人',
          building: SpaceRoomFilters.allBuildings,
        ),
        1,
      );
      expect(
        SpaceRoomFilters.countForCapacity(rooms, '3~6人', building: '湛恩'),
        0,
      );
    });

    test('availableBuildings 按固定顺序、去重、排除「其他」', () {
      final withOther = <SpaceRoom>[
        ...rooms,
        _room(id: 'd', buildingName: '其他'),
      ];
      final list = SpaceRoomFilters.availableBuildings(withOther);
      expect(list.first, SpaceRoomFilters.allBuildings);
      expect(list, containsAll(<String>['湛恩', '334号']));
      expect(list.where((b) => b == '湛恩'), hasLength(1));
      expect(list, isNot(contains('其他')));
      // 顺序：'湛恩' 在 '334号' 之前（按学校的固定顺序）
      expect(list.indexOf('湛恩'), lessThan(list.indexOf('334号')));
    });
  });

  group('文案映射', () {
    test('capacityLabel 给人数档位加空格', () {
      expect(SpaceRoomFilters.capacityLabel('全部'), '人数');
      expect(SpaceRoomFilters.capacityLabel('1~4人'), '1~4 人');
      expect(SpaceRoomFilters.capacityLabel('3~6人'), '3~6 人');
      expect(SpaceRoomFilters.capacityLabel('单人间'), '单人间');
      expect(SpaceRoomFilters.capacityLabel('未知档位'), '未知档位');
    });

    test('buildingShortName 只给三个校区补全名', () {
      expect(SpaceRoomFilters.buildingShortName('334号'), '334号南校区');
      expect(SpaceRoomFilters.buildingShortName('复兴'), '复兴路校区');
      expect(SpaceRoomFilters.buildingShortName('1100号'), '1100号校区');
      expect(SpaceRoomFilters.buildingShortName('湛恩'), '湛恩');
    });
  });

  group('预约列表', () {
    test('merged 按 id 去重，当前预约优先', () {
      final current = <SpaceReservation>[
        _res(id: '1', date: '2026-11-16', beginTime: '08:00', status: 1),
      ];
      final history = <SpaceReservation>[
        _res(id: '1', date: '2026-11-10', beginTime: '08:00', status: 2),
        _res(id: '2', date: '2026-11-15', beginTime: '09:00', status: 2),
      ];
      final merged = SpaceReservationFilters.merged(current, history);
      expect(merged, hasLength(2));
      expect(
        merged.firstWhere((r) => r.id == '1').date,
        '2026-11-16',
        reason: '同一个 id 保留当前预约那一份',
      );
    });

    test('sorted：使用中最前，待使用按时间正序，历史按时间倒序', () {
      final list = <SpaceReservation>[
        _res(id: 'done-old', date: '2026-11-10', beginTime: '08:00', status: 2),
        _res(id: 'up-late', date: '2026-11-18', beginTime: '14:00', status: 0),
        _res(id: 'now', date: '2026-11-16', beginTime: '10:00', status: 1),
        _res(id: 'up-early', date: '2026-11-17', beginTime: '08:00', status: 0),
        _res(id: 'done-new', date: '2026-11-15', beginTime: '08:00', status: 2),
      ];
      final sorted = SpaceReservationFilters.sorted(list);
      expect(sorted.map((r) => r.id).toList(), <String>[
        'now',
        'up-early',
        'up-late',
        'done-new',
        'done-old',
      ]);
    });

    test('apply 三档 + 计数', () {
      final list = SpaceReservationFilters.sorted(<SpaceReservation>[
        _res(id: 'a', date: '2026-11-16', beginTime: '10:00', status: 1),
        _res(id: 'b', date: '2026-11-17', beginTime: '08:00', status: 0),
        _res(id: 'c', date: '2026-11-10', beginTime: '08:00', status: 2),
        _res(id: 'd', date: '2026-11-11', beginTime: '08:00', status: 3),
      ]);

      expect(
        SpaceReservationFilters.apply(
          list,
          SpaceReservationFilters.all,
        ).map((r) => r.id),
        // 历史段按日期倒序：11-11（已取消）在 11-10（已完成）之前
        <String>['a', 'b', 'd', 'c'],
      );
      expect(
        SpaceReservationFilters.apply(
          list,
          SpaceReservationFilters.active,
        ).map((r) => r.id),
        <String>['a', 'b'],
      );
      expect(
        SpaceReservationFilters.apply(
          list,
          SpaceReservationFilters.past,
        ).map((r) => r.id),
        <String>['d', 'c'],
      );

      expect(SpaceReservationFilters.activeCount(list), 2);
      expect(SpaceReservationFilters.pastCount(list), 2);
    });
  });
}
