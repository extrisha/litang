import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../bounded_requests.dart';

/// 一网畅学课程详情数据（原生页面用）。
class TronCourseChapter {
  const TronCourseChapter({
    required this.activityId,
    required this.moduleId,
    required this.title,
    required this.typeLabel,
    required this.description,
    required this.publishTime,
    this.uploadNames = const <String>[],
    this.attachments = const <TronAttachment>[],
  });

  final String activityId;
  final String moduleId;
  final String title;
  final String typeLabel;
  final String description;
  final String publishTime;

  /// 这条内容挂的附件名（`/activities` 的顶层 `uploads[].name`）。
  ///
  /// 学习通的章节只有一个"课件"，一网畅学的活动可以是"一个课件 + 两份参考"——
  /// 章节名常常只有「第1章 电路分析的基本定律」这种，真正的文件在附件里。
  final List<String> uploadNames;

  /// 完整附件列表（`id / name / size`），直接支持列表内展开和批量下载。
  final List<TronAttachment> attachments;

  /// 章节行的副标题：先描述、再附件名。
  ///
  /// 一条内容只有一个附件时直接用文件名（学生认的是"第1章 电路分析的基本定律.pdf"），
  /// 多个附件时只报数量——把一串文件名塞进两行副标题反而看不清。
  String get subtitle {
    if (description.isNotEmpty) return description;
    if (uploadNames.length == 1) return uploadNames.single;
    if (uploadNames.length > 1) return '${uploadNames.length} 个附件';
    return '';
  }
}

class TronCourseHomework {
  const TronCourseHomework({
    required this.id,
    required this.title,
    required this.description,
    required this.deadline,
    this.submitted = false,
    this.score,
  });

  final int id;
  final String title;
  final String description;
  final String deadline;
  final bool submitted;
  final double? score;
}

class TronAttachment {
  const TronAttachment({
    required this.id,
    required this.name,
    required this.size,
  });

  final int id;
  final String name;
  final int size;

  String get typeLabel {
    if (name.toLowerCase().endsWith('.pdf')) return 'PDF';
    if (name.toLowerCase().endsWith('.ppt') ||
        name.toLowerCase().endsWith('.pptx')) {
      return 'PPT';
    }
    if (name.toLowerCase().endsWith('.doc') ||
        name.toLowerCase().endsWith('.docx')) {
      return 'DOC';
    }
    return 'FILE';
  }
}

class TronActivityDetail {
  const TronActivityDetail({
    required this.title,
    required this.description,
    required this.content,
    required this.attachments,
  });

  final String title;
  final String description;
  final String content;
  final List<TronAttachment> attachments;
}

class TronCourseAnnouncement {
  const TronCourseAnnouncement({
    required this.title,
    required this.content,
    required this.createdAt,
    this.attachments = const <TronAttachment>[],
  });

  final String title;
  final String content;
  final String createdAt;

  /// 公告也可能带附件（例如 .rar / .pdf）。
  final List<TronAttachment> attachments;
}

class TronCourseExam {
  const TronCourseExam({
    required this.id,
    required this.title,
    required this.startAt,
    required this.endAt,
    required this.status,
    this.score,
  });

  final int id;
  final String title;
  final double? score;
  final String startAt;
  final String endAt;
  final String status;
}

class TronCourseDiscussion {
  const TronCourseDiscussion({
    required this.id,
    required this.title,
    required this.description,
    required this.replies,
  });

  final String id;
  final String title;
  final String description;
  final int replies;
}

class TronCourseDetail {
  const TronCourseDetail({
    required this.chapters,
    required this.announcements,
    required this.homeworks,
    required this.modules,
    required this.exams,
    required this.discussions,
  });

  final List<TronCourseChapter> chapters;
  final List<TronCourseAnnouncement> announcements;
  final List<TronCourseHomework> homeworks;
  final Map<String, String> modules;
  final List<TronCourseExam> exams;
  final List<TronCourseDiscussion> discussions;
}

