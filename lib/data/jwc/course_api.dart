import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../auth/cas_client.dart';
import '../app_exception.dart';
import '../models.dart';
import 'jwgl_schedule.dart';

class CourseTermOption {
  const CourseTermOption({
    required this.xnm,
    required this.xqm,
    required this.label,
  });

  final String xnm;
  final String xqm;
  final String label;

  String get id => '${xnm}_$xqm';

  Map<String, dynamic> toJson() => {'xnm': xnm, 'xqm': xqm, 'label': label};

  static CourseTermOption? fromJson(Map<String, dynamic> json) {
    final year = json['xnm']?.toString().trim() ?? '';
    final term = json['xqm']?.toString().trim() ?? '';
    if (!RegExp(r'^\d{4}$').hasMatch(year) ||
        !RegExp(r'^\d+$').hasMatch(term)) {
      return null;
    }
    final label = json['label'];
    return CourseTermOption(
      xnm: year,
      xqm: term,
      label: label is String && label.trim().isNotEmpty
          ? label
          : formatTermLabel(year, term),
    );
  }

  static String formatTermLabel(String xnm, String xqm) {
    final year = RegExp(r'^\d{4}$').hasMatch(xnm)
        ? '$xnm-${int.parse(xnm) + 1}'
        : xnm;
    final number = switch (xqm) {
      '3' => '1',
      '12' => '2',
      '16' => '3',
      _ => xqm,
    };
    return '$year 第$number学期';
  }

  static int compareDesc(CourseTermOption a, CourseTermOption b) {
    final year = b.xnm.compareTo(a.xnm);
    if (year != 0) return year;
    return (int.tryParse(b.xqm) ?? 0).compareTo(int.tryParse(a.xqm) ?? 0);
  }

  @override
  bool operator ==(Object other) =>
      other is CourseTermOption && xnm == other.xnm && xqm == other.xqm;

  @override
  int get hashCode => Object.hash(xnm, xqm);
}

/// 一次课表查询的快照。
class CourseSnapshot {
  const CourseSnapshot({
    required this.termLabel,
    required this.xnm,
    required this.xqm,
    required this.courses,
    required this.updatedAt,
    this.studentName = '',
    this.className = '',
    this.majorName = '',
    this.collegeName = '',
    this.currentWeek,
  });

  final String termLabel;
  final String xnm;
  final String xqm;
  final List<Course> courses;
  final DateTime updatedAt;

  /// 学籍信息（登录后展示「我的」卡片用）。
  final String studentName;
  final String className;

  /// 专业名（「我的」卡片副标题用）。
  final String majorName;

  /// 学院名（来自教务首页用户信息）。
  final String collegeName;

  /// 教务首页给出的当前教学周（1 起）。
  final int? currentWeek;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'termLabel': termLabel,
    'xnm': xnm,
    'xqm': xqm,
    'updatedAt': updatedAt.toIso8601String(),
    'studentName': studentName,
    'className': className,
    'majorName': majorName,
    'collegeName': collegeName,
    'currentWeek': currentWeek,
    'courses': courses
        .map(
          (c) => <String, dynamic>{
            'name': c.name,
            'day': c.day,
            'start': c.start,
            'span': c.span,
            'room': c.room,
            'teacher': c.teacher,
            if (c.courseCode.isNotEmpty) 'courseCode': c.courseCode,
            if (c.courseKind.isNotEmpty) 'courseKind': c.courseKind,
            if (c.credit != null) 'credit': c.credit,
            'weeks': c.weeks,
            'weeksText': c.weeksText,
          },
        )
        .toList(),
  };

  CourseSnapshot copyWith({
    int? currentWeek,
    String? collegeName,
    String? studentName,
    String? className,
    String? majorName,
  }) => CourseSnapshot(
    termLabel: termLabel,
    xnm: xnm,
    xqm: xqm,
    courses: courses,
    updatedAt: updatedAt,
    studentName: studentName ?? this.studentName,
    className: className ?? this.className,
    majorName: majorName ?? this.majorName,
    collegeName: collegeName ?? this.collegeName,
    currentWeek: currentWeek ?? this.currentWeek,
  );

  static CourseSnapshot fromJson(Map<String, dynamic> json) {
    final list = (json['courses'] as List<dynamic>? ?? <dynamic>[]).map((e) {
      final m = e as Map<String, dynamic>;
      return Course(
        name: m['name'] as String? ?? '',
        day: (m['day'] as num?)?.toInt() ?? 0,
        start: (m['start'] as num?)?.toInt() ?? 0,
        span: (m['span'] as num?)?.toInt() ?? 1,
        room: m['room'] as String? ?? '',
        teacher: m['teacher'] as String?,
        courseCode: m['courseCode'] as String? ?? '',
        courseKind: m['courseKind'] as String? ?? '',
        credit: (m['credit'] as num?)?.toDouble(),
        weeks: (m['weeks'] as List<dynamic>?)
            ?.map((e) => (e as num).toInt())
            .toList(),
        weeksText: m['weeksText'] as String? ?? '',
      );
    }).toList();
    return CourseSnapshot(
      termLabel: json['termLabel'] as String? ?? '',
      xnm: json['xnm'] as String? ?? '',
      xqm: json['xqm'] as String? ?? '',
      courses: list,
      updatedAt:
          DateTime.tryParse(json['updatedAt'] as String? ?? '') ??
          DateTime.now(),
      studentName: json['studentName'] as String? ?? '',
      className: json['className'] as String? ?? '',
      majorName: json['majorName'] as String? ?? '',
      collegeName: json['collegeName'] as String? ?? '',
      currentWeek: (json['currentWeek'] as num?)?.toInt(),
    );
  }
}

