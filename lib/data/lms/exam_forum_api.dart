import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;

import '../app_exception.dart';
import '../auth/cas_client.dart';

/// 一条考试提交记录。
class TronExamSubmission {
  const TronExamSubmission({
    required this.score,
    required this.submittedAt,
    required this.methodText,
  });

  final double? score;
  final String submittedAt;
  final String methodText;
}

/// 一网畅学考试详情。
class TronExamDetail {
  const TronExamDetail({
    required this.title,
    required this.description,
    required this.startAt,
    required this.endAt,
    required this.closed,
    required this.started,
    required this.subjectsCount,
    required this.totalPoints,
    required this.submitTimes,
    required this.submittedTimes,
    required this.score,
    required this.submissions,
    this.courseId = 0,
  });

  final String title;
  final String description;
  final String startAt;
  final String endAt;
  final bool closed;
  final bool started;
  final int subjectsCount;
  final double? totalPoints;
  final int submitTimes;
  final int submittedTimes;
  final int courseId;

  /// 我的得分（最高分口径）；没交卷时为 null。
  final double? score;
  final List<TronExamSubmission> submissions;

  String get status => closed ? '已结束' : (started ? '进行中' : '未开始');
}

/// 讨论区里的一条回复。
class TronForumReply {
  const TronForumReply({
    required this.author,
    required this.content,
    required this.createdAt,
  });

  final String author;
  final String content;
  final String createdAt;
}

/// 讨论区里的一个话题。
class TronForumTopic {
  const TronForumTopic({
    required this.id,
    required this.title,
    required this.content,
    required this.author,
    required this.authorId,
    required this.createdAt,
    required this.likeCount,
    required this.replies,
  });

  final String id;
  final String title;
  final String content;
  final String author;

  /// 发言人的用户 id，用来筛「仅我的发言」。
  final String authorId;
  final String createdAt;
  final int likeCount;
  final List<TronForumReply> replies;
}

/// 考试详情 / 讨论话题的接口。
class TronExamForumApi {
  TronExamForumApi(this.client);

  final CasClient client;

  static const String _base = 'https://1906.usst.edu.cn';

  static AppException _mapDioError(Object e, String message) {
    if (e is DioException &&
        e.type == DioExceptionType.badResponse &&
        (e.response?.statusCode ?? 0) >= 500) {
      return AppException(AppFailure.server, '一网畅学服务暂时不可用，请稍后重试', e);
    }
    return AppException(AppFailure.network, message, e);
  }