class TronCourseDetailApi {
  TronCourseDetailApi(this.client);

  final CasClient client;

  Future<TronCourseDetail> fetch(String courseId) async {
    // 五个接口互不依赖，并发请求（activity-reads 失败做局部降级，不影响主列表）
    final results = await Future.wait<Object>(<Future<Object>>[
      _activities(courseId),
      _modules(courseId),
      _bulletins(courseId),
      _exams(courseId),
      _activityReads(courseId),
    ]);
    final activities = results[0] as List<Map<String, dynamic>>;
    final modules = results[1] as Map<String, String>;
    final bulletins = results[2] as List<TronCourseAnnouncement>;
    final exams = results[3] as List<TronCourseExam>;
    final reads = results[4] as Map<int, ({bool submitted, double? score})>;

    final chapters = <TronCourseChapter>[];
    final homeworks = <TronCourseHomework>[];
    final discussions = <TronCourseDiscussion>[];
    for (final item in activities) {
      final type = (item['type'] ?? '').toString();
      final title = (item['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      if (type == 'forum') {
        discussions.add(
          TronCourseDiscussion(
            id: (item['id'] ?? '').toString(),
            title: title,
            description: _plain(_dataString(item, 'description')),
            replies: (item['forum_count'] as num?)?.toInt() ?? 0,
          ),
        );
        continue;
      }
      if (type == 'homework') {
        final id = int.tryParse((item['id'] ?? '').toString()) ?? 0;
        if (id > 0) {
          final read = reads[id];
          homeworks.add(
            TronCourseHomework(
              id: id,
              title: title,
              description: _plain(_dataString(item, 'description')),
              deadline: _date(_endTime(item)),
              submitted: read?.submitted ?? false,
              score: read?.score,
            ),
          );
        }
        continue;
      }
      if (type == 'exam') continue;
      final uploads = parseUploads(item['uploads']);
      chapters.add(
        TronCourseChapter(
          activityId: (item['id'] ?? '').toString(),
          moduleId: (item['module_id'] ?? '').toString(),
          title: title,
          typeLabel: _typeLabel(type),
          description: _plain(_dataString(item, 'description')),
          publishTime: _date(_dataString(item, 'publish_time')),
          uploadNames: uploads.map((e) => e.name).toList(),
          attachments: uploads,
        ),
      );
    }

    return TronCourseDetail(
      chapters: chapters,
      announcements: bulletins,
      homeworks: homeworks,
      modules: modules,
      exams: exams,
      discussions: discussions,
    );
  }

  Future<Map<String, dynamic>> _getJsonMap(Uri uri, String label) async {
    final Response<dynamic> response;
    try {
      response = await client.getApi(uri);
    } catch (e) {
      final isServer =
          e is DioException &&
          e.type == DioExceptionType.badResponse &&
          (e.response?.statusCode ?? 0) >= 500;
      throw AppException(
        isServer ? AppFailure.server : AppFailure.network,
        isServer ? '一网畅学服务暂时不可用，请稍后重试' : '$label拉取失败，请检查网络',
        e,
      );
    }
    final status = response.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '$label拉取失败（HTTP $status）');
    }
    final raw = (response.data ?? '').toString().trim();
    if (raw.startsWith('<')) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (!raw.startsWith('{')) {
      throw AppException(AppFailure.parse, '$label返回格式异常，请稍后重试');
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return decoded.cast<String, dynamic>();
    } catch (e) {
      throw AppException(AppFailure.parse, '$label数据解析失败，请稍后重试', e);
    }
    throw AppException(AppFailure.parse, '$label返回格式异常，请稍后重试');
  }

  Future<List<Map<String, dynamic>>> _activities(String courseId) async {
    final map = await _getJsonMap(
      Uri.parse('https://1906.usst.edu.cn/api/courses/$courseId/activities'),
      '课程活动',
    );
    return (map['activities'] as List<dynamic>? ?? <dynamic>[])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
  }

  /// 本人在该课程下的活动完成与得分快照（用于区分作业「已提交/已批阅」与「已逾期」）。
  Future<Map<int, ({bool submitted, double? score})>> _activityReads(
    String courseId,
  ) async {
    try {
      final response = await client.getApi(
        Uri.parse(
          'https://1906.usst.edu.cn/api/course/$courseId/activity-reads-for-user',
        ),
      );
      final map = _json(response.data);
      final list = map['activity_reads'] as List<dynamic>? ?? <dynamic>[];
      final out = <int, ({bool submitted, double? score})>{};
      for (final item in list) {
        if (item is! Map) continue;
        final m = item.cast<String, dynamic>();
        final activityId = (m['activity_id'] as num?)?.toInt() ?? 0;
        if (activityId <= 0) continue;
        final completeness = (m['completeness'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final data = m['data'] is Map
            ? (m['data'] as Map).cast<String, dynamic>()
            : const <String, dynamic>{};
        final actions = (data['actions'] as List<dynamic>? ?? const <dynamic>[])
            .map((e) => e.toString().toLowerCase())
            .toList();
        final score = (data['score'] as num?)?.toDouble();
        final submitted =
            completeness == 'full' ||
            actions.contains('submit') ||
            score != null;
        out[activityId] = (submitted: submitted, score: score);
      }
      return out;
    } catch (e) {
      // 有意的局部降级：拉不到完成记录只退回倒计时展示，不阻塞整页课程详情
      debugPrint('[course-detail] 活动完成记录拉取失败（不影响作业列表）: $e');
      return const <int, ({bool submitted, double? score})>{};
    }
  }

  Future<Map<String, String>> _modules(String courseId) async {
    final map = await _getJsonMap(
      Uri.parse('https://1906.usst.edu.cn/api/courses/$courseId/modules'),
      '课程章节模块',
    );
    final list = map['modules'] as List<dynamic>? ?? <dynamic>[];
    final out = <String, String>{};
    for (final item in list) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final id = (m['id'] ?? '').toString();
      final name = (m['name'] ?? '').toString().trim();
      if (id.isNotEmpty && name.isNotEmpty) out[id] = name;
    }
    return out;
  }

  /// 单个活动的详情 + 附件。
  Future<TronActivityDetail> fetchActivity(String activityId) async {
    final map = await _getJsonMap(
      Uri.parse('https://1906.usst.edu.cn/api/activities/$activityId'),
      '活动详情',
    );
    final attachments = parseUploads(map['uploads']);
    return TronActivityDetail(
      title: (map['title'] ?? '').toString().trim(),
      description: _plain(_dataString(map, 'description')),
      content: _plain(_dataString(map, 'content')),
      attachments: attachments,
    );
  }

  Future<List<TronCourseAnnouncement>> _bulletins(String courseId) async {
    final map = await _getJsonMap(
      Uri.parse('https://1906.usst.edu.cn/api/courses/$courseId/bulletins'),
      '课程公告',
    );
    final list = map['bulletins'] as List<dynamic>? ?? <dynamic>[];
    return list
        .whereType<Map>()
        .map((e) {
          final m = e.cast<String, dynamic>();
          return TronCourseAnnouncement(
            title: (m['title'] ?? '').toString().trim(),
            content: _plain((m['content'] ?? '').toString()),
            createdAt: _date((m['created_at'] ?? '').toString()),
            attachments: parseUploads(m['uploads']),
          );
        })
        .where((e) => e.title.isNotEmpty)
        .toList();
  }

  /// 解析活动 / 公告的 `uploads` 数组，保留 .rar 等普通文件，跳过已删除附件。
  static List<TronAttachment> parseUploads(dynamic raw) {
    final list = raw is List ? raw : const <dynamic>[];
    final out = <TronAttachment>[];
    for (final upload in list) {
      if (upload is! Map) continue;
      final m = upload.cast<String, dynamic>();
      if (m['deleted'] == true) continue;
      final id = int.tryParse('${m['id'] ?? ''}') ?? 0;
      final name = (m['name'] ?? m['file_name'] ?? '').toString().trim();
      if (id <= 0 || name.isEmpty) continue;
      out.add(
        TronAttachment(
          id: id,
          name: name,
          size: (m['size'] as num?)?.toInt() ?? 0,
        ),
      );
    }
    return out;
  }

  Future<List<TronCourseExam>> _exams(String courseId) async {
    final map = await _getJsonMap(
      Uri.parse('https://1906.usst.edu.cn/api/courses/$courseId/exams'),
      '课程考试',
    );
    final list = map['exams'] as List<dynamic>? ?? <dynamic>[];
    final seeds = <_ExamSeed>[];
    for (final item in list) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final id = (m['id'] as num?)?.toInt() ?? 0;
      if (id <= 0) continue;
      final title = (m['title'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final started = m['is_started'] == true;
      final closed = m['is_closed'] == true;
      seeds.add(
        _ExamSeed(
          id: id,
          title: title,
          startAt: _date((m['start_time'] ?? '').toString()),
          endAt: _date((m['end_time'] ?? '').toString()),
          status: closed ? '已结束' : (started ? '进行中' : '未开始'),
        ),
      );
    }
    // 分数是每场考试单独一个接口，并发拉，避免串行把整页首屏拖住。
    final scores = await mapWithConcurrency(seeds, (e) => _examScore(e.id));
    return <TronCourseExam>[
      for (var i = 0; i < seeds.length; i++)
        TronCourseExam(
          id: seeds[i].id,
          title: seeds[i].title,
          startAt: seeds[i].startAt,
          endAt: seeds[i].endAt,
          status: seeds[i].status,
          score: scores[i],
        ),
    ];
  }

  /// 单场考试的得分；没交卷 / 没批阅 / 接口失败都返回 null。
  Future<double?> _examScore(int examId) async {
    try {
      final response = await client.getApi(
        Uri.parse('https://1906.usst.edu.cn/api/exams/$examId/submissions'),
      );
      final raw = _json(response.data)['exam_score'];
      return raw is num ? raw.toDouble() : null;
    } catch (e) {
      // 有意的局部降级：单场考试分数失败不影响考试列表展示
      debugPrint('[course-detail] 考试分数拉取失败（不影响列表）: ${e.runtimeType}');
      return null;
    }
  }

  static Map<String, dynamic> _json(dynamic data) {
    try {
      final raw = (data ?? '').toString();
      if (!raw.trim().startsWith('{')) return <String, dynamic>{};
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static String _dataString(Map<String, dynamic> item, String key) {
    final data = item['data'];
    if (data is Map) return (data[key] ?? '').toString();
    return '';
  }

  /// 活动截止时间：列表接口里可能在顶层，也可能塞在 data 里。
  static String _endTime(Map<String, dynamic> item) {
    final top = (item['end_time'] ?? '').toString();
    if (top.isNotEmpty) return top;
    return _dataString(item, 'end_time');
  }

  static String _typeLabel(String type) {
    const labels = <String, String>{
      'material': '资料',
      'online_video': '视频',
      'page': '页面',
      'slide': '微课',
      'web_link': '链接',
      'live': '直播',
      'questionnaire': '问卷',
    };
    return labels[type] ?? '内容';
  }

  static String _plain(String html) {
    return html
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static String _date(String raw) {
    if (raw.isEmpty) return '';
    final parsed = DateTime.tryParse(raw);
    if (parsed == null) return raw;
    final local = parsed.toLocal();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

/// 考试列表的中间数据：分数要单独请求，先攒起来再并发拉。
class _ExamSeed {
  const _ExamSeed({
    required this.id,
    required this.title,
    required this.startAt,
    required this.endAt,
    required this.status,
  });

  final int id;
  final String title;
  final String startAt;
  final String endAt;
  final String status;
}
