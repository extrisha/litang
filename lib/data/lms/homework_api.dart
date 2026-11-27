import 'dart:convert';

import 'package:dio/dio.dart';

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../attachment_cache.dart';
import '../date_format.dart';
import '../file_size.dart';
import '../http/api_client.dart';
import '../http/cancel_token.dart';
import '../http/dio_cancel.dart';
import '../upload_file.dart';

class HomeworkAttachment {
  const HomeworkAttachment({
    required this.id,
    required this.name,
    required this.size,
  });

  final int id;
  final String name;
  final int size;

  String get sizeLabel => FileSizeFmt.format(size);
}

class HomeworkDetail {
  const HomeworkDetail({
    required this.title,
    required this.description,
    required this.deadline,
    required this.closed,
    required this.submitted,
    required this.typeLabel,
    required this.attachments,
    this.courseId = 0,
  });

  final String title;
  final String description;
  final DateTime? deadline;
  final bool closed;
  final bool submitted;
  final String typeLabel;
  final List<HomeworkAttachment> attachments;
  final int courseId;

  static int _asInt(Object? value, [int fallback = 0]) {
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value.trim()) ?? fallback;
    return fallback;
  }

  static double? _asDouble(Object? value) {
    if (value is num) return value.isFinite ? value.toDouble() : null;
    if (value is String) return double.tryParse(value.trim());
    return null;
  }

  static HomeworkDetail? fromJson(Map<String, dynamic> json) {
    final title = (json['title'] ?? '').toString().trim();
    if (title.isEmpty) {
      return null;
    }
    final rawData = json['data'];
    final data = rawData is Map
        ? rawData.cast<String, dynamic>()
        : const <String, dynamic>{};
    final rawUploads = json['uploads'];
    final uploads = rawUploads is List ? rawUploads : const <dynamic>[];
    final attachments = <HomeworkAttachment>[];
    for (final item in uploads) {
      if (item is Map) {
        final map = item.cast<String, dynamic>();
        final name = (map['name'] ?? '').toString().trim();
        if (name.isNotEmpty) {
          attachments.add(
            HomeworkAttachment(
              id: _asInt(map['id']),
              name: name,
              size: _asInt(map['size']),
            ),
          );
        }
      }
    }
    final type = (data['homework_type'] ?? '').toString();
    final submitCount = _asInt(json['user_submit_count']);
    return HomeworkDetail(
      title: title,
      description: _stripHtml((data['description'] ?? '').toString()),
      deadline: DateTime.tryParse((json['end_time'] ?? '').toString())
          ?.toLocal(),
      closed: json['is_closed'] == true,
      submitted: submitCount > 0,
      typeLabel: switch (type) {
        'file_upload' => '文件作业',
        'text' => '文字作业',
        'online' => '在线作业',
        _ => '作业',
      },
      attachments: attachments,
      courseId: _asInt(json['course_id']),
    );
  }

  static String _stripHtml(String raw) {
    if (raw.isEmpty) {
      return '';
    }
    return raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }
}

/// 我的一次作业提交记录。
class HomeworkSubmission {
  const HomeworkSubmission({
    required this.id,
    required this.activityId,
    required this.createdAt,
    required this.score,
    required this.comment,
    required this.attachments,
  });

  final int id;
  final int activityId;
  final String createdAt;
  final double? score;
  final String comment;
  final List<HomeworkAttachment> attachments;
}

/// 要提交的作业文件。
typedef HomeworkFile = UploadFile;

class HomeworkApi {
  HomeworkApi(this.client);

  final CasClient client;

  String attachmentKey(int uploadId, {int size = 0}) => AttachmentCache.key(
    source: 'tronclass',
    account: client.studentId ?? '',
    attachmentId: '$uploadId',
    version: '$size',
  );

  Future<String> cachedAttachment(int uploadId, String name, {int size = 0}) =>
      AttachmentCache.download(
        key: attachmentKey(uploadId, size: size),
        name: name,
        receive: (path, token) => client.downloadFile(
          Uri.parse(
            'https://1906.usst.edu.cn/api/uploads/$uploadId/blob?preview=true',
          ),
          path,
          cancelToken: token,
        ),
      );