/// 正方 jwglxt 课表接口。
class CourseApi {
  CourseApi(this.client);

  final CasClient client;

  static const String _kbPath =
      'https://jwgl.usst.edu.cn/jwglxt/kbcx/xskbcx_cxXsKb.html?gnmkdm=N2151';

  static const _kbIndexPath =
      'https://jwgl.usst.edu.cn/jwglxt/kbcx/xskbcx_cxXskbcxIndex.html?gnmkdm=N2151&layout=default';

  static List<CourseTermOption> parseTermOptions(String html) {
    final selects = RegExp(
      r'<select\b([^>]*)>([\s\S]*?)</select\s*>',
      caseSensitive: false,
    );
    final attributes = RegExp(
      r'''\s(id|name|value)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s>]+))''',
      caseSensitive: false,
    );
    String value(Match m) => (m[2] ?? m[3] ?? m[4]!).trim().toLowerCase();
    final options = RegExp(r'<option\b([^>]*)>', caseSensitive: false);
    final years = <String>{};
    final terms = <String>{};
    for (final select in selects.allMatches(html)) {
      final names = attributes
          .allMatches(select[1]!)
          .where((m) => m[1]!.toLowerCase() != 'value')
          .map(value);
      final year = names.contains('xnm');
      if (!year && !names.contains('xqm')) continue;
      final valid = year ? RegExp(r'^\d{4}$') : RegExp(r'^\d+$');
      for (final option in options.allMatches(select[2]!)) {
        for (final attr in attributes.allMatches(option[1]!)) {
          if (attr[1]!.toLowerCase() == 'value' &&
              valid.hasMatch(value(attr))) {
            (year ? years : terms).add(value(attr));
          }
        }
      }
    }
    return [
      for (final year in years)
        for (final term in terms)
          CourseTermOption(
            xnm: year,
            xqm: term,
            label: CourseTermOption.formatTermLabel(year, term),
          ),
    ]..sort(CourseTermOption.compareDesc);
  }

  Future<List<CourseTermOption>> fetchTermOptions() async {
    final response = await client.getJson(Uri.parse(_kbIndexPath));
    return parseTermOptions(_checkedBody(response));
  }

  Future<CourseSnapshot> fetchTerm(String xnm, String xqm) async {
    final snapshot = await _query({
      'xnm': xnm,
      'xqm': xqm,
      'kzlx': 'ck',
    }, explicit: true);
    if (snapshot == null || snapshot.xnm != xnm || snapshot.xqm != xqm) {
      throw const AppException(AppFailure.parse, '未获取到所选学期的课表');
    }
    return snapshot;
  }

