import 'dart:convert';

import 'package:dio/dio.dart';

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../task_deadline.dart';

/// 一网畅学待办（作业/任务）。
class LmsTodo {
  const LmsTodo({
    required this.id,
    required this.courseId,
    required this.title,
    required this.courseName,
    required this.type,
    required this.deadline,
  });

  final int id;
  final int courseId;
  final String title;
  final String courseName;
  final String type;
  final DateTime? deadline;

  bool get isHomework => type == 'homework';

  /// 考试或在线测验（详情均走考试详情页）。
  bool get isExamOrQuiz => type == 'exam' || type == 'quiz';

  bool isExpired({DateTime? now}) =>
      deadline != null && deadline!.isBefore(now ?? DateTime.now());

  String get typeLabel => switch (type) {
    'homework' => '作业',
    'exam' => '考试',
    'quiz' => '测验',
    _ => '任务',
  };

  static int _asInt(Object? value) {
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('${value ?? ''}') ?? 0;
  }

  static LmsTodo? fromJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString().trim();
    if (title.isEmpty) {
      return null;
    }
    DateTime? deadline;
    final raw = (json['end_time'] ?? json['deadline'] ?? '').toString().trim();
    if (raw.isNotEmpty) {
      deadline =
          DateTime.tryParse(raw)?.toLocal() ??
          TaskDeadline.parse(raw, allowRelative: false);
    }
    var courseId = _asInt(json['course_id']);
    if (courseId == 0 && json['course'] is Map) {
      courseId = _asInt((json['course'] as Map)['id']);
    }
    if (courseId == 0 && json['courseId'] != null) {
      courseId = _asInt(json['courseId']);
    }

    var courseName = (json['course_name'] ?? '').toString().trim();
    if (courseName.isEmpty && json['course'] is Map) {
      courseName = ((json['course'] as Map)['name'] ?? '').toString().trim();
    }
    if (courseName.isEmpty && json['courseName'] != null) {
      courseName = (json['courseName'] ?? '').toString().trim();
    }

    final type = (json['type'] ?? json['activity_type'] ?? '')
        .toString()
        .trim();

    return LmsTodo(
      id: _asInt(json['id']),
      courseId: courseId,
      title: title,
      courseName: courseName,
      type: type,
      deadline: deadline,
    );
  }

  /// 本地缓存用（与上游字段名解耦，上游改字段不影响旧缓存）。
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'id': id,
    'courseId': courseId,
    'title': title,
    'courseName': courseName,
    'type': type,
    'deadline': deadline?.toIso8601String(),
  };

  static LmsTodo? fromCacheJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString();
    if (title.isEmpty) {
      return null;
    }
    final raw = json['deadline']?.toString() ?? '';
    return LmsTodo(
      id: _asInt(json['id']),
      courseId: _asInt(json['courseId']),
      title: title,
      courseName: (json['courseName'] ?? '').toString(),
      type: (json['type'] ?? '').toString(),
      deadline: raw.isEmpty ? null : DateTime.tryParse(raw),
    );
  }
}

/// 一网畅学课程信息。
class LmsCourseInfo {
  const LmsCourseInfo({
    required this.id,
    required this.name,
    required this.teacher,
    required this.termCode,
  });

  final String id;
  final String name;
  final String teacher;
  final String termCode;
}

/// 教务考试安排。
class LmsExam {
  const LmsExam({
    required this.courseName,
    required this.examName,
    required this.termLabel,
    required this.timeText,
    required this.location,
    required this.teacher,
    this.seatNumber = '',
    this.campus = '',
    this.examMode = '',
  });

  final String courseName;
  final String examName;
  final String termLabel;
  final String timeText;
  final String location;
  final String teacher;
  final String seatNumber;
  final String campus;
  final String examMode;

  /// 是否还没公布考试时间（教务会给「未放开不可查」这种文案）
  bool get timePending => timeText.isEmpty || timeText.contains('未放开');

  /// 考场（`cdmc` 或 `jxdd` 可能给「申图205;申图205」，只留第一个）
  String get room => location;

  /// 考场与座位号拼接文本。
  String get roomWithSeat {
    if (room.isNotEmpty && seatNumber.isNotEmpty) {
      return '$room · $seatNumber号座';
    }
    return room.isNotEmpty
        ? room
        : (seatNumber.isNotEmpty ? '$seatNumber号座' : '');
  }

