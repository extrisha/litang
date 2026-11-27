import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import 'classroom_data.dart';

/// 单个教室在某节次下的空闲与占用详情
class ClassroomInfo {
  const ClassroomInfo({
    required this.name,
    required this.building,
    required bool? isFree,
    this.occupiedCourse = '',
    this.occupiedTeacher = '',
    this.timeRange = '',
    this.occupiedCount = 1,
    this.occupiedSearchText = '',
  }) : available = isFree;

  final String name;
  final String building;
  final bool? available;
  bool get isFree => available == true;
  bool get isKnown => available != null;
  final String occupiedCourse;
  final String occupiedTeacher;
  final String timeRange;

  /// 当日/当前筛选区间内累计占用课次数（> 1 时卡片提示「共 N 节有课 · 首节 …」）
  final int occupiedCount;

  /// 全部占用课程/教师拼接文本，便于关键字搜到非首节占课
  final String occupiedSearchText;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'name': name,
    'building': building,
    'isFree': available,
    'occupiedCourse': occupiedCourse,
    'occupiedTeacher': occupiedTeacher,
    'timeRange': timeRange,
    if (occupiedCount > 1) 'occupiedCount': occupiedCount,
  };

  static int _asInt(Object? value, int fallback) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  static ClassroomInfo fromJson(Map<String, dynamic> json) => ClassroomInfo(
    name: json['name']?.toString() ?? '',
    building: json['building']?.toString() ?? '',
    isFree: json['isFree'] is bool ? json['isFree'] as bool : null,
    occupiedCourse: json['occupiedCourse']?.toString() ?? '',
    occupiedTeacher: json['occupiedTeacher']?.toString() ?? '',
    timeRange: json['timeRange']?.toString() ?? '',
    occupiedCount: _asInt(json['occupiedCount'], 1),
  );
}

/// 排课数据项（来自 lapp.usst.edu.cn 全校课表大数据库）
class LappScheduleItem {
  const LappScheduleItem({
    required this.id,
    required this.courseName,
    required this.teacherName,
    required this.dayOfWeek,
    required this.startPeriod,
    required this.periodLength,
    required this.classroom,
    required this.startWeek,
    required this.endWeek,
    required this.weeksText,
    required this.startTime,
    required this.endTime,
    this.courseCode = '',
    this.className = '',
    this.classCode = '',
    this.teacherCode = '',
    this.teacherTitle = '',
    this.college = '',
    this.credit = '',
    this.hours = '',
    this.courseType = '',
    this.classroomCode = '',
    this.academicYear = '',
    this.semester = '',
  });

  final String id;
  final String courseName;
  final String teacherName;
  final int dayOfWeek; // 1-7 (周一到周日)
  final int startPeriod; // 1..13
  final int periodLength; // 持续节数
  final String classroom;
  final int startWeek;
  final int endWeek;
  final String weeksText;
  final String startTime;
  final String endTime;
  final String courseCode;
  final String className;
  final String classCode;
  final String teacherCode;
  final String teacherTitle;
  final String college;
  final String credit;
  final String hours;
  final String courseType;
  final String classroomCode;
  final String academicYear;
  final String semester;

  /// 判断某门课程在目标教学周是否处于开课状态
  bool isActiveInWeek(int targetWeek) {
    if (targetWeek <= 0) return true;
    if (weeksText.isNotEmpty) {
      final parts = weeksText.split(',');
      final nums = <int>[];
      for (final p in parts) {
        final v = int.tryParse(p.trim());
        if (v != null) nums.add(v);
      }
      if (nums.isNotEmpty) {
        return nums.contains(targetWeek);
      }
    }
    if (startWeek >= 1 && startWeek <= 30 && endWeek >= startWeek) {
      return targetWeek >= startWeek && targetWeek <= endWeek;
    }
    return false;
  }

  /// 判断课程是否与指定查询节次发生重叠冲突
  bool matchesSection(int start, int end) {
    final cStart = startPeriod;
    final cEnd = periodLength > 0
        ? startPeriod + periodLength - 1
        : startPeriod;
    return (start <= cEnd) && (cStart <= end);
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'kcmc': courseName,
    if (teacherName.isNotEmpty) 'lsmc': teacherName,
    'zj': dayOfWeek,
    'jc': startPeriod,
    'jccd': periodLength,
    if (classroom.isNotEmpty) 'jsdd': classroom,
    'qsz': startWeek,
    'jsz': endWeek,
    if (weeksText.isNotEmpty) 'zc': weeksText,
    if (startTime.isNotEmpty) 'bt': startTime,
    if (endTime.isNotEmpty) 'et': endTime,
    if (courseCode.isNotEmpty) 'kcdm': courseCode,
    if (className.isNotEmpty) 'bjmc': className,
    if (classCode.isNotEmpty) 'bjdm': classCode,
    if (teacherCode.isNotEmpty) 'lsgh': teacherCode,
    if (teacherTitle.isNotEmpty) 'lszc': teacherTitle,
    if (college.isNotEmpty) 'xy': college,
    if (credit.isNotEmpty) 'xf': credit,
    if (hours.isNotEmpty) 'xs': hours,
    if (courseType.isNotEmpty) 'kclx': courseType,
    if (classroomCode.isNotEmpty) 'jsbh': classroomCode,
    if (academicYear.isNotEmpty) 'xn': academicYear,
    if (semester.isNotEmpty) 'xq': semester,
  };

