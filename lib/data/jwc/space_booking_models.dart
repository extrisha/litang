import '../app_exception.dart';
import 'space_booking_rules.dart';

/// 空间预约接口失败。
///
/// 继承 [AppException]：`authRelated` 为 true 时归一成 [AppFailure.auth]，
/// 页面既可以写 `catch (AppException e) => e.message`，也保留原来的
/// `authRelated` 判断。
class SpaceBookingException extends AppException {
  SpaceBookingException(
    String message, {
    bool authRelated = false,
    AppFailure? failure,
    Object? cause,
  }) : authRelated = authRelated || failure == AppFailure.auth,
       super(
         failure ?? (authRelated ? AppFailure.auth : AppFailure.server),
         message,
         cause,
       );

  /// 是否属于「登录态失效」这类问题（与 `failure == AppFailure.auth` 等价，
  /// 保留是为了不改已有调用点）。
  final bool authRelated;
}

/// 图书馆研修间/研讨室模型
class SpaceRoom {
  const SpaceRoom({
    required this.id,
    required this.name,
    required this.floor,
    required this.roomType,
    required this.minNum,
    required this.maxNum,
    required this.devices,
    required this.status, // 0: 正常, 1: 禁用, 2: 维护中
    this.buildingName = '',
    this.spaceTime = 0,
    this.allTime = 0,
    this.openStartTime = '08:00',
    this.openEndTime = '21:00',
    this.reservationMinTime = 60,
    this.reservationMaxTime = 240,
    this.minSignTime = 20,
    this.maxSignTime = 20,
    this.leaveMaxTime = 30,
    this.verify = 0,
    this.label = '',
    this.remark = '',
  });

  final String id;
  final String name;
  final String floor;
  final String roomType;
  final int minNum;
  final int maxNum;
  final String devices;
  final int status; // 0: 正常, 1: 禁用, 2: 维护中
  final String buildingName; // 建筑/馆舍名称，如 "湛恩图书馆"
  final int spaceTime; // 剩余空闲时间（分钟）
  final int allTime; // 1: 全天可用
  final String openStartTime; // 开放开始时间
  final String openEndTime; // 开放结束时间
  final int reservationMinTime; // 最短预约分钟数
  final int reservationMaxTime; // 最长预约分钟数
  final int minSignTime; // 签到前缓冲分钟
  final int maxSignTime; // 签到后缓冲分钟
  final int leaveMaxTime; // 暂离最大分钟
  final int verify; // 1: 需审核, 0: 免审
  final String label; // 提示标签（如面试须上传凭证）
  final String remark;

  String get shortBuildingName {
    if (buildingName.contains('湛恩') || name.contains('湛恩')) return '湛恩';
    if (buildingName.contains('南校区') ||
        buildingName.contains('334') ||
        name.contains('334')) {
      return '334号';
    }
    if (buildingName.contains('复兴') || name.contains('复兴')) return '复兴';
    if (buildingName.contains('1100') || name.contains('1100')) return '1100号';
    if (buildingName.isNotEmpty) return buildingName;
    return '其他';
  }

  /// 真实可约状态判断（对接系统前端逻辑）：
  /// status 为 0 且存在空闲时间（或全天可用）
  bool get isAvailable => status == 0 && (spaceTime > 0 || allTime == 1);

  String get statusDesc {
    if (status == 1) return '已禁用';
    if (status == 2) return '维护中';
    if (spaceTime == 0 && allTime != 1) return '当天已约满';
    return '可预约';
  }

  String get capacityDesc {
    if (minNum > 0 && maxNum >= minNum) {
      return '$minNum - $maxNum 人';
    }
    if (maxNum > 0) return '最多 $maxNum 人';
    return '多功能研讨空间';
  }

  String get locationDesc {
    final b = buildingName.isNotEmpty ? buildingName : shortBuildingName;
    if (floor.isNotEmpty && !b.contains(floor)) {
      return '$b · $floor';
    }
    return b;
  }

  String get freeTimeDesc {
    if (allTime == 1) return '全天可约';
    if (spaceTime <= 0) return '暂无空闲';
    if (spaceTime >= 120) {
      final hours = (spaceTime / 60).toStringAsFixed(
        spaceTime % 60 == 0 ? 0 : 1,
      );
      return '余约 $hours 小时';
    }
    return '剩余 $spaceTime 分钟';
  }

  List<String> get deviceList {
    if (devices.isEmpty) return const <String>[];
    return devices
        .split(RegExp(r'[,，、;；\s]+'))
        .where((s) => s.trim().isNotEmpty)
        .toList();
  }
}

/// 空间预约时段切片模型
class SpaceTimeSlice {
  const SpaceTimeSlice({
    required this.startTime,
    required this.endTime,
    required this.isOccupied,
  });

  final String startTime;
  final String endTime;
  final bool isOccupied; // 是否已被占用
}

/// 已被占用的预约时段信息
class SpaceBookedSegment {
  const SpaceBookedSegment({
    required this.startTime,
    required this.endTime,
    required this.statusDesc,
  });

  final String startTime;
  final String endTime;
  final String statusDesc;

  String get timeRange => '$startTime - $endTime';
}

/// 房间详细信息模型（含当天时段切片与预约占用）
class SpaceRoomDetail {
  SpaceRoomDetail({
    required this.room,
    required this.timeSlices,
    required this.existingReservations,
    this.bookedSegments = const <SpaceBookedSegment>[],
  }) : hourSlots = _buildHourSlots(room, timeSlices, bookedSegments);