  /// 解析考试时间范围，支持：
  /// - `2027-01-12(08:30-10:30)` / `2027-01-12（08:30~10:30）`
  /// - `2026-01-10 09:00~11:00` / `2026-01-10 09:00-11:00` / `09:00至11:00`
  /// - `2027-1-5(8:30-10:30)`
  /// - `2027-01-12 08:30 - 2027-01-12 10:30`
  /// - 单时刻 `2026-01-08 09:00` 或纯日期 `2027-01-12`
  static ({DateTime start, DateTime? end, bool hasClockTime})? parseTimeRange(
    String raw,
  ) {
    final text = raw.trim();
    if (text.isEmpty || text.contains('未放开')) {
      return null;
    }
    final dateMatches = RegExp(r'(\d{4})[-/](\d{1,2})[-/](\d{1,2})')
        .allMatches(text)
        .toList();
    if (dateMatches.isEmpty) {
      return null;
    }
    DateTime? buildDate(RegExpMatch m, int hour, int minute) {
      final year = int.tryParse(m.group(1)!);
      final month = int.tryParse(m.group(2)!);
      final day = int.tryParse(m.group(3)!);
      if (year == null || month == null || day == null) return null;
      if (month < 1 || month > 12 || day < 1 || day > 31) return null;
      if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return null;
      final dt = DateTime(year, month, day, hour, minute);
      if (dt.year != year || dt.month != month || dt.day != day) return null;
      return dt;
    }

    final firstDate = dateMatches.first;
    final afterFirst = text.substring(firstDate.end);
    final timeMatches = RegExp(r'(\d{1,2})[:：](\d{2})')
        .allMatches(afterFirst)
        .toList();

    if (timeMatches.isEmpty) {
      final start = buildDate(firstDate, 0, 0);
      if (start == null) return null;
      return (start: start, end: null, hasClockTime: false);
    }

    final sh = int.tryParse(timeMatches[0].group(1)!);
    final sm = int.tryParse(timeMatches[0].group(2)!);
    if (sh == null || sm == null) return null;
    final start = buildDate(firstDate, sh, sm);
    if (start == null) return null;

    DateTime? end;
    if (timeMatches.length >= 2) {
      final eh = int.tryParse(timeMatches[1].group(1)!);
      final em = int.tryParse(timeMatches[1].group(2)!);
      if (eh != null && em != null) {
        final endDateMatch = dateMatches.length >= 2
            ? dateMatches[1]
            : firstDate;
        final candidate = buildDate(endDateMatch, eh, em);
        if (candidate != null && !candidate.isBefore(start)) {
          end = candidate;
        }
      }
    }
    return (start: start, end: end, hasClockTime: true);
  }

  /// 考试开始时间；没公布/格式不认识时为 null。
  DateTime? get startAt => parseTimeRange(timeText)?.start;

  /// 考试结束时间；没公布或未包含结束时刻时为 null。
  DateTime? get endAt => parseTimeRange(timeText)?.end;

  /// 是否包含具体时分。
  bool get hasClockTime => parseTimeRange(timeText)?.hasClockTime ?? false;

  /// 精确考试时刻文本，例如 `08:30-10:30` 或 `09:00`；无具体时刻返回空串。
  String get clockRangeText {
    final parsed = parseTimeRange(timeText);
    if (parsed == null || !parsed.hasClockTime) return '';
    String fmt(DateTime dt) =>
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    final startStr = fmt(parsed.start);
    final end = parsed.end;
    if (end == null) return startStr;
    return '$startStr-${fmt(end)}';
  }

  /// 用于判断进行中/已结束的有效结束时间。
  DateTime? get effectiveEndAt {
    final parsed = parseTimeRange(timeText);
    if (parsed == null) return null;
    if (parsed.end != null) return parsed.end;
    if (parsed.hasClockTime) {
      return parsed.start.add(const Duration(hours: 2));
    }
    return DateTime(
      parsed.start.year,
      parsed.start.month,
      parsed.start.day,
      23,
      59,
      59,
    );
  }

  bool isOngoing({DateTime? now}) {
    final parsed = parseTimeRange(timeText);
    if (parsed == null || !parsed.hasClockTime) return false;
    final end = effectiveEndAt;
    if (end == null) return false;
    final t = now ?? DateTime.now();
    return !t.isBefore(parsed.start) && !t.isAfter(end);
  }