  factory LappScheduleItem.fromJson(Map<String, dynamic> m) => LappScheduleItem(
    id: (m['id'] ?? '').toString(),
    courseName: (m['kcmc'] ?? '').toString().trim(),
    teacherName: (m['lsmc'] ?? '').toString().trim(),
    dayOfWeek: _parseInt(m['zj'], 1),
    startPeriod: _parseInt(m['jc'], 1),
    periodLength: _parseInt(m['jccd'], 2),
    classroom: (m['jsdd'] ?? '').toString().trim(),
    startWeek: _parseInt(m['qsz'], 1),
    endWeek: _parseInt(m['jsz'], 18),
    weeksText: (m['zc'] ?? '').toString().trim(),
    startTime: (m['bt'] ?? m['classTimeBegin'] ?? '').toString().trim(),
    endTime: (m['et'] ?? m['classTimeEnd'] ?? '').toString().trim(),
    courseCode: (m['kcdm'] ?? '').toString().trim(),
    className: (m['bjmc'] ?? '').toString().trim(),
    classCode: (m['bjdm'] ?? '').toString().trim(),
    teacherCode: (m['lsgh'] ?? '').toString().trim(),
    teacherTitle: (m['lszc'] ?? '').toString().trim(),
    college: (m['xy'] ?? '').toString().trim(),
    credit: (m['xf'] ?? '').toString().trim(),
    hours: (m['xs'] ?? '').toString().trim(),
    courseType: (m['kclx'] ?? '').toString().trim(),
    classroomCode: (m['jsbh'] ?? '').toString().trim(),
    academicYear: (m['xn'] ?? '').toString().trim(),
    semester: (m['xq'] ?? '').toString().trim(),
  );
}

/// 排课时间地点段
class CourseTimeSlot {
  const CourseTimeSlot({
    required this.dayOfWeek,
    required this.startPeriod,
    required this.periodLength,
    required this.classroom,
    required this.classroomCode,
    required this.weeksText,
    required this.startWeek,
    required this.endWeek,
    required this.startTime,
    required this.endTime,
  });

  final int dayOfWeek; // 1-7
  final int startPeriod; // 1-13
  final int periodLength;
  final String classroom;
  final String classroomCode;
  final String weeksText;
  final int startWeek;
  final int endWeek;
  final String startTime;
  final String endTime;

  String get dayOfWeekName {
    switch (dayOfWeek) {
      case 1:
        return '周一';
      case 2:
        return '周二';
      case 3:
        return '周三';
      case 4:
        return '周四';
      case 5:
        return '周五';
      case 6:
        return '周六';
      case 7:
        return '周日';
      default:
        return '周$dayOfWeek';
    }
  }

  String get sectionDesc {
    if (periodLength > 1) {
      return '第$startPeriod-${startPeriod + periodLength - 1}节';
    }
    return '第$startPeriod节';
  }

  String get timeRangeDesc {
    if (startTime.isNotEmpty && endTime.isNotEmpty) {
      return '$startTime-$endTime';
    }
    return '';
  }

  /// 把服务端逗号乱序周次（如 `,10,11,3,4,`）整理成紧凑连续区间（如 `3-4, 10-11`）。
  String get formattedWeeks => formatWeeksText(weeksText, startWeek, endWeek);

  static String formatWeeksText(String raw, int startWeek, int endWeek) {
    final tokens = raw
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (tokens.isNotEmpty) {
      final nums = <int>{};
      var allInt = true;
      for (final t in tokens) {
        final v = int.tryParse(t);
        if (v == null) {
          allInt = false;
          break;
        }
        nums.add(v);
      }
      if (allInt && nums.isNotEmpty) {
        final sorted = nums.toList()..sort();
        final ranges = <String>[];
        var runStart = sorted.first;
        var prev = sorted.first;
        for (var i = 1; i < sorted.length; i++) {
          final cur = sorted[i];
          if (cur == prev + 1) {
            prev = cur;
          } else {
            ranges.add(runStart == prev ? '$runStart' : '$runStart-$prev');
            runStart = cur;
            prev = cur;
          }
        }
        ranges.add(runStart == prev ? '$runStart' : '$runStart-$prev');
        return ranges.join(', ');
      }
      return tokens.join(', ');
    }
    return '$startWeek-$endWeek';
  }