  final SpaceRoom room;
  final List<SpaceTimeSlice> timeSlices;
  final List<Map<String, dynamic>> existingReservations;
  final List<SpaceBookedSegment> bookedSegments;

  /// 全天按 1 小时整点聚合后的时段列表。
  ///
  /// 在构造时算一次并缓存：原先是重算 getter，而两个页面都在
  /// `GridView.itemBuilder` 里访问它，等于每个格子都重算一遍整表。
  final List<SpaceHourSlot> hourSlots;

  static List<SpaceHourSlot> _buildHourSlots(
    SpaceRoom room,
    List<SpaceTimeSlice> timeSlices,
    List<SpaceBookedSegment> bookedSegments,
  ) {
    final slots = <SpaceHourSlot>[];
    final openStartParts = room.openStartTime.split(':');
    final openEndParts = room.openEndTime.split(':');
    final startH = int.tryParse(openStartParts.first) ?? 8;
    final endH = int.tryParse(openEndParts.first) ?? 21;

    for (var h = startH; h < endH; h++) {
      final sHour = '${h.toString().padLeft(2, '0')}:00';
      final eHour = '${(h + 1).toString().padLeft(2, '0')}:00';

      bool occupied = false;
      String desc = '';

      for (final b in bookedSegments) {
        if (sHour.compareTo(b.endTime) < 0 &&
            eHour.compareTo(b.startTime) > 0) {
          occupied = true;
          desc = b.statusDesc;
          break;
        }
      }

      if (!occupied && timeSlices.isNotEmpty) {
        for (final slice in timeSlices) {
          if (slice.isOccupied &&
              sHour.compareTo(slice.endTime) < 0 &&
              eHour.compareTo(slice.startTime) > 0) {
            occupied = true;
            desc = '已被约';
            break;
          }
        }
      }

      slots.add(
        SpaceHourSlot(
          startHour: sHour,
          endHour: eHour,
          isOccupied: occupied,
          occupantDesc: desc,
        ),
      );
    }

    return slots;
  }
}

/// 1 小时整点颗粒度时段模型
class SpaceHourSlot {
  const SpaceHourSlot({
    required this.startHour,
    required this.endHour,
    required this.isOccupied,
    this.occupantDesc = '',
  });

  final String startHour; // 如 "08:00"
  final String endHour; // 如 "09:00"
  final bool isOccupied;
  final String occupantDesc;

  String get timeRange => '$startHour - $endHour';

  /// 判断该时段对于指定日期是否已经过期
  bool isPastFor(DateTime date) {
    final startH = int.tryParse(startHour.split(':').first) ?? 0;
    return SpaceBookingRules.isPastHour(startH, date, DateTime.now());
  }
}

/// 用户在空间预约系统中的账户与信用档案
class SpaceUserProfile {
  const SpaceUserProfile({
    required this.userId,
    required this.realName,
    required this.departmentName,
    required this.totalScore,
    this.cardNumber = '',
    this.mobile = '',
    this.faceUrl = '',
  });

  final String userId;
  final String realName;
  final String departmentName;
  final int totalScore; // 信用积分，满分 10
  final String cardNumber;
  final String mobile;
  final String faceUrl;
}

/// 空间预约用途类型模型（字典）
class SpacePurpose {
  const SpacePurpose({
    required this.id,
    required this.label,
    required this.minNum,
    required this.maxTime,
    required this.verify,
    required this.remark,
  });

  final int id;
  final String label; // 研讨交流, 面试, 单人研习
  final int minNum; // 最少人数
  final int maxTime; // 最长时长（分钟）
  final int verify; // 0: 免审, 1: 须审核
  final String remark;
}

/// 预约操作结果
class ReservationResult {
  const ReservationResult({
    required this.success,
    required this.message,
    this.reservationId,
    this.outcomeUnknown = false,
  });

  final bool success;
  final String message;
  final String? reservationId;

  /// 请求可能已送达，但服务端未确认；此时只能查询，不能盲目重发。
  final bool outcomeUnknown;
}

class SpaceReservationPage {
  const SpaceReservationPage({
    required this.items,
    required this.page,
    required this.hasMore,
  });

  final List<SpaceReservation> items;
  final int page;
  final bool hasMore;
}

/// 空间预约订单记录
class SpaceReservation {
  const SpaceReservation({
    required this.id,
    required this.roomName,
    required this.date,
    required this.beginTime,
    required this.endTime,
    required this.status,
    required this.statusDesc,
    required this.isLeader,
    required this.qrCode,
    this.roomId = '',
    this.minSignTime = '',
    this.maxSignTime = '',
    this.signInTime = '',
    this.signOutTime = '',
    this.remark = '',
    this.departmentName = '',
    this.mobile = '',
    this.dictId = 0,
    this.dictName = '',
  });

  final String id;
  final String roomName;
  final String date;
  final String beginTime;
  final String endTime;
  final int status; // 0: 待使用, 1: 使用中, 2: 已完成, 3: 已取消
  final String statusDesc;
  final bool isLeader;
  final String qrCode;
  final String roomId;
  final String minSignTime;
  final String maxSignTime;
  final String signInTime;
  final String signOutTime;
  final String remark;
  final String departmentName;
  final String mobile;
  final int dictId;
  final String dictName;

  String get timeRange => '$beginTime - $endTime';
  bool get canCancel => status == 0 && isLeader;
  bool get isInProgress => status == 1; // 使用中
  bool get isUpcoming => status == 0; // 待使用
  bool get isFinished => status == 2; // 已完成
  bool get isCancelled => status == 3; // 已取消
  bool get canSignOut => status == 1; // 使用中可手动签退
  bool get canAfk => status == 1; // 使用中可暂离
}