  bool isFinished({DateTime? now}) {
    final end = effectiveEndAt;
    if (end == null) return false;
    return (now ?? DateTime.now()).isAfter(end);
  }

  static String _cleanLocation(Object? raw) {
    var value = (raw ?? '').toString().trim();
    if (value.isEmpty || value.contains('未放开')) return '';
    if (value.contains(';')) {
      value = value.split(';').first.trim();
    }
    return value;
  }

  static String _cleanOptional(Object? raw) {
    final value = (raw ?? '').toString().trim();
    if (value.isEmpty || value.contains('未放开')) return '';
    return value;
  }

  static LmsExam? fromJson(Map<String, dynamic> json) {
    final course = (json['kcmc'] ?? '').toString().trim();
    if (course.isEmpty) {
      return null;
    }
    final xnmc = (json['xnmc'] ?? '').toString().trim();
    final xqmmc = (json['xqmmc'] ?? '').toString().trim();
    final cdmc = _cleanLocation(json['cdmc']);
    final jxdd = _cleanLocation(json['jxdd']);
    final location = cdmc.isNotEmpty ? cdmc : jxdd;
    return LmsExam(
      courseName: course,
      examName: (json['ksmc'] ?? '').toString().trim(),
      // 学期只拼有的部分：以前两个字段都空时会拼出「第学期」这种垃圾
      termLabel: <String>[
        if (xnmc.isNotEmpty) xnmc,
        if (xqmmc.isNotEmpty) '第$xqmmc学期',
      ].join(' '),
      timeText: (json['kssj'] ?? '').toString().trim(),
      location: location,
      teacher: (json['jsxx'] ?? '').toString().trim(),
      seatNumber: _cleanOptional(json['zwh']),
      campus: _cleanOptional(json['cdxqmc']),
      examMode: _cleanOptional(json['ksfs']),
    );
  }

  /// 本地缓存用。
  Map<String, dynamic> toCacheJson() => <String, dynamic>{
    'courseName': courseName,
    'examName': examName,
    'termLabel': termLabel,
    'timeText': timeText,
    'location': location,
    'teacher': teacher,
    if (seatNumber.isNotEmpty) 'seatNumber': seatNumber,
    if (campus.isNotEmpty) 'campus': campus,
    if (examMode.isNotEmpty) 'examMode': examMode,
  };

  static LmsExam? fromCacheJson(Map<String, dynamic> json) {
    final course = (json['courseName'] ?? '').toString();
    if (course.isEmpty) {
      return null;
    }
    return LmsExam(
      courseName: course,
      examName: (json['examName'] ?? '').toString(),
      termLabel: (json['termLabel'] ?? '').toString(),
      timeText: (json['timeText'] ?? '').toString(),
      location: (json['location'] ?? '').toString(),
      teacher: (json['teacher'] ?? '').toString(),
      seatNumber: (json['seatNumber'] ?? '').toString(),
      campus: (json['campus'] ?? '').toString(),
      examMode: (json['examMode'] ?? '').toString(),
    );
  }
}

/// 一网畅学 + 教务的学习类数据。
class LmsApi {
  LmsApi(this.client);

  final CasClient client;

  /// 1906 的数值 user id 不会变，缓存住就不用每次刷新都拉
  /// /user/index —— 那个页面有 800KB+，纯为了正则抠一个 id。
  static final Expando<Future<String>> _userIds = Expando<Future<String>>();

  static const String _todosUrl = 'https://1906.usst.edu.cn/api/todos';
  static const String _examsUrl =
      'https://jwgl.usst.edu.cn/jwglxt/kwgl/kscx_cxXsksxxIndex.html?doType=query&gnmkdm=N358105';

