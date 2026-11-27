import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../cache_store.dart';
import '../http/api_client.dart';

import 'academic_calendar.dart';

/// 学年/学期配置。与版本更新分离，失败时用本地缓存或内置 asset。
class CalendarService {
  CalendarService._();

  static final CalendarService instance = CalendarService._();

  static const String _cacheKey = 'academic_calendar_v1';

  /// 独立校历仓库；没有这个仓库时直接用内置 asset。
  static const String _pagesBase = 'https://calendar.sawayaka516.top';
  static const String _githubBase =
      'https://raw.githubusercontent.com/extrisha/Sawayaka516/main';
  static const String _giteeBase =
      'https://gitee.com/extrisha/Sawayaka516/raw/main';

  final ValueNotifier<AcademicCalendar?> notifier =
      ValueNotifier<AcademicCalendar?>(null);

  AcademicCalendar? get calendar => notifier.value;

  AcademicTerm? get currentTerm => calendar?.currentTerm;

  int? get currentWeek => calendar?.currentWeek;

  String get termLabel => currentTerm?.label ?? '';

  String get termId => currentTerm?.id ?? '';

  static String fallbackTermId([DateTime? date]) {
    return AcademicCalendar.fallbackTermId(date ?? DateTime.now());
  }

  /// 比较缓存与内置 asset，避免 App 升级自带新学年后仍被上一学年旧缓存覆盖。
  @visibleForTesting
  static AcademicCalendar? pickPreferred(
    AcademicCalendar? cached,
    AcademicCalendar? asset,
  ) {
    if (cached == null) return asset;
    if (asset == null) return cached;
    final cachedYear = _startYearOf(cached.academicYear);
    final assetYear = _startYearOf(asset.academicYear);
    if (assetYear != cachedYear) {
      return assetYear > cachedYear ? asset : cached;
    }
    final cachedUpdated = cached.updatedAt;
    final assetUpdated = asset.updatedAt;
    if (cachedUpdated != null && assetUpdated != null) {
      if (assetUpdated.isAfter(cachedUpdated)) return asset;
      if (cachedUpdated.isAfter(assetUpdated)) return cached;
    } else if (assetUpdated != null && cachedUpdated == null) {
      return asset;
    }
    return cached;
  }

  static int _startYearOf(String academicYear) {
    final m = RegExp(r'^(\d{4})').firstMatch(academicYear.trim());
    return m == null ? 0 : (int.tryParse(m.group(1)!) ?? 0);
  }

  Future<void> load({bool refreshRemote = true}) async {
    final results = await Future.wait<AcademicCalendar?>(
      <Future<AcademicCalendar?>>[_readCache(), _readAsset()],
    );
    notifier.value = pickPreferred(results[0], results[1]);
    if (refreshRemote) unawaited(_refreshRemote());
  }

  Future<AcademicCalendar?> _readAsset() async {
    try {
      final raw = await rootBundle.loadString('assets/calendar.config');
      return AcademicCalendar.fromYaml(raw);
    } catch (e) {
      debugPrint('[calendar] 读取内置校历失败: ${e.runtimeType}');
      return null;
    }
  }

  Future<AcademicCalendar?> _readCache() async {
    try {
      final entry = await CacheStore.read(_cacheKey);
      final data = entry?.data;
      if (data is String && data.isNotEmpty) {
        final parsed = AcademicCalendar.fromYaml(data);
        if (parsed != null) return parsed;
      }
      // 兼容旧版直写 <docDir>/calendar.config 的缓存，读出后迁移进 CacheStore。
      final dir = await getApplicationDocumentsDirectory();
      final legacy = File('${dir.path}/calendar.config');
      if (!await legacy.exists()) return null;
      final raw = await legacy.readAsString();
      final parsed = AcademicCalendar.fromYaml(raw);
      if (parsed != null) {
        unawaited(_saveCache(raw));
      }
      return parsed;
    } catch (e) {
      debugPrint('[calendar] 读取校历缓存失败: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> _refreshRemote() async {
    final year = _academicYearForNow();
    final fileName = '$year.config';
    for (final url in <String>[
      '$_pagesBase/$fileName',
      '$_githubBase/$fileName',
      '$_giteeBase/$fileName?download=1',
    ]) {
      try {
        final response = await ApiClient.dio.get<String>(
          url,
          options: Options(
            headers: <String, String>{'User-Agent': 'Litang-Calendar'},
            responseType: ResponseType.plain,
            receiveTimeout: const Duration(seconds: 12),
          ),
        );
        if ((response.statusCode ?? 0) != 200 || response.data == null) {
          continue;
        }
        final calendar = AcademicCalendar.fromYaml(response.data!);
        if (calendar == null) continue;
        notifier.value = calendar;
        await _saveCache(response.data!);
        return;
      } catch (e) {
        // 换下一个源
        debugPrint(
          '[calendar] 拉取校历失败 (${Uri.parse(url).host}): '
          '${e is DioException ? e.type.name : e.runtimeType}',
        );
      }
    }
  }

  Future<void> _saveCache(String raw) async {
    try {
      await CacheStore.write(_cacheKey, raw);
    } catch (e) {
      // 缓存失败不影响使用
      debugPrint('[calendar] 写入校历缓存失败: ${e.runtimeType}');
    }
  }

  /// 8 月及以后算新学年，例如 2026-10 取 2026-2027。
  static String _academicYearForNow() {
    final now = DateTime.now();
    final start = now.month >= 8 ? now.year : now.year - 1;
    return '$start-${start + 1}';
  }
}