  bool isActiveInWeek(int week) {
    if (week <= 0) return true;
    if (weeksText.isNotEmpty) {
      final nums = <int>{};
      for (final p in weeksText.split(',')) {
        final v = int.tryParse(p.trim());
        if (v != null && v > 0) nums.add(v);
      }
      if (nums.isNotEmpty) return nums.contains(week);
    }
    if (startWeek >= 1 && endWeek >= startWeek) {
      return week >= startWeek && week <= endWeek;
    }
    return false;
  }
}

/// 全校课程实体（以班级 bjdm 或课程+教师为单位聚合）
class SchoolCourse {
  const SchoolCourse({
    required this.courseCode,
    required this.courseName,
    required this.className,
    required this.classCode,
    required this.teacherName,
    required this.teacherCode,
    required this.teacherTitle,
    required this.college,
    required this.credit,
    required this.hours,
    required this.courseType,
    required this.academicYear,
    required this.semester,
    required this.slots,
  });

  final String courseCode;
  final String courseName;
  final String className;
  final String classCode;
  final String teacherName;
  final String teacherCode;
  final String teacherTitle;
  final String college;
  final String credit;
  final String hours;
  final String courseType;
  final String academicYear;
  final String semester;
  final List<CourseTimeSlot> slots;

  /// 是否为研究生课程
  bool get isGraduate {
    final text = className.isNotEmpty ? className : classCode;
    return text.contains('-26271-') ||
        (text.endsWith('班') && !text.startsWith('(')) ||
        RegExp(r'^\d{6,10}-\d{4,6}-.+班$').hasMatch(text.trim());
  }

  /// 是否为本科生课程
  bool get isUndergraduate => !isGraduate;

  /// 格式化教师展示（含职称）
  String get teacherDisplay {
    if (teacherTitle.isNotEmpty && teacherTitle != '无') {
      return '$teacherName ($teacherTitle)';
    }
    return teacherName.isNotEmpty ? teacherName : '待定';
  }

  /// 格式化学分学时
  String get creditHoursDisplay {
    final parts = <String>[];
    if (credit.isNotEmpty) parts.add('$credit 学分');
    if (hours.isNotEmpty) parts.add('$hours 学时');
    return parts.join(' · ');
  }
}

/// 节次预设选项
class SectionOption {
  const SectionOption({
    required this.label,
    required this.queryJc,
    required this.range,
  });

  final String label;
  final String queryJc;
  final (int, int)? range;
}

const List<SectionOption> defaultSectionOptions = <SectionOption>[
  SectionOption(label: '1-2节 (08:00-09:25)', queryJc: '1-2', range: (1, 2)),
  SectionOption(label: '3-5节 (09:45-11:55)', queryJc: '3-5', range: (3, 5)),
  SectionOption(label: '6-7节 (13:00-14:25)', queryJc: '6-7', range: (6, 7)),
  SectionOption(label: '8-10节 (14:45-16:55)', queryJc: '8-10', range: (8, 10)),
  SectionOption(
    label: '11-13节 (18:00-20:15)',
    queryJc: '11-13',
    range: (11, 13),
  ),
  SectionOption(label: '全部节次', queryJc: '-1', range: null),
];

/// 一周七天（1 = 周一）。全校课表的星期筛选用它。
const List<({String name, int day})> kCourseDays = <({String name, int day})>[
  (name: '周一', day: 1),
  (name: '周二', day: 2),
  (name: '周三', day: 3),
  (name: '周四', day: 4),
  (name: '周五', day: 5),
  (name: '周六', day: 6),
  (name: '周日', day: 7),
];

int _parseInt(dynamic val, int fallback) {
  if (val == null) return fallback;
  if (val is num) return val.toInt();
  return int.tryParse(val.toString().trim()) ?? fallback;
}

/// 教室查询与全校课表 API（对接 lapp.usst.edu.cn 全校课表库）
class _SchedulePage {
  const _SchedulePage(this.items, this.total, this.pages, this.signature);
  final List<LappScheduleItem> items;
  final int? total;
  final int? pages;
  final String signature;
}

class ClassroomApi {
  ClassroomApi(this.client, {DateTime Function()? now})
    : now = now ?? DateTime.now;

  final DateTime Function() now;

  CasClient client;

  static const String _lappBase = 'https://lapp.usst.edu.cn';
  static const String _entryUrl =
      '$_lappBase/_web/_customizes/usst/schoolTimetable/mobile/permit/pc/pub/index.html';
  static const String _scheduleUrl =
      '$_lappBase/_web/_lightapp/schedule/mobile/school/queryClassSchedule.rst';

  /// 缓存排课数据，避免重复请求
  static const cacheTtl = Duration(minutes: 5);
  static final _caches =
      Expando<Map<String, ({List<LappScheduleItem> items, DateTime at})>>();
  static final _queries =
      Expando<Map<String, Future<List<LappScheduleItem>>>>();