  Future<String> _userId() {
    return _userIds[client] ??= _fetchUserId().catchError((
      Object error,
      StackTrace stack,
    ) {
      _userIds[client] = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  static AppException _mapDioError(Object e, String message) {
    if (e is DioException &&
        e.type == DioExceptionType.badResponse &&
        (e.response?.statusCode ?? 0) >= 500) {
      return AppException(AppFailure.server, '教务/畅学服务暂时不可用，请稍后重试', e);
    }
    return AppException(AppFailure.network, message, e);
  }

  Future<String> _fetchUserId() async {
    final Response<dynamic> index;
    try {
      index = await client.getApi(
        Uri.parse('https://1906.usst.edu.cn/user/index'),
      );
    } catch (e) {
      throw _mapDioError(e, '课程信息拉取失败，请检查网络');
    }
    _checkStatus(index, '课程信息');
    final uid = RegExp(r'id="userId"[^>]*value="([^"]+)"')
        .firstMatch(index.data ?? '')
        ?.group(1);
    if (uid == null || uid.isEmpty) {
      // 用户首页里没有 userId：拿到的是登录页/错误页
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    return uid;
  }

  /// 一网畅学课程列表（含教师、学期）。
  Future<List<LmsCourseInfo>> fetchCourseInfos() async {
    final uid = await _userId();
    final Response<dynamic> response;
    try {
      response = await client.getApi(
        Uri.parse(
          'https://1906.usst.edu.cn/api/users/$uid/courses?page=1&page_size=100',
        ),
      );
    } catch (e) {
      throw _mapDioError(e, '课程信息拉取失败，请检查网络');
    }
    final list = _responseList(response, 'courses', '课程信息');
    final out = <LmsCourseInfo>[];
    for (final item in list) {
      if (item is! Map) continue;
      final course = item.cast<String, dynamic>();
      final code = (course['course_code'] ?? '').toString();
      final rawName = (course['name'] ?? '').toString().trim();
      if (rawName.isEmpty) continue;
      final name = rawName
          .replaceAll('（', '(')
          .replaceAll('）', ')')
          .replaceAll(RegExp(r'\(\d{4}-\d{4}-\d\)-.*$'), '')
          .trim();
      final instructors =
          (course['instructors'] as List<dynamic>? ?? <dynamic>[])
              .whereType<Map>()
              .map((e) => (e['name'] ?? '').toString().trim())
              .where((e) => e.isNotEmpty)
              .join('、');
      final term =
          RegExp(r'\(([^)]+)\)').firstMatch(code)?.group(1) ??
          (course['semester'] as Map?)?['code']?.toString() ??
          '';
      out.add(
        LmsCourseInfo(
          id: (course['id'] ?? '').toString(),
          name: name,
          teacher: instructors,
          termCode: term,
        ),
      );
    }
    return out;
  }

  /// 待办（作业/任务），按截止时间升序。
  Future<List<LmsTodo>> fetchTodos() async {
    final Response<dynamic> resp;
    try {
      resp = await client.getApi(Uri.parse(_todosUrl));
    } catch (e) {
      throw _mapDioError(e, '待办列表拉取失败，请检查网络');
    }
    final list = _parseTodoItems(_responseList(resp, 'todo_list', '待办列表'));
    list.sort((a, b) {
      final da = a.deadline;
      final db = b.deadline;
      if (da == null && db == null) {
        return 0;
      }
      if (da == null) {
        return 1;
      }
      if (db == null) {
        return -1;
      }
      return da.compareTo(db);
    });
    return list;
  }

  /// 考试安排（教务）。
  ///
  /// [termId] 形如 `2025-2026-1`：会转成正方教务要求的 `xnm='2025'` /
  /// `xqm='3'`（第1学期 `'3'`、第2学期 `'12'`、第3学期 `'16'`）；
  /// 也可直接传入显式 [xnm] 与 [xqm]。拆不出来时退化成不限学期。
  Future<List<LmsExam>> fetchExams({
    String termId = '',
    String? xnm,
    String? xqm,
  }) async {
    final String xn;
    final String xq;
    if (xnm != null &&
        xnm.trim().isNotEmpty &&
        xqm != null &&
        xqm.trim().isNotEmpty) {
      xn = xnm.trim();
      xq = xqm.trim();
    } else {
      final split = splitTerm(termId);
      xn = split.xn;
      xq = split.xq;
    }
    final Response<dynamic> resp;
    try {
      resp = await client.getJson(
        Uri.parse(_examsUrl),
        data: <String, String>{
          'xnm': xn,
          'xqm': xq,
          '_search': 'false',
          'queryModel.showCount': '200',
          'queryModel.currentPage': '1',
          'queryModel.sortName': '',
          'queryModel.sortOrder': 'asc',
        },
      );
    } catch (e) {
      throw _mapDioError(e, '考试安排拉取失败，请检查网络');
    }
    return _parseExamItems(_responseList(resp, 'items', '考试安排'));
  }

  /// `2025-2026-1` → `(xn: '2025', xq: '3')`；也兼容 `'2025_3'` / `'2025-12'`。
  ///
  /// 正方教务 `xnm` 要求 4 位起始学年，`xqm` 要求 `'3'`(第1学期)/`'12'`(第2学期)/`'16'`(第3学期)。
  /// 拆不出来（空串、格式不对）时返回空串，表示"不限学期"——宁可多查，
  /// 也不要因为学期格式变了就一场考试都查不到。
  static ({String xn, String xq}) splitTerm(String termId) {
    final id = termId.trim();
    if (id.isEmpty) return (xn: '', xq: '');

    final coded = RegExp(r'^(\d{4})[-_](3|12|16)$').firstMatch(id);
    if (coded != null) {
      return (xn: coded.group(1)!, xq: coded.group(2)!);
    }

    final standard = RegExp(r'^(\d{4})-\d{4}-([123])$').firstMatch(id);
    if (standard != null) {
      const codes = <String, String>{'1': '3', '2': '12', '3': '16'};
      return (xn: standard.group(1)!, xq: codes[standard.group(2)!]!);
    }

    return (xn: '', xq: '');
  }

  /// 将正方学年/学期编码（如 `'2026'`, `'3'`）转回标准校历 `termId`（`'2026-2027-1'`）。
  static String termIdFromCodes(String xnm, String xqm) {
    final year = xnm.trim();
    final term = xqm.trim();
    if (!RegExp(r'^\d{4}$').hasMatch(year)) return '';
    final termNum = switch (term) {
      '3' => '1',
      '12' => '2',
      '16' => '3',
      _ => '',
    };
    if (termNum.isEmpty) return '';
    return '$year-${int.parse(year) + 1}-$termNum';
  }

  static void _checkStatus(Response<dynamic> response, String label) {
    final status = response.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw AppException(AppFailure.auth, '$label登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '$label拉取失败（HTTP $status）');
    }
  }

  /// Only an explicit list proves that an empty result can replace old data.
  static List<dynamic> _responseList(
    Response<dynamic> response,
    String key,
    String label,
  ) {
    _checkStatus(response, label);
    final raw = (response.data ?? '').toString().trim();
    if (raw.startsWith('<')) {
      throw AppException(AppFailure.auth, '$label登录已失效，请重新登录后重试');
    }
    try {
      final map = jsonDecode(raw);
      if (map is Map && map[key] is List && map['success'] != false) {
        final list = map[key] as List<dynamic>;
        if (list.every((item) => item is Map)) return list;
      }
    } on FormatException catch (e) {
      throw AppException(AppFailure.parse, '$label返回数据无法解析，请稍后重试', e);
    }
    throw AppException(AppFailure.parse, '$label列表缺失或不完整，请稍后重试');
  }

  static List<LmsTodo> parseTodos(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) {
      return const <LmsTodo>[];
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return const <LmsTodo>[];
    }
    if (decoded is! Map) return const <LmsTodo>[];
    final list = decoded['todo_list'];
    if (list is! List) return const <LmsTodo>[];
    return _parseTodoItems(list);
  }

  static List<LmsTodo> _parseTodoItems(List<dynamic> list) {
    final out = <LmsTodo>[];
    for (final item in list) {
      if (item is Map) {
        final todo = LmsTodo.fromJson(item.cast<String, dynamic>());
        if (todo != null) {
          out.add(todo);
        }
      }
    }
    return out;
  }

  /// 解析考试安排 JSON。
  ///
  /// 不抛：畸形输入一律当空列表。真正的错误信息由 `fetchExams` 走
  /// `_responseList` 给出（auth / parse 分得很清楚），这里只是纯解析。
  static List<LmsExam> parseExams(String raw) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) {
      return const <LmsExam>[];
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return const <LmsExam>[];
    }
    if (decoded is! Map) return const <LmsExam>[];
    final items = decoded['items'];
    if (items is! List) return const <LmsExam>[];
    return _parseExamItems(items);
  }

  static List<LmsExam> _parseExamItems(List<dynamic> items) {
    final out = <LmsExam>[];
    for (final item in items) {
      if (item is Map) {
        final exam = LmsExam.fromJson(item.cast<String, dynamic>());
        if (exam != null) {
          out.add(exam);
        }
      }
    }
    return out;
  }
}