  /// 从教务首页用户信息里取学院/班级，如「健康科学与工程学院 康复25291002班」。
  static ({String college, String className})? parseUserInfo(String html) {
    final match = RegExp(r'<p>([^<]*(?:学院|学部|教学部))\s*([^<]*)</p>')
        .firstMatch(html);
    if (match == null) {
      return null;
    }
    final college = (match.group(1) ?? '').trim();
    if (college.isEmpty) {
      return null;
    }
    return (college: college, className: (match.group(2) ?? '').trim());
  }

  Future<({String college, String className})?> _fetchUserInfo() async {
    try {
      final resp = await client.getJson(
        Uri.parse(
          'https://jwgl.usst.edu.cn/jwglxt/xtgl/index_cxYhxxIndex.html?xt=jw&localeKey=zh_CN&gnmkdm=index',
        ),
      );
      return parseUserInfo(resp.data ?? '');
    } catch (e) {
      // 有意的局部降级：用户信息只用于补齐学院与班级，不影响课表主列表
      debugPrint('[course] 读取用户信息失败（不影响课表）: ${e.runtimeType}');
      return null;
    }
  }

  /// 教务首页会带当前教学周（id="dqzc"）。
  Future<int?> fetchCurrentWeek() async {
    try {
      final resp = await client.getJson(
        Uri.parse(
          'https://jwgl.usst.edu.cn/jwglxt/xtgl/index_cxAreaOne.html?gnmkdm=N2151',
        ),
      );
      final html = resp.data ?? '';
      final match = RegExp(r'<input[^>]*dqzc[^>]*value="(\d+)"')
          .firstMatch(html);
      return match == null ? null : int.tryParse(match.group(1)!);
    } catch (e) {
      // 有意的局部降级：当前周获取失败时退回校历推算
      debugPrint('[course] 读取当前教学周失败（不影响课表）: ${e.runtimeType}');
      return null;
    }
  }

  Future<CourseSnapshot> fetchCurrent({bool includeExtras = true}) async {
    final now = DateTime.now();
    final year = now.month >= 8 ? now.year : now.year - 1;
    final term = (now.month >= 8 || now.month <= 1) ? '3' : '12';
    final attempts = <Map<String, String>>[
      <String, String>{'xnm': '', 'xqm': '', 'kzlx': 'ck'},
      <String, String>{'xnm': '$year', 'xqm': term, 'kzlx': 'ck'},
    ];

    for (final params in attempts) {
      final snapshot = await _query(params);
      if (snapshot == null) continue;
      // 正常的空课表也是结果，不能回退到旧学期寻找非空课程。
      return includeExtras ? enrich(snapshot) : snapshot;
    }
    throw const AppException(AppFailure.parse, '课表数据格式异常，请稍后重试');
  }

  static String _checkedBody(Response<String> resp) {
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AppException(AppFailure.auth, '课表登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '课表拉取失败（HTTP $status）');
    }
    final raw = resp.data ?? '';
    if (!raw.trimLeft().startsWith('{')) {
      if (CasTokens.parse(raw) != null ||
          RegExp(
            r'login_slogin|authserver|用户登录|统一身份认证|name=["\x27]password',
            caseSensitive: false,
          ).hasMatch(raw)) {
        throw const AppException(AppFailure.auth, '课表登录已失效，请重新登录后重试');
      }
    }
    return raw;
  }

  Future<CourseSnapshot?> _query(
    Map<String, String> params, {
    bool explicit = false,
  }) async {
    final raw = _checkedBody(await _post(_kbPath, params));
    if (!raw.trimLeft().startsWith('{')) return null;
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException catch (e) {
      throw AppException(AppFailure.parse, '课表数据格式异常，请稍后重试', e);
    }
    if (data is! Map || data['kbList'] is! List) return null;
    return _parseMap(data, explicit ? params : null);
  }

  Future<CourseSnapshot> enrich(CourseSnapshot snapshot) async {
    final weekFuture = fetchCurrentWeek().timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    final infoFuture = _fetchUserInfo().timeout(
      const Duration(seconds: 4),
      onTimeout: () => null,
    );
    final week = await weekFuture;
    final info = await infoFuture;
    if (week == null && info == null) return snapshot;
    return snapshot.copyWith(
      currentWeek: week,
      collegeName: info?.college,
      className: snapshot.className.isEmpty ? info?.className : null,
    );
  }