  /// 直接下载附件二进制（PDF 预览用）。
  Future<List<int>> fetchBlob(int uploadId) {
    return client.downloadBytes(
      Uri.parse(
        'https://1906.usst.edu.cn/api/uploads/$uploadId/blob?preview=true',
      ),
    );
  }

  /// 一网畅学作业提交：先申请上传地址，PUT 文件，再创建 submission。
  Future<void> submitHomework(
    int activityId,
    List<HomeworkFile> files, {
    String comment = '',
    RequestCancelToken? cancelToken,
    void Function(double)? onProgress,
    void Function()? onSubmitting,
  }) async {
    await UploadFile.validateAll(files);
    final uploadIds = <int>[];
    final total = files.fold<int>(0, (sum, file) => sum + file.length);
    var sent = 0;
    for (final file in files) {
      cancelToken?.throwIfCancelled();
      final create = await client.sendJson(
        Uri.parse('https://1906.usst.edu.cn/api/uploads'),
        data: <String, dynamic>{
          'name': file.name,
          'size': file.length,
          'parent_type': null,
          'parent_id': 0,
          'is_scorm': false,
          'is_wmpkg': false,
        },
      );
      final raw = create.data ?? '';
      Map<String, dynamic>? map;
      try {
        map = jsonDecode(raw) as Map<String, dynamic>?;
      } catch (_) {
        map = null;
      }
      final uploadUrl = (map?['upload_url'] ?? '').toString();
      final id = (map?['id'] as num?)?.toInt();
      if (map == null || uploadUrl.isEmpty || id == null) {
        throw const AppException(AppFailure.server, '申请上传地址失败，请稍后重试');
      }
      final target = Uri.parse(uploadUrl).isAbsolute
          ? Uri.parse(uploadUrl)
          : Uri.parse('https://1906.usst.edu.cn$uploadUrl');
      // 上传走全局长耗时档（connect 15s / receive 120s），Cookie 由拦截器按
      // host 注入——这里原本自己建了一个 Dio 再手动拼 Cookie 头
      final dio = ApiClient.scoped(
        cookieFor: (uri) => client.jar.headerFor(uri),
        longRunning: true,
      );
      final Response<dynamic> response;
      try {
        response = await withDioCancel(
          cancelToken,
          (dioToken) => dio.putUri<dynamic>(
            target,
            data: FormData.fromMap(<String, dynamic>{'file': file.multipart()}),
            cancelToken: dioToken,
            onSendProgress: (current, count) {
              if (count > 0 && total > 0) {
                onProgress?.call(
                  (sent + file.length * (current / count).clamp(0, 1)) / total,
                );
              }
            },
          ),
        );
      } catch (e) {
        if (e is RequestCancelledException || e is AppException) rethrow;
        throw _mapDioError(e, '文件上传失败，请检查网络后重试');
      } finally {
        dio.close();
      }
      final uploadStatus = response.statusCode ?? 0;
      if (uploadStatus == 401 || uploadStatus == 403) {
        throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后提交');
      }
      if (uploadStatus >= 400) {
        throw const AppException(AppFailure.server, '文件上传失败，请稍后重试');
      }
      uploadIds.add(id);
      sent += file.length;
    }

    cancelToken?.throwIfCancelled();
    onSubmitting?.call();
    final Response<String> submit;
    try {
      submit = await client.sendJson(
        Uri.parse(
          'https://1906.usst.edu.cn/api/course/activities/$activityId/submissions',
        ),
        data: <String, dynamic>{
          'comment': comment,
          'uploads': uploadIds,
          'slides': <dynamic>[],
          'is_draft': false,
        },
      );
    } catch (e) {
      if (e is AppException) rethrow;
      throw _mapDioError(e, '作业提交失败，请检查网络后重试');
    }
    final submitStatus = submit.statusCode ?? 0;
    if (submitStatus == 401 || submitStatus == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后提交');
    }
    if (submitStatus >= 400) {
      throw const AppException(AppFailure.server, '作业提交失败，请稍后重试');
    }
  }

  static AppException _mapDioError(Object e, String message) {
    if (e is DioException &&
        e.type == DioExceptionType.badResponse &&
        (e.response?.statusCode ?? 0) >= 500) {
      return AppException(AppFailure.server, '一网畅学服务暂时不可用，请稍后重试', e);
    }
    return AppException(AppFailure.network, message, e);
  }

