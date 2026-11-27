import 'dart:async';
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
    this.termKey = 'prefill_学期',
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
  final String termKey;
  final String campusKey;
  final String canteenKey;
  final String stallKey;
  final String tokenKey;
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
    this.courseKind = '',
    this.credit = '',
    this.term = '',
    this.termLabel = '',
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
  final String courseKind;
  final String credit;
  final String term;
  final String termLabel;
  final String campus;
  final String canteenName;
}

/// 表单链接构造与匿名指纹工具。
class ForumFormHelper {
  ForumFormHelper._();

  static const String _fpSalt = String.fromEnvironment(
    'FORUM_FP_SALT',
    defaultValue: 'usst_forum_fp_v2',
  );
  static const String _sigSalt = String.fromEnvironment(
    'FORUM_SIG_SALT',
    defaultValue: 'usst_forum_sig_v2',
  );
  static const int _stretchRounds = 1024;

  /// 规范化 targetKey：统一小写并将空白字符、常见教师分隔符与连续下划线折叠为单个 `_`，
  /// 避免教务数据或飞书表单中大小写、空格、顿号/逗号差异导致验签失败。
  static String canonicalTargetKey(String targetKey) {
    final trimmed = targetKey.trim().toLowerCase();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAll(RegExp(r'[\s,，;；、_]+'), '_');
  }

  static String _hmacHex(String secret, String message) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    return hmac.convert(utf8.encode(message)).toString();
  }

  static String _stretchedHmacHex(String secret, String message) {
    final hmac = Hmac(sha256, utf8.encode(secret));
    var digest = hmac.convert(utf8.encode(message));
    for (var i = 1; i < _stretchRounds; i++) {
      digest = hmac.convert(digest.bytes);
    }
    return digest.toString();
  }

  /// 生成不可逆的校内匿名指纹（按学号 + 目标对象隔离，同一人评不同对象彼此不可关联）。
  static String buildFingerprint(String studentId, {String targetKey = ''}) {
    final clean = studentId.trim();
    if (clean.isEmpty) return 'guest';
    final canonTarget = canonicalTargetKey(targetKey);
    final payload = canonTarget.isEmpty ? clean : '$clean|$canonTarget';
    return _stretchedHmacHex(_fpSalt, payload).substring(0, 10);
  }

  /// 生成「匿名指纹-校验签名」，用于清洗脚本识别合法投稿与同人同对象去重。
  static String buildVerificationToken({
    required String studentId,
    required String targetKey,
  }) {
    final canonKey = canonicalTargetKey(targetKey);
    final fp = buildFingerprint(studentId, targetKey: canonKey);
    if (fp == 'guest') return 'guest-00000000';
    final sig = _hmacHex(_sigSalt, '$fp|$canonKey').substring(0, 8);
    return '$fp-$sig';
  }

  /// 生成用于本地防重记录的脱敏 targetKey 哈希（不落盘明文课程名/窗口名）。
  static String hashTargetKey(String targetKey) => _hmacHex(
    _sigSalt,
    'history:${canonicalTargetKey(targetKey)}',
  ).substring(0, 16);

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
      if (target.term.trim().isNotEmpty) {
        params[config.termKey] = target.term.trim();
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
      queryParameters: <String, String>{...parsed.queryParameters, ...params},
    );
  }
}

/// 客户端本地防重记录：基于统一缓存层 [CacheStore] 保存脱敏哈希键值，按账号隔离，
/// 避免设备磁盘留存明文选课与点评轨迹，并在「清理缓存」时同步清除。
class ForumSubmitHistory {
  ForumSubmitHistory({this.persist = true});

  static final ForumSubmitHistory instance = ForumSubmitHistory();
  static const String _cacheKey = 'forum_submitted_targets_v2';
  static const String _legacyCacheKey = 'forum_submitted_targets_v1';

  final bool persist;
  final Map<String, String> _records = <String, String>{};
  bool _legacyCleaned = false;

  static String _entryKey({
    required String targetKey,
    required String studentId,
  }) {
    final targetHash = ForumFormHelper.hashTargetKey(targetKey);
    final cleanId = studentId.trim();
    final ownerHash = cleanId.isEmpty
        ? 'anon'
        : ForumFormHelper.buildFingerprint(cleanId, targetKey: targetKey);
    return '$ownerHash:$targetHash';
  }

  Future<Map<String, String>> _readAll() async {
    if (!persist) return _records;
    if (!_legacyCleaned) {
      _legacyCleaned = true;
      unawaited(CacheStore.remove(_legacyCacheKey));
    }
    final result = <String, String>{};
    try {
      final entry = await CacheStore.read(_cacheKey);
      final data = entry?.data;
      if (data is Map) {
        for (final e in data.entries) {
          final ts = DateTime.tryParse('${e.value}');
          if (ts != null) {
            result['${e.key}'] = '${e.value}';
          }
        }
      }
    } catch (e) {
      // 读缓存失败不影响主流程
      debugPrint('[forum] 读取提交防重记录失败: ${e.runtimeType}');
    }
    return result;
  }

  Future<bool> hasSubmitted(String targetKey, {String? studentId}) async {
    final records = await _readAll();
    final effectiveId = (studentId ?? JwglAuth.instance.activeAccount).trim();
    final targetHash = ForumFormHelper.hashTargetKey(targetKey);
    if (effectiveId.isNotEmpty) {
      final key = _entryKey(targetKey: targetKey, studentId: effectiveId);
      return records.containsKey(key) ||
          records.containsKey('anon:$targetHash');
    }
    return records.containsKey('anon:$targetHash') ||
        records.keys.any((k) => k.endsWith(':$targetHash'));
  }

  Future<void> markSubmitted(String targetKey, {String? studentId}) async {
    final records = await _readAll();
    final effectiveId = (studentId ?? JwglAuth.instance.activeAccount).trim();
    final key = _entryKey(targetKey: targetKey, studentId: effectiveId);
    records[key] = DateTime.now().toIso8601String();
    if (!persist) return;
    try {
      await CacheStore.write(_cacheKey, records);
    } catch (e) {
      debugPrint('[forum] 写入提交防重记录失败: ${e.runtimeType}');
    }
  }

  Future<void> clear() async {
    _records.clear();
    if (!persist) return;
    try {
      await CacheStore.remove(_cacheKey);
    } catch (e) {
      debugPrint('[forum] 清理提交防重记录失败: ${e.runtimeType}');
    }
  }
}