  static void _checkResponseStatus(Response<dynamic> resp, String label) {
    final code = resp.statusCode ?? 0;
    if (code == 401 || code == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (code < 200 || code >= 300) {
      throw AppException(AppFailure.server, '$label失败（HTTP $code）');
    }
  }

  /// 考试详情：元信息来自 /api/exams/{id}，得分与提交记录来自 submissions。
  Future<TronExamDetail> fetchExam(int examId) async {
    final Response<dynamic> examResp;
    try {
      examResp = await client.getApi(Uri.parse('$_base/api/exams/$examId'));
    } catch (e) {
      throw _mapDioError(e, '考试详情拉取失败，请检查网络');
    }
    _checkResponseStatus(examResp, '考试详情拉取');
    final exam = _json(examResp.data);
    if (exam.isEmpty) {
      // 拿到的是 HTML（登录页）或空响应，不能当成「考试不存在」
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    // 分数接口失败不影响基本信息展示（有意的局部降级）
    var scoreMap = <String, dynamic>{};
    try {
      final resp = await client.getApi(
        Uri.parse('$_base/api/exams/$examId/submissions'),
      );
      scoreMap = _json(resp.data);
    } catch (e) {
      debugPrint('[exam] 分数拉取失败（不影响详情）: $e');
      scoreMap = <String, dynamic>{};
    }
    final detail = parseExam(exam, scores: scoreMap);
    if (detail == null) {
      // 连标题都没有：不是"这场考试没有信息"，而是解析不出来
      throw const AppException(AppFailure.parse, '考试详情解析失败，请稍后重试');
    }
    return detail;
  }

  /// 纯解析（不抛、不碰网络）：空/畸形输入返回 null 或退化值。
  ///
  /// 抽出来是为了能单独测：以前解析写在 `fetchExam` 里，只能整条请求一起测，
  /// 于是"字段缺一半会不会崩"从来没人验过。
  static TronExamDetail? parseExam(
    Map<String, dynamic> exam, {
    Map<String, dynamic> scores = const <String, dynamic>{},
  }) {
    final title = (exam['title'] ?? '').toString().trim();
    final courseId = _int(exam['course_id']);
    if (title.isEmpty && courseId == 0) return null;
    return TronExamDetail(
      title: title,
      description: _plain((exam['description'] ?? '').toString()),
      startAt: _date((exam['start_time'] ?? '').toString()),
      endAt: _date((exam['end_time'] ?? '').toString()),
      closed: _flag(exam['is_closed']),
      started: _flag(exam['is_started']),
      subjectsCount: _int(exam['subjects_count']),
      totalPoints: _double(exam['total_points']),
      submitTimes: _int(exam['submit_times']),
      submittedTimes: _int(exam['submitted_times']),
      score: _double(scores['exam_score']),
      submissions: parseSubmissions(scores),
      courseId: courseId,
    );
  }

  /// 提交记录解析：非列表 / 元素不是 Map / 内容为空都跳过，不抛。
  static List<TronExamSubmission> parseSubmissions(
    Map<String, dynamic> scores,
  ) {
    final raw = scores['submissions'];
    if (raw is! List) return const <TronExamSubmission>[];
    final out = <TronExamSubmission>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final submitted = (m['submitted_at'] ?? m['created_at'] ?? '').toString();
      out.add(
        TronExamSubmission(
          score: _double(m['score']),
          submittedAt: _date(submitted),
          methodText: (m['submit_method_text'] ?? '').toString(),
        ),
      );
    }
    return out;
  }

  /// 讨论区的全部话题（含回复）。
  Future<List<TronForumTopic>> fetchForumTopics(String activityId) async {
    final Response<dynamic> resp;
    try {
      resp = await client.getApi(
        Uri.parse('$_base/api/activities/$activityId/topics'),
      );
    } catch (e) {
      throw _mapDioError(e, '讨论区加载失败，请检查网络');
    }
    _checkResponseStatus(resp, '讨论区加载');
    final map = _json(resp.data);
    if (map.isEmpty) {
      // 空响应/HTML 登录页：不是"还没有人发帖"
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    final rawTopics = map['topics'];
    final list = rawTopics is List ? rawTopics : const <dynamic>[];
    final out = <TronForumTopic>[];
    for (final item in list) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final author = ((m['created_by'] as Map?)?['name'] ?? '')
          .toString()
          .trim();
      final authorId = ((m['created_by'] as Map?)?['id'] ?? '').toString();
      out.add(
        TronForumTopic(
          id: (m['id'] ?? '').toString(),
          title: (m['title'] ?? '').toString().trim(),
          content: _plain((m['content'] ?? '').toString()),
          author: author,
          authorId: authorId,
          createdAt: _date((m['created_at'] ?? '').toString()),
          likeCount: (m['like_count'] as num?)?.toInt() ?? 0,
          replies: _parseReplies(m['replies']),
        ),
      );
    }
    return out;
  }

  String? _uidCache;

  /// 当前登录用户的 id（「仅我的发言」筛选要用）。
  Future<String> currentUserId() async {
    final cached = _uidCache;
    if (cached != null) return cached;
    try {
      final resp = await client.getApi(Uri.parse('$_base/user/index'));
      final uid =
          RegExp(r'id="userId"[^>]*value="([^"]+)"')
              .firstMatch(resp.data ?? '')
              ?.group(1) ??
          '';
      _uidCache = uid;
      return uid;
    } catch (e) {
      // 拿不到 uid 只影响「仅我的发言」筛选，退回显示全部
      debugPrint('[exam] 取当前用户 id 失败: $e');
      return '';
    }
  }

  /// 发一条新话题。
  ///
  /// 学习通发帖不是往活动路径 POST，而是 `POST /api/topics`，
  /// 并且必须带 `category_id`——分类要先从
  /// `GET /api/courses/{courseId}/topic-categories` 里按活动 id 查出来。
  Future<void> createTopic({
    required String courseId,
    required String activityId,
    required String title,
    required String content,
  }) async {
    final categoryId = await _categoryIdFor(courseId, activityId);
    if (categoryId == null) {
      // 抛 AppException 而不是裸 Exception：页面只认它的 message，
      // 裸 Exception 到了 UI 只能显示一句"操作失败"。
      throw const AppException(AppFailure.parse, '没有找到这个讨论的分类，请到网页端发言');
    }
    final Response<dynamic> resp;
    try {
      resp = await client.sendJson(
        Uri.parse('$_base/api/topics'),
        data: <String, dynamic>{
          'category_id': categoryId,
          'title': title,
          'content': content,
        },
      );
    } catch (e) {
      throw _mapDioError(e, '发言失败，请检查网络后重试');
    }
    final code = resp.statusCode ?? 0;
    if (code == 401 || code == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后发言');
    }
    if (code < 200 || code >= 300) {
      throw AppException(AppFailure.server, '发言失败（HTTP $code）');
    }
  }

  Future<int?> _categoryIdFor(String courseId, String activityId) async {
    final Response<String> resp;
    try {
      resp = await client.getApi(
        Uri.parse('$_base/api/courses/$courseId/topic-categories'),
      );
    } catch (e) {
      throw _mapDioError(e, '讨论分类拉取失败，请检查网络');
    }
    _checkResponseStatus(resp, '讨论分类拉取');
    final map = _json(resp.data);
    if (map.isEmpty) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    final rawCats = map['topic_categories'];
    for (final item in (rawCats is List ? rawCats : const <dynamic>[])) {
      if (item is! Map) continue;
      final activity = item['activity'];
      if (activity is! Map) continue;
      if ('${activity['id']}' != activityId) continue;
      final raw = item['id'];
      return raw is num ? raw.toInt() : int.tryParse('$raw');
    }
    return null;
  }

  static List<TronForumReply> _parseReplies(Object? raw) {
    if (raw is! List) return const <TronForumReply>[];
    final out = <TronForumReply>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final content = _plain((m['content'] ?? '').toString());
      if (content.isEmpty) continue;
      out.add(
        TronForumReply(
          author: ((m['created_by'] as Map?)?['name'] ?? '').toString().trim(),
          content: content,
          createdAt: _date((m['created_at'] ?? '').toString()),
        ),
      );
    }
    return out;
  }

  static Map<String, dynamic> _json(String? raw) {
    final text = (raw ?? '').trim();
    if (!text.startsWith('{')) return <String, dynamic>{};
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static double? _double(Object? value) {
    if (value is num) return value.toDouble();
    return double.tryParse('${value ?? ''}');
  }

  /// 整数：接受 num、数字字符串，其余退化到 0。
  ///
  /// 必须自己转：服务端偶尔把 `subjects_count` / `course_id` 给成字符串，
  /// 直接 `as num?` 会抛 `type 'String' is not a subtype of type 'num?'`，
  /// 整个考试详情页白屏。
  static int _int(Object? value, {int fallback = 0}) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  /// 布尔：接受 true / "true" / 1 / "1"。
  static bool _flag(Object? value) =>
      value == true || value == 1 || value == 'true' || value == '1';

  static String _plain(String html) {
    if (html.isEmpty) return '';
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