  Future<Response<String>> _post(String url, Map<String, String> data) {
    return client.getJson(Uri.parse(url), data: data);
  }

  /// 解析正方课表 JSON（字段名来自 2026-10 实测响应结构）。
  static CourseSnapshot parseKb(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return CourseSnapshot(
        termLabel: '当前学期',
        xnm: '',
        xqm: '',
        courses: const <Course>[],
        updatedAt: DateTime.now(),
      );
    }
    if (decoded is! Map) {
      return CourseSnapshot(
        termLabel: '当前学期',
        xnm: '',
        xqm: '',
        courses: const <Course>[],
        updatedAt: DateTime.now(),
      );
    }
    return _parseMap(decoded, null);
  }

  static CourseSnapshot _parseMap(
    Map<dynamic, dynamic> map,
    Map<String, String>? requested,
  ) {
    final rawXsxx = map['xsxx'];
    final xsxx = rawXsxx is Map ? rawXsxx : const <dynamic, dynamic>{};
    String field(String key) {
      final value = xsxx[key]?.toString().trim() ?? '';
      if (value.isNotEmpty) {
        return value;
      }
      return requested?[key.toLowerCase()] ?? '';
    }

    final xnm = field('XNM');
    final xqm = field('XQM');
    final xnmc = xsxx['XNMC']?.toString() ?? '';
    final xqmmc = xsxx['XQMMC']?.toString() ?? '';
    final termLabel =
        requested != null && (xnmc.trim().isEmpty || xqmmc.isEmpty)
        ? CourseTermOption.formatTermLabel(xnm, xqm)
        : xnmc.isEmpty
        ? '当前学期'
        : '$xnmc 第$xqmmc学期';

    final courses = <Course>[];
    final seen = <String>{};
    final kbList = map['kbList'];
    for (final item in (kbList is List ? kbList : const <dynamic>[])) {
      if (item is! Map) continue;
      final it = item;
      final name = it['kcmc']?.toString().trim() ?? '';
      if (name.isEmpty) {
        continue;
      }
      final day = (int.tryParse(it['xqj']?.toString() ?? '') ?? 0) - 1;
      if (day < 0 || day > 6) {
        continue;
      }
      final jcs = it['jcs']?.toString() ?? '';
      final match = RegExp(r'(\d+)(?:\s*-\s*(\d+))?').firstMatch(jcs);
      if (match == null) {
        continue;
      }
      final startNum = int.tryParse(match.group(1)!);
      if (startNum == null) continue;
      final start = startNum - 1;
      final end = match.group(2) == null
          ? start + 1
          : (int.tryParse(match.group(2)!) ?? start + 1);
      final span = end - start < 1 ? 1 : end - start;
      final room = it['cdmc']?.toString().trim() ?? '';
      final teacher = it['xm']?.toString().trim();
      final courseCode = (it['kch'] ?? it['kch_id'])?.toString().trim() ?? '';
      final courseKind =
          (it['kcxzmc'] ?? it['kclbmc'])?.toString().trim() ?? '';
      final credit = double.tryParse('${it['xf'] ?? ''}');
      final weeksText = it['zcd']?.toString().trim() ?? '';
      final weeks = parseCourseWeeks(weeksText);
      final key = '$name|$day|$start|$span|$room|$weeksText|${teacher ?? ''}';
      if (!seen.add(key)) {
        continue;
      }
      if (start < 0 || start + span > 13) {
        continue;
      }
      courses.add(
        Course(
          name: name,
          day: day,
          start: start,
          span: span,
          room: room,
          teacher: (teacher == null || teacher.isEmpty) ? null : teacher,
          courseCode: courseCode,
          courseKind: courseKind,
          credit: credit,
          weeks: weeks,
          weeksText: weeksText,
        ),
      );
    }
    courses.sort((a, b) {
      final d = a.day.compareTo(b.day);
      return d != 0 ? d : a.start.compareTo(b.start);
    });
    return CourseSnapshot(
      termLabel: termLabel,
      xnm: xnm,
      xqm: xqm,
      courses: courses,
      updatedAt: DateTime.now(),
      studentName: xsxx['XM']?.toString() ?? '',
      className: xsxx['BJMC']?.toString() ?? '',
      majorName: xsxx['ZYMC']?.toString() ?? '',
    );
  }
}