  /// 预设学院列表
  static const List<String> defaultColleges = <String>[
    '光电信息与计算机工程学院',
    '能源与动力工程学院',
    '管理学院',
    '机械工程学院',
    '材料与化学学院',
    '环境与建筑学院',
    '健康科学与工程学院',
    '理学院',
    '外语学院',
    '马克思主义学院',
    '体育教学部',
    '中英国际学院',
    '中德国际学院',
    '卓越工程师学院',
    '创新创业学院',
  ];

  static bool _isEntryAuthenticated(Response<String> resp) {
    if (resp.statusCode != 200) return false;
    final host = resp.realUri.host.toLowerCase();
    final path = resp.realUri.path.toLowerCase();
    if (host.contains('ids6') ||
        path.contains('authserver') ||
        path.contains('cas/login')) {
      return false;
    }
    final body = resp.data ?? '';
    if (CasTokens.parse(body) != null ||
        body.contains('用户登录') ||
        body.contains('authserver/login')) {
      return false;
    }
    return true;
  }

  /// 确保获取到 lapp.usst.edu.cn 的已登录 SSO 会话
  Future<bool> ensureSession() async {
    const headers = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    };
    try {
      final resp = await client.getApi(Uri.parse(_entryUrl), headers: headers);
      if (_isEntryAuthenticated(resp)) return true;
      // 若使用全局教务会话且 CAS 已失效，尝试自动恢复后再探测一次
      if (identical(client, JwglAuth.instance.client)) {
        final recovered = await JwglAuth.instance.ensureSession();
        final active = JwglAuth.instance.client;
        if (recovered && active != null) {
          final retry = await active.getApi(
            Uri.parse(_entryUrl),
            headers: headers,
          );
          if (_isEntryAuthenticated(retry)) {
            client = active;
            return true;
          }
          return false;
        }
      }
      return false;
    } on AppException {
      rethrow;
    } catch (e) {
      final isServer =
          e is DioException &&
          e.type == DioExceptionType.badResponse &&
          (e.response?.statusCode ?? 0) >= 500;
      throw AppException(
        isServer ? AppFailure.server : AppFailure.network,
        isServer ? '教务服务暂时不可用，请稍后重试' : '教务连接失败，请检查网络',
        e,
      );
    }
  }

  /// 获取学院列表
  Future<List<String>> fetchColleges() async {
    try {
      await ensureSession();
      final uri = Uri.parse(
        '$_lappBase/_web/_lightapp/schedule/mobile/school/queryClassXy.rst',
      );
      final resp = await client.getApi(
        uri,
        headers: const <String, String>{
          'Referer': _entryUrl,
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      );
      if (resp.statusCode == 200 && resp.data != null) {
        final json = jsonDecode(resp.data!) as Map<String, dynamic>;
        final data = json['result']?['data'] as List<dynamic>?;
        if (data != null && data.isNotEmpty) {
          final list = <String>[];
          for (final item in data) {
            final xy =
                (item as Map<String, dynamic>)['xy']?.toString().trim() ?? '';
            if (xy.isNotEmpty && !list.contains(xy)) {
              list.add(xy);
            }
          }
          if (list.isNotEmpty) return list;
        }
      }
    } catch (e) {
      // 拉不到学院字典时退回内置默认值，但别完全无声：
      // 这里静默会掩盖「教务接口结构变了」——那才是真正要修的问题。
      debugPrint('[classroom] 学院字典拉取失败，使用默认值: $e');
    }
    return defaultColleges;
  }

  /// 获取全校排课项
  Future<List<LappScheduleItem>> fetchSchedule({
    String xn = '',
    String xq = '',
    int week = -1,
    int zj = -1,
    String jc = '-1',
    String kcmc = '',
    String kcdm = '',
    String lsmc = '',
    String college = '',
    int page = 0,
    int rows = 1000,
    bool forceRefresh = false,
  }) async {
    if (rows <= 0 || rows > 1000 || page < 0) throw ArgumentError('分页参数不合法');
    final cacheKey =
        '$xn|$xq|$week|$zj|$jc|$kcmc|$kcdm|$lsmc|$college|$page|$rows';
    final cache = _caches[client] ??= {};
    final pending = _queries[client] ??= {};
    final instant = now();
    cache.removeWhere((_, entry) => instant.difference(entry.at) >= cacheTtl);
    if (!forceRefresh && cache.containsKey(cacheKey)) {
      return cache[cacheKey]!.items;
    }
    if (pending[cacheKey] != null) return pending[cacheKey]!;
    late final Future<List<LappScheduleItem>> operation;
    operation =
        (() async {
          if (!await ensureSession()) {
            throw const AppException(AppFailure.auth, '教务登录已失效，请重新登录');
          }
          final combined = <LappScheduleItem>[];
          final seenPages = <String>{};
          final seenIds = <String>{};
          for (var offset = 0; offset < 30; offset++) {
            final result = await _fetchSchedulePage(
              xn: xn,
              xq: xq,
              week: week,
              zj: zj,
              jc: jc,
              kcmc: kcmc,
              kcdm: kcdm,
              lsmc: lsmc,
              college: college,
              // 服务端 `page` 参数实测为 SQL 行偏移量（OFFSET），而非页码
              page: page + offset * rows,
              rows: rows,
            );
            if (result.items.isNotEmpty && !seenPages.add(result.signature)) {
              throw const AppException(
                AppFailure.parse,
                '排课分页重复，无法确认教室空闲，请稍后重试',
              );
            }
            if (result.items.any(
              (item) => item.id.isNotEmpty && !seenIds.add(item.id),
            )) {
              throw const AppException(
                AppFailure.parse,
                '排课分页记录重叠，无法确认教室空闲，请刷新重试',
              );
            }
            combined.addAll(result.items);
            final expected = result.total == null ? null : result.total! - page;
            final done = expected != null
                ? combined.length >= expected
                : result.pages != null
                ? offset + 1 >= result.pages!
                : result.items.length < rows;
            if (done) {
              final items = List<LappScheduleItem>.unmodifiable(combined);
              cache.remove(cacheKey);
              while (cache.isNotEmpty &&
                  (cache.length >= 20 ||
                      cache.values.fold<int>(
                                0,
                                (sum, entry) => sum + entry.items.length,
                              ) +
                              items.length >
                          20000)) {
                cache.remove(cache.keys.first);
              }
              if (items.length <= 20000) {
                cache[cacheKey] = (items: items, at: now());
              }
              return items;
            }
            if (result.items.isEmpty) {
              throw const AppException(AppFailure.parse, '排课数据未完整取得，无法确认空闲状态');
            }
          }
          throw const AppException(AppFailure.parse, '排课结果过多，请缩小查询条件后重试');
        })().whenComplete(() {
          if (identical(pending[cacheKey], operation)) pending.remove(cacheKey);
        });
    pending[cacheKey] = operation;
    return operation;
  }

  Future<_SchedulePage> _fetchSchedulePage({
    String xn = '',
    String xq = '',
    int week = -1,
    int zj = -1,
    String jc = '-1',
    String kcmc = '',
    String kcdm = '',
    String lsmc = '',
    String college = '',
    int page = 0,
    int rows = 1000,
  }) async {
    final queryMap = <String, String>{
      'week': week.toString(),
      'zj': zj.toString(),
      'jc': jc,
      'page': page.toString(),
      'rows': rows.toString(),
    };
    if (xn.isNotEmpty) queryMap['xn'] = xn;
    if (xq.isNotEmpty) queryMap['xq'] = xq;
    if (kcmc.isNotEmpty) queryMap['kcmc'] = kcmc;
    if (kcdm.isNotEmpty) queryMap['kcdm'] = kcdm;
    if (lsmc.isNotEmpty) queryMap['lsmc'] = lsmc;
    if (college.isNotEmpty) queryMap['xy'] = college;

    final uri = Uri.parse(_scheduleUrl).replace(queryParameters: queryMap);

    final Response<dynamic> resp;
    try {
      resp = await client.getApi(
        uri,
        headers: const <String, String>{
          'Referer': _entryUrl,
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
        },
      );
    } catch (e) {
      final isServer =
          e is DioException &&
          e.type == DioExceptionType.badResponse &&
          (e.response?.statusCode ?? 0) >= 500;
      throw AppException(
        isServer ? AppFailure.server : AppFailure.network,
        isServer ? '排课服务暂时不可用，请稍后重试' : '排课数据拉取失败，请检查网络',
        e,
      );
    }

    final raw = resp.data ?? '';
    if (!raw.trim().startsWith('{')) {
      // 拿到 HTML（登录页）：不能当成「这一周没有课」
      throw const AppException(AppFailure.auth, '教务登录已失效，请在「我的」重新登录后重试');
    }

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(raw) as Map<String, dynamic>;
    } catch (e) {
      throw AppException(AppFailure.parse, '排课数据解析失败，请稍后重试', e);
    }

    if (json['resultCode'] != 0) {
      throw AppException(
        AppFailure.server,
        '排课数据拉取失败（resultCode=${json['resultCode']}）',
      );
    }

    final result = json['result'];
    if (result is! Map || result['data'] is! List) {
      throw const AppException(AppFailure.parse, '排课列表缺失，无法确认教室状态');
    }
    final data = result['data'] as List;
    final total = int.tryParse(
      '${result['total'] ?? result['records'] ?? result['totalCount'] ?? json['total'] ?? ''}',
    );
    final pages = int.tryParse(
      '${result['totalPages'] ?? result['pageCount'] ?? ''}',
    );

    final list = <LappScheduleItem>[];
    for (final item in data) {
      if (item is! Map) {
        throw const AppException(AppFailure.parse, '排课记录不完整，无法确认空闲状态');
      }
      final m = item.cast<String, dynamic>();
      list.add(
        LappScheduleItem(
          id: (m['id'] ?? '').toString(),
          courseName: (m['kcmc'] ?? '').toString().trim(),
          teacherName: (m['lsmc'] ?? '').toString().trim(),
          dayOfWeek: _parseInt(m['zj'], 1),
          startPeriod: _parseInt(m['jc'], 1),
          periodLength: _parseInt(m['jccd'], 2),
          classroom: (m['jsdd'] ?? '').toString().trim(),
          startWeek: _parseInt(m['qsz'], 1),
          endWeek: _parseInt(m['jsz'], 18),
          weeksText: (m['zc'] ?? '').toString().trim(),
          startTime: (m['classTimeBegin'] ?? '').toString().trim(),
          endTime: (m['classTimeEnd'] ?? '').toString().trim(),
          courseCode: (m['kcdm'] ?? '').toString().trim(),
          className: (m['bjmc'] ?? '').toString().trim(),
          classCode: (m['bjdm'] ?? '').toString().trim(),
          teacherCode: (m['lsgh'] ?? '').toString().trim(),
          teacherTitle: (m['lszc'] ?? '').toString().trim(),
          college: (m['xy'] ?? '').toString().trim(),
          credit: (m['xf'] ?? '').toString().trim(),
          hours: (m['xs'] ?? '').toString().trim(),
          courseType: (m['kclx'] ?? '').toString().trim(),
          classroomCode: (m['jsbh'] ?? '').toString().trim(),
          academicYear: (m['xn'] ?? '').toString().trim(),
          semester: (m['xq'] ?? '').toString().trim(),
        ),
      );
    }

    return _SchedulePage(list, total, pages, jsonEncode(data));
  }

  /// 查询全校课程（支持课程名、教师名、课程代码及学院筛选），聚合为 SchoolCourse
  Future<List<SchoolCourse>> queryCourses({
    String keyword = '',
    String college = '',
    int week = -1,
    int dayOfWeek = -1,
    String section = '-1',
    String xn = '',
    String xq = '',
    bool forceRefresh = false,
  }) async {
    final trimmedKeyword = keyword.trim();
    final tasks = <Future<List<LappScheduleItem>>>[];

    if (trimmedKeyword.isNotEmpty) {
      final isCode = RegExp(r'^\d{8}$').hasMatch(trimmedKeyword);
      if (isCode) {
        tasks.add(
          fetchSchedule(
            xn: xn,
            xq: xq,
            week: week,
            zj: dayOfWeek,
            jc: section,
            kcdm: trimmedKeyword,
            college: college,
            forceRefresh: forceRefresh,
          ),
        );
      } else {
        tasks.add(
          fetchSchedule(
            xn: xn,
            xq: xq,
            week: week,
            zj: dayOfWeek,
            jc: section,
            kcmc: trimmedKeyword,
            college: college,
            forceRefresh: forceRefresh,
          ),
        );
        tasks.add(
          fetchSchedule(
            xn: xn,
            xq: xq,
            week: week,
            zj: dayOfWeek,
            jc: section,
            lsmc: trimmedKeyword,
            college: college,
            forceRefresh: forceRefresh,
          ),
        );
      }
    } else {
      tasks.add(
        fetchSchedule(
          xn: xn,
          xq: xq,
          week: week,
          zj: dayOfWeek,
          jc: section,
          college: college,
          forceRefresh: forceRefresh,
        ),
      );
    }

    final results = await Future.wait(tasks);
    final seenIds = <String>{};
    final combined = <LappScheduleItem>[];
    for (final list in results) {
      for (final item in list) {
        if (seenIds.add(item.id)) {
          combined.add(item);
        }
      }
    }

    return groupIntoSchoolCourses(combined);
  }

  /// 将扁平的排课记录按教学班聚合为 SchoolCourse
  static List<SchoolCourse> groupIntoSchoolCourses(
    List<LappScheduleItem> items,
  ) {
    final map = <String, List<LappScheduleItem>>{};
    for (final item in items) {
      final key = item.classCode.isNotEmpty
          ? item.classCode
          : '${item.courseCode}_${item.teacherName}_${item.className}';
      map.putIfAbsent(key, () => <LappScheduleItem>[]).add(item);
    }

    final courses = <SchoolCourse>[];
    for (final entry in map.entries) {
      final group = entry.value;
      if (group.isEmpty) continue;
      final first = group.first;

      final slots = <CourseTimeSlot>[];
      final seenSlotKeys = <String>{};
      for (final item in group) {
        final slotKey =
            '${item.dayOfWeek}_${item.startPeriod}_${item.periodLength}_${item.classroom}_${item.weeksText}';
        if (seenSlotKeys.add(slotKey)) {
          slots.add(
            CourseTimeSlot(
              dayOfWeek: item.dayOfWeek,
              startPeriod: item.startPeriod,
              periodLength: item.periodLength,
              classroom: item.classroom,
              classroomCode: item.classroomCode,
              weeksText: item.weeksText,
              startWeek: item.startWeek,
              endWeek: item.endWeek,
              startTime: item.startTime,
              endTime: item.endTime,
            ),
          );
        }
      }

      slots.sort((a, b) {
        final cmpDay = a.dayOfWeek.compareTo(b.dayOfWeek);
        if (cmpDay != 0) return cmpDay;
        return a.startPeriod.compareTo(b.startPeriod);
      });

      courses.add(
        SchoolCourse(
          courseCode: first.courseCode,
          courseName: first.courseName,
          className: first.className,
          classCode: first.classCode,
          teacherName: first.teacherName,
          teacherCode: first.teacherCode,
          teacherTitle: first.teacherTitle,
          college: first.college,
          credit: first.credit,
          hours: first.hours,
          courseType: first.courseType,
          academicYear: first.academicYear,
          semester: first.semester,
          slots: slots,
        ),
      );
    }

    courses.sort((a, b) => a.courseName.compareTo(b.courseName));
    return courses;
  }

  /// 拉取整学期全校排课（3 路并发偏移分页，支持进度回调）。
  Future<List<LappScheduleItem>> fetchAllSchedule({
    String xn = '',
    String xq = '',
    void Function(int loaded, int total)? onProgress,
  }) async {
    if (!await ensureSession()) {
      throw const AppException(AppFailure.auth, '教务登录已失效，请重新登录');
    }
    const pageSize = 1000;
    const maxItems = 30000;
    const concurrency = 3;

    final combined = <LappScheduleItem>[];
    final seenPages = <String>{};
    final seenIds = <String>{};

    void appendPage(_SchedulePage page) {
      if (page.items.isNotEmpty && !seenPages.add(page.signature)) {
        throw const AppException(AppFailure.parse, '排课分页重复，无法确认教室空闲，请稍后重试');
      }
      if (page.items.any(
        (item) => item.id.isNotEmpty && !seenIds.add(item.id),
      )) {
        throw const AppException(AppFailure.parse, '排课分页记录重叠，无法确认教室空闲，请刷新重试');
      }
      combined.addAll(page.items);
    }

    final first = await _fetchSchedulePage(
      xn: xn,
      xq: xq,
      page: 0,
      rows: pageSize,
    );
    appendPage(first);

    final total = first.total;
    if (total != null) {
      onProgress?.call(combined.length, total);
      if (total > maxItems) {
        throw const AppException(AppFailure.parse, '排课结果过多，请缩小查询条件后重试');
      }
      if (combined.length < total) {
        final step = first.items.length;
        if (step <= 0) {
          throw const AppException(AppFailure.parse, '排课数据未完整取得，无法确认空闲状态');
        }
        var nextOffset = step;
        while (combined.length < total && nextOffset < total) {
          final batchOffsets = <int>[];
          for (var i = 0; i < concurrency && nextOffset < total; i++) {
            batchOffsets.add(nextOffset);
            nextOffset += step;
          }
          final pages = await Future.wait(
            batchOffsets.map(
              (offset) => _fetchSchedulePage(
                xn: xn,
                xq: xq,
                page: offset,
                rows: pageSize,
              ),
            ),
          );
          for (final p in pages) {
            if (p.items.isEmpty && combined.length < total) {
              throw const AppException(AppFailure.parse, '排课数据未完整取得，无法确认空闲状态');
            }
            appendPage(p);
          }
          onProgress?.call(combined.length, total);
        }
        if (combined.length < total) {
          throw const AppException(AppFailure.parse, '排课数据未完整取得，无法确认空闲状态');
        }
      }
      return List<LappScheduleItem>.unmodifiable(combined);
    }

    // 服务端未给出 total 时顺序拉取直到不满一页
    var offset = first.items.length;
    var lastPage = first;
    while (lastPage.items.length >= pageSize && combined.length < maxItems) {
      final next = await _fetchSchedulePage(
        xn: xn,
        xq: xq,
        page: offset,
        rows: pageSize,
      );
      if (next.items.isEmpty) break;
      appendPage(next);
      offset += next.items.length;
      lastPage = next;
      onProgress?.call(combined.length, combined.length);
    }
    return List<LappScheduleItem>.unmodifiable(combined);
  }

  /// 在本地已聚合课程列表上按关键词、学院、本研、星期、周次过滤。
  static List<SchoolCourse> filterSchoolCourses(
    List<SchoolCourse> courses, {
    String keyword = '',
    String college = '全部学院',
    String level = 'ALL',
    int dayOfWeek = -1,
    int week = -1,
    int currentWeek = 1,
  }) {
    final kw = keyword.trim().toLowerCase();
    return courses.where((c) {
      if (level == 'UNDERGRADUATE' && !c.isUndergraduate) return false;
      if (level == 'GRADUATE' && !c.isGraduate) return false;
      if (college != '全部学院' && college.isNotEmpty && c.college != college) {
        return false;
      }
      if (kw.isNotEmpty) {
        final match =
            c.courseName.toLowerCase().contains(kw) ||
            c.teacherName.toLowerCase().contains(kw) ||
            c.courseCode.toLowerCase().contains(kw) ||
            c.className.toLowerCase().contains(kw);
        if (!match) return false;
      }
      final targetWeek = week == 0 ? currentWeek : (week > 0 ? week : null);
      if (dayOfWeek > 0 || targetWeek != null) {
        final hasMatchingSlot = c.slots.any((s) {
          if (dayOfWeek > 0 && s.dayOfWeek != dayOfWeek) return false;
          if (targetWeek != null && !s.isActiveInWeek(targetWeek)) return false;
          return true;
        });
        if (!hasMatchingSlot) return false;
      }
      return true;
    }).toList();
  }

  /// 基于排课清单计算指定楼栋、周次、星期、节次范围下的教室空闲与占用情况。
  static List<ClassroomInfo> computeClassrooms(
    List<LappScheduleItem> schedule, {
    required String building,
    required int week,
    required int dayOfWeek,
    required (int, int)? sectionRange,
  }) {
    // 按教室聚合发生占用的排课（全天或跨时段可能有多门课占同一间教室）
    final occupiedMap = <String, List<LappScheduleItem>>{};
    for (final item in schedule) {
      if (item.classroom.isEmpty) continue;
      if (dayOfWeek > 0 && item.dayOfWeek != dayOfWeek) continue;
      if (!item.isActiveInWeek(week)) continue;
      if (sectionRange != null &&
          !item.matchesSection(sectionRange.$1, sectionRange.$2)) {
        continue;
      }
      occupiedMap
          .putIfAbsent(item.classroom, () => <LappScheduleItem>[])
          .add(item);
      final normalized = normalizeClassroomName(item.classroom);
      if (normalized != item.classroom) {
        occupiedMap
            .putIfAbsent(normalized, () => <LappScheduleItem>[])
            .add(item);
      }
    }

    // 确定查询的楼栋范围
    final targetBuildings = <String>[];
    if (building == '全部教学楼' || building.isEmpty) {
      targetBuildings.addAll(knownClassroomsByBuilding.keys);
    } else {
      for (final k in knownClassroomsByBuilding.keys) {
        if (k.contains(building) || building.contains(k)) {
          targetBuildings.add(k);
        }
      }
      if (targetBuildings.isEmpty) {
        targetBuildings.add(building);
      }
    }

    final out = <ClassroomInfo>[];
    for (final b in targetBuildings) {
      final rooms = knownClassroomsByBuilding[b] ?? const <String>[];
      for (final room in rooms) {
        final rawList =
            occupiedMap[room] ?? occupiedMap[normalizeClassroomName(room)];
        if (rawList != null && rawList.isNotEmpty) {
          final seenKeys = <String>{};
          final unique = <LappScheduleItem>[
            for (final item in rawList)
              if (seenKeys.add(
                '${item.startPeriod}_${item.periodLength}_${item.courseName}_${item.teacherName}',
              ))
                item,
          ]..sort((a, b) => a.startPeriod.compareTo(b.startPeriod));

          final first = unique.first;
          final timeStr = first.startTime.isNotEmpty && first.endTime.isNotEmpty
              ? '${first.startTime}-${first.endTime}'
              : '第 ${first.startPeriod}-${first.startPeriod + first.periodLength - 1} 节';
          final searchBlob = unique
              .map((e) => '${e.courseName} ${e.teacherName}')
              .join(' ');
          out.add(
            ClassroomInfo(
              name: room,
              building: b,
              isFree: false,
              occupiedCourse: first.courseName,
              occupiedTeacher: first.teacherName,
              timeRange: timeStr,
              occupiedCount: unique.length,
              occupiedSearchText: searchBlob,
            ),
          );
        } else {
          out.add(ClassroomInfo(name: room, building: b, isFree: true));
        }
      }
    }

    return out;
  }

  /// 计算指定楼栋、周次、星期、节次范围下的教室空闲与占用情况
  Future<List<ClassroomInfo>> queryClassrooms({
    required String building,
    required int week,
    required int dayOfWeek,
    required (int, int)? sectionRange,
    String queryJc = '-1',
    String xn = '',
    String xq = '',
    bool forceRefresh = false,
  }) async {
    // 服务端 `jc` 仅按起始节次过滤，会漏掉跨时段长课（如 1-8 节、6-9 节）；
    // 统一按整天（`jc=-1`）取回后由本地 `matchesSection` 精确判定重叠。
    final schedule = await fetchSchedule(
      xn: xn,
      xq: xq,
      week: week,
      zj: dayOfWeek,
      jc: '-1',
      forceRefresh: forceRefresh,
    );
    return computeClassrooms(
      schedule,
      building: building,
      week: week,
      dayOfWeek: dayOfWeek,
      sectionRange: sectionRange,
    );
  }
}
