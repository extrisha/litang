import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../auth/jwgl_auth.dart';
import '../cache_store.dart';
import 'forum_models.dart';

/// 外部评价表单跳转与静态评价库配置。
class ForumFormConfig {
  const ForumFormConfig({
    this.feedUrl = 'https://forum.sawayaka516.top/forum.json',
    this.courseFormUrl =
        'https://my.feishu.cn/share/base/form/shrcnJuPShC0y6FVoqXVtJrW6bf',
    this.canteenFormUrl =
        'https://my.feishu.cn/share/base/form/shrcnvc89sSI3YcKD2M5AoePppb',
    this.courseTitleKey = 'prefill_课程名称',
    this.teacherKey = 'prefill_任课教师',
    this.courseCodeKey = 'prefill_课程号',
    this.campusKey = 'prefill_校区',
    this.canteenKey = 'prefill_食堂',
    this.stallKey = 'prefill_窗口名称',
    this.tokenKey = 'prefill_校内校验码',
  });

  static const ForumFormConfig defaults = ForumFormConfig();

  /// 静态评价库拉取地址
  final String feedUrl;

  final String courseFormUrl;
  final String canteenFormUrl;

  final String courseTitleKey;
  final String teacherKey;
  final String courseCodeKey;
  final String campusKey;
  final String canteenKey;
  final String stallKey;
  final String tokenKey;

  bool urlConfiguredFor(ForumCategory category) {
    final url = category == ForumCategory.course ? courseFormUrl : canteenFormUrl;
    return url.trim().isNotEmpty;
  }
}

/// 表单预填目标。
@immutable
class ForumFormTarget {
  const ForumFormTarget({
    required this.category,
    required this.targetKey,
    required this.title,
    this.teacher = '',
    this.courseCode = '',
    this.campus = '',
    this.canteenName = '',
  });

  factory ForumFormTarget.fromSubject(ForumSubject subject) {
    return ForumFormTarget(
      category: subject.category,
      targetKey: subject.targetKey,
      title: subject.title,
      teacher: subject.teacher,
      courseCode: subject.courseCode,
      campus: subject.campus,
      canteenName: subject.canteenName,
    );
  }

  final ForumCategory category;
  final String targetKey;
  final String title;
  final String teacher;
  final String courseCode;
  final String campus;
  final String canteenName;
}

/// 表单链接构造与匿名指纹工具。
class ForumFormHelper {
  ForumFormHelper._();

  static const String _fpSalt = 'usst_forum_fp_v1';
  static const String _sigSalt = 'usst_forum_sig_v1';

  /// 生成不可逆的校内匿名指纹（仅在同一学号下稳定，无法反推学号）。
  static String buildFingerprint(String studentId) {
    final clean = studentId.trim();
    if (clean.isEmpty) return 'guest';
    final digest = sha256.convert(utf8.encode('$_fpSalt:$clean')).toString();
    return digest.substring(0, 10);
  }

  /// 生成「匿名指纹-校验签名」，用于清洗脚本识别合法投稿与同人同对象去重。
  static String buildVerificationToken({
    required String studentId,
    required String targetKey,
  }) {
    final fp = buildFingerprint(studentId);
    if (fp == 'guest') return 'guest-00000000';
    final sig = sha256
        .convert(utf8.encode('$fp:${targetKey.trim()}:$_sigSalt'))
        .toString()
        .substring(0, 8);
    return '$fp-$sig';
  }

  /// 获取当前登录学号对应的匿名校验码。
  static String currentTokenFor(String targetKey, {String? studentIdOverride}) {
    final id = studentIdOverride ?? JwglAuth.instance.activeAccount;
    return buildVerificationToken(studentId: id, targetKey: targetKey);
  }

  /// 构建预填参数 Map（便于 URL 拼接或预览展示）。
  static Map<String, String> buildPrefillParams({
    required ForumFormTarget target,
    required String token,
    ForumFormConfig config = ForumFormConfig.defaults,
  }) {
    final params = <String, String>{};
    if (target.category == ForumCategory.course) {
      if (target.title.trim().isNotEmpty) {
        params[config.courseTitleKey] = target.title.trim();
      }
      if (target.teacher.trim().isNotEmpty) {
        params[config.teacherKey] = target.teacher.trim();
      }
      if (target.courseCode.trim().isNotEmpty) {
        params[config.courseCodeKey] = target.courseCode.trim();
      }
    } else {
      if (target.campus.trim().isNotEmpty) {
        params[config.campusKey] = target.campus.trim();
      }
      if (target.canteenName.trim().isNotEmpty) {
        params[config.canteenKey] = target.canteenName.trim();
      }
      if (target.title.trim().isNotEmpty) {
        params[config.stallKey] = target.title.trim();
      }
    }
    params[config.tokenKey] = token;
    return params;
  }

  /// 拼接带预填参数的完整表单 Uri；未配置基础链接时返回 null。
  static Uri? buildFormUri({
    required ForumFormTarget target,
    required String token,
    ForumFormConfig config = ForumFormConfig.defaults,
  }) {
    final base = target.category == ForumCategory.course
        ? config.courseFormUrl.trim()
        : config.canteenFormUrl.trim();
    if (base.isEmpty) return null;
    final parsed = Uri.tryParse(base);
    if (parsed == null) return null;
    final params = buildPrefillParams(
      target: target,
      token: token,
      config: config,
    );
    return parsed.replace(
      queryParameters: <String, String>{
        ...parsed.queryParameters,
        ...params,
      },
    );
  }
}

/// 客户端本地防重记录：记住用户已跳转评价过的对象，避免手抖重复提交。
class ForumSubmitHistory {
  ForumSubmitHistory({this.persist = true});

  static final ForumSubmitHistory instance = ForumSubmitHistory();
  static const String _cacheKey = 'forum_submitted_targets_v1';

  final bool persist;
  final Map<String, DateTime> _records = <String, DateTime>{};
  bool _loaded = false;

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    if (!persist) return;
    try {
      final entry = await CacheStore.read(_cacheKey);
      final data = entry?.data;
      if (data is Map) {
        for (final e in data.entries) {
          final ts = DateTime.tryParse('${e.value}');
          if (ts != null) {
            _records['${e.key}'] = ts;
          }
        }
      }
    } catch (_) {
      // 读缓存失败不影响主流程
    }
  }

  Future<bool> hasSubmitted(String targetKey) async {
    await _ensureLoaded();
    return _records.containsKey(targetKey);
  }

  Future<DateTime?> submittedAt(String targetKey) async {
    await _ensureLoaded();
    return _records[targetKey];
  }

  Future<void> markSubmitted(String targetKey) async {
    await _ensureLoaded();
    _records[targetKey] = DateTime.now();
    if (!persist) return;
    try {
      await CacheStore.write(
        _cacheKey,
        <String, String>{
          for (final e in _records.entries) e.key: e.value.toIso8601String(),
        },
      );
    } catch (_) {
      // ignore
    }
  }

  @visibleForTesting
  Future<void> clear() async {
    _records.clear();
    _loaded = true;
    if (!persist) return;
    try {
      await CacheStore.remove(_cacheKey);
    } catch (_) {
      // ignore
    }
  }
}