  /// 我在某门课里的全部提交记录（用来回看交过什么）。
  ///
  /// 一网畅学没有「按活动查我的提交」的接口，只有按课程列全部提交：
  /// `GET /api/course/{courseId}/submissions?fields=...`，
  /// 拿到后按 activity_id 过滤即可。
  Future<List<HomeworkSubmission>> fetchSubmissions(int courseId) async {
    final Response<dynamic> resp;
    try {
      resp = await client.getApi(
        Uri.parse(
          'https://1906.usst.edu.cn/api/course/$courseId/submissions'
          '?fields=id,activity_id,created_at,score,comment,uploads',
        ),
      );
    } catch (e) {
      throw _mapDioError(e, '提交记录拉取失败，请检查网络');
    }
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '提交记录拉取失败（HTTP $status）');
    }
    final raw = (resp.data ?? '').toString();
    if (!raw.trimLeft().startsWith('{')) {
      // 拿到 HTML（登录页）而不是 JSON：这说明会话失效，不是「没有提交记录」
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw AppException(AppFailure.parse, '提交记录解析失败，请稍后重试', e);
    }
    if (decoded is! Map) {
      throw const AppException(AppFailure.parse, '提交记录格式异常，请稍后重试');
    }
    final rawList = decoded['submissions'];
    final list = rawList is List ? rawList : const <dynamic>[];
    final out = <HomeworkSubmission>[];
    for (final item in list) {
      if (item is! Map) continue;
      final m = item.cast<String, dynamic>();
      final uploads = <HomeworkAttachment>[];
      final rawItemUploads = m['uploads'];
      for (final u
          in (rawItemUploads is List ? rawItemUploads : const <dynamic>[])) {
        if (u is! Map) continue;
        final um = u.cast<String, dynamic>();
        final name = (um['name'] ?? '').toString().trim();
        if (name.isEmpty) continue;
        uploads.add(
          HomeworkAttachment(
            id: HomeworkDetail._asInt(um['id']),
            name: name,
            size: HomeworkDetail._asInt(um['size']),
          ),
        );
      }
      out.add(
        HomeworkSubmission(
          id: HomeworkDetail._asInt(m['id']),
          activityId: HomeworkDetail._asInt(m['activity_id']),
          createdAt: _formatTime(m['created_at']),
          score: HomeworkDetail._asDouble(m['score']),
          comment: (m['comment'] ?? '').toString().trim(),
          attachments: uploads,
        ),
      );
    }
    return out;
  }

  static String _formatTime(Object? raw) {
    final text = (raw ?? '').toString();
    if (text.isEmpty) return '';
    final parsed = DateTime.tryParse(text);
    if (parsed == null) return text;
    return DateFmt.ymdHm(parsed.toLocal());
  }

  Future<HomeworkDetail> fetch(int activityId) async {
    final Response<String> resp;
    try {
      resp = await client.getApi(
        Uri.parse('https://1906.usst.edu.cn/api/activities/$activityId'),
      );
    } catch (e) {
      throw _mapDioError(e, '作业详情拉取失败，请检查网络');
    }
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (status < 200 || status >= 300) {
      throw AppException(AppFailure.server, '作业详情拉取失败（HTTP $status）');
    }
    final raw = resp.data ?? '';
    final trimmed = raw.trimLeft();
    if (trimmed.startsWith('<')) {
      throw const AppException(AppFailure.auth, '一网畅学登录已失效，请重新登录后重试');
    }
    if (!trimmed.startsWith('{')) {
      throw const AppException(AppFailure.parse, '作业详情接口返回异常，请稍后重试');
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw AppException(AppFailure.parse, '作业详情解析失败，请稍后重试', e);
    }
    if (decoded is! Map<String, dynamic>) {
      throw const AppException(AppFailure.parse, '作业详情接口返回异常，请稍后重试');
    }
    final detail = HomeworkDetail.fromJson(decoded);
    if (detail == null) {
      throw const AppException(AppFailure.server, '作业不存在或已被删除');
    }
    return detail;
  }
}
