import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:html/parser.dart' as html;
import 'package:path_provider/path_provider.dart';

import '../app_exception.dart';
import '../auth/cas_client.dart';
import '../auth/jwgl_auth.dart';
import '../cache_store.dart';
import '../http/api_client.dart';
import '../http/cancel_token.dart';
import '../http/dio_cancel.dart';
import 'pdf_trim_service.dart';

/// 培养计划数据获取失败。
///
/// 继承 [AppException]，页面可以直接用 `e.message`，
/// 与项目其它业务异常保持同一套处理方式。
class TrainingPlanException extends AppException {
  const TrainingPlanException(
    String message, {
    AppFailure failure = AppFailure.server,
    Object? cause,
  }) : super(failure, message, cause);
}

class TrainingPlan {
  const TrainingPlan({required this.title, required this.url});
  final String title;
  final Uri url;
  bool get isPdf => url.path.toLowerCase().endsWith('.pdf');

  /// 只识别明确写出的入学年级；发布年份、版本年份不能当成入学年级。
  int? get cohort =>
      int.tryParse(RegExp(r'(20\d{2})\s*级').firstMatch(title)?.group(1) ?? '');

  /// 汇总文章没有指定专业；不能按其他专业排除，也不能认作本专业计划。
  bool get isSummary =>
      !isPdf &&
      normalizedMajor(title)
          .replaceAll(RegExp(r'各|全部|所有|全校|汇总|汇编|合集|[()]'), '')
          .isEmpty;

  bool matchesMajor(String major) {
    if (major.trim().isEmpty) return false;
    final name = normalizedMajor(title);
    return name.isNotEmpty && name == normalizedMajor(major);
  }

  static String normalizedMajor(String value) => value
      .replaceAll('（', '(')
      .replaceAll('）', ')')
      .replaceAll(RegExp(r'20\d{2}\s*(级|年|版)?'), '')
      .replaceAll(RegExp(r'本科|人才培养方案|人才培养计划|培养方案|培养计划|专业|\s|[《》【】_\-]'), '')
      .replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '')
      .trim();

  Map<String, String> toJson() => {'title': title, 'url': url.toString()};
  static TrainingPlan fromJson(Map<String, dynamic> json) => TrainingPlan(
    title: json['title'] as String,
    url: Uri.parse(json['url'] as String),
  );
}

class TrainingPlanLinks {
  const TrainingPlanLinks(this.plans, this.nextPage);
  final List<TrainingPlan> plans;
  final Uri? nextPage;
}

/// 智能定位/裁切后的培养计划打开结果。
class TrainingPlanOpenResult {
  const TrainingPlanOpenResult({
    required this.path,
    required this.title,
    this.meta,
    this.fullDocument,
  });

  final String path;
  final String title;
  final PdfTrimMeta? meta;
  final TrainingPlan? fullDocument;
}

/// 教务目录与文章附件解析。学校限制访问或结构变化时保留错误，不能写成空目录。
class TrainingPlanRepository {
  TrainingPlanRepository({
    Dio? client,
    this.directory,
    this.casClient,
    PdfTrimService? trimService,
  }) : _explicitClient = client,
       _client = client ?? ApiClient.longRunning,
       _trimService = trimService ?? const PdfTrimService();

  static final catalogUrl = Uri.parse('https://jwc.usst.edu.cn/pyjh/list.psp');
  static final webVpnCatalogUrl = Uri.parse(
    'https://jwc.webvpn.usst.edu.cn/pyjh/list.psp',
  );
  static const Set<String> allowedHosts = <String>{
    'jwc.usst.edu.cn',
    'jwc.webvpn.usst.edu.cn',
  };
  static const _catalogKey = 'jwc_training_plans_v1';

  /// 单测里替换文档根目录用。
  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  final Dio? _explicitClient;
  final Dio _client;
  final Directory? directory;
  final CasClient? casClient;
  final PdfTrimService _trimService;
  bool _viaWebVpn = false;

  Uri _toWebVpn(Uri url) => url.host == catalogUrl.host
      ? url.replace(scheme: 'https', host: webVpnCatalogUrl.host)
      : url;

  Uri _preferRoute(Uri url) => _viaWebVpn ? _toWebVpn(url) : url;

  static bool _isCasLoginPage(String source, Uri finalUri) {
    if (finalUri.host.contains('ids6') ||
        finalUri.path.contains('authserver')) {
      return true;
    }
    return CasTokens.parse(source) != null ||
        (source.contains('统一身份认证') && source.contains('username'));
  }

  static void checkAccess(String source) {
    final text = html.parse(source).body?.text ?? source;
    if (text.contains('仅允许校内') ||
        text.contains('并非校内地址') ||
        text.contains('只允许校内') ||
        text.contains('校内IP访问')) {
      throw const TrainingPlanException(
        '培养计划目录仅限校内访问。请连接校园网或学校授权 VPN 后重试，也可在学校网页中查看。',
      );
    }
  }

  static TrainingPlanLinks parseLinks(
    String source,
    Uri base, {
    bool catalog = true,
  }) {
    checkAccess(source);
    final document = html.parse(source);
    final containers = document.querySelectorAll(
      catalog
          ? '.wp_article_list, .news_list, .news-list, .article-list'
          : '.wp_articlecontent, .article-content, .Article_Content',
    );
    final scoped = containers.isNotEmpty;
    final anchors = scoped
        ? containers.expand((element) => element.querySelectorAll('a[href]'))
        : document.querySelectorAll('a[href]');
    final plans = <String, TrainingPlan>{};
    for (final anchor in anchors) {
      final href = anchor.attributes['href']?.trim() ?? '';
      if (href.isEmpty || href.startsWith('#')) continue;
      final Uri url;
      try {
        url = base.resolve(href);
      } on FormatException {
        continue;
      }
      if (!['http', 'https'].contains(url.scheme) ||
          !allowedHosts.contains(url.host) ||
          url == base) {
        continue;
      }
      final title = (anchor.attributes['title'] ?? anchor.text)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      if (title.isEmpty) continue;
      final pdf = url.path.toLowerCase().endsWith('.pdf');
      final planTitle = title.contains('培养计划') || title.contains('培养方案');
      final article = RegExp(r'/[^/]+/page\.(htm|psp)$').hasMatch(url.path);
      if (!pdf && !(catalog && (planTitle || (scoped && article)))) continue;
      // 排除返回目录/栏目导航；分页单独处理。
      if (RegExp(r'/list\d*\.(htm|psp)$').hasMatch(url.path)) continue;
      plans[url.toString()] = TrainingPlan(title: title, url: url);
    }
    if (!catalog) {
      for (final element in document.querySelectorAll(
        'iframe[src], embed[src], object[data]',
      )) {
        final raw =
            element.attributes['src'] ?? element.attributes['data'] ?? '';
        if (raw.trim().isEmpty) continue;
        final Uri url;
        try {
          final embedded = base.resolve(raw);
          final file = embedded.queryParameters['file'];
          url = file == null ? embedded : base.resolve(file);
        } on FormatException {
          continue;
        }
        if (allowedHosts.contains(url.host) &&
            url.path.toLowerCase().endsWith('.pdf')) {
          plans.putIfAbsent(
            url.toString(),
            () => TrainingPlan(
              title:
                  document.querySelector('h1, .arti_title')?.text.trim() ??
                  url.pathSegments.last,
              url: url,
            ),
          );
        }
      }
    }
    Uri? next;
    for (final anchor in document.querySelectorAll('a[href]')) {
      final label = anchor.text.replaceAll(RegExp(r'\s'), '');
      if (label != '下一页' && anchor.attributes['rel'] != 'next') continue;
      final href = anchor.attributes['href'] ?? '';
      if (href.isEmpty || href.startsWith('#')) continue;
      final Uri candidate;
      try {
        candidate = base.resolve(href);
      } on FormatException {
        continue;
      }
      if (allowedHosts.contains(candidate.host) &&
          candidate.path.startsWith('/pyjh/') &&
          candidate != base) {
        next = candidate;
        break;
      }
    }
    return TrainingPlanLinks(plans.values.toList(), next);
  }

  static List<TrainingPlan> _decodePlans(Object? value) {
    if (value is! List) return [];
    try {
      return value
          .map(
            (item) =>
                TrainingPlan.fromJson((item as Map).cast<String, dynamic>()),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<TrainingPlan>> loadCached() async =>
      _decodePlans((await CacheStore.read(_catalogKey))?.data);

  Future<CasClient?> _resolveCasClient() async {
    if (casClient != null) return casClient;
    await JwglAuth.instance.ensureSession();
    return JwglAuth.instance.client;
  }

  Future<String> _getHtml(Uri url, RequestCancelToken? cancelToken) async {
    if (_explicitClient != null) {
      final response = await withDioCancel(
        cancelToken,
        (dioToken) => _client.get<String>(
          url.toString(),
          options: Options(responseType: ResponseType.plain),
          cancelToken: dioToken,
        ),
      );
      if (response.statusCode != 200 || response.data == null) {
        throw TrainingPlanException('教务网站返回 HTTP ${response.statusCode}，请稍后重试');
      }
      return response.data!;
    }

    Future<String> fetchOnce(Uri target, {bool retriedLogin = false}) async {
      final cas = await _resolveCasClient();
      if (cas != null) {
        final Response<String> response;
        try {
          response = await withDioCancel(
            cancelToken,
            (dioToken) => cas.getHtml(target, cancelToken: dioToken),
          );
        } catch (e) {
          if (e is TrainingPlanException || e is RequestCancelledException) {
            rethrow;
          }
          final isServer =
              e is DioException &&
              e.type == DioExceptionType.badResponse &&
              (e.response?.statusCode ?? 0) >= 500;
          throw TrainingPlanException(
            isServer ? '教务网站暂时不可用，请稍后重试' : '培养计划拉取失败，请检查网络',
            failure: isServer ? AppFailure.server : AppFailure.network,
            cause: e,
          );
        }
        final body = response.data ?? '';
        if (_isCasLoginPage(body, response.realUri)) {
          if (!retriedLogin && JwglAuth.instance.hasSavedPassword) {
            final username = JwglAuth.instance.activeAccount;
            final password = JwglAuth.instance.savedPassword;
            if (username.isNotEmpty &&
                password != null &&
                password.isNotEmpty) {
              await cas.loginAt(target, username, password);
              return fetchOnce(target, retriedLogin: true);
            }
          }
          throw const TrainingPlanException(
            '培养计划需要登录教务账号，请先在「我的」页登录后重试',
            failure: AppFailure.auth,
          );
        }
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw const TrainingPlanException(
            '培养计划需要登录教务账号，请先在「我的」页登录后重试',
            failure: AppFailure.auth,
          );
        }
        if (response.statusCode != 200 || body.isEmpty) {
          throw TrainingPlanException(
            '教务网站返回 HTTP ${response.statusCode}，请稍后重试',
          );
        }
        return body;
      }

      final Response<String> response;
      try {
        response = await withDioCancel(
          cancelToken,
          (dioToken) => _client.get<String>(
            target.toString(),
            options: Options(responseType: ResponseType.plain),
            cancelToken: dioToken,
          ),
        );
      } catch (e) {
        if (e is TrainingPlanException || e is RequestCancelledException) {
          rethrow;
        }
        final isServer =
            e is DioException &&
            e.type == DioExceptionType.badResponse &&
            (e.response?.statusCode ?? 0) >= 500;
        throw TrainingPlanException(
          isServer ? '教务网站暂时不可用，请稍后重试' : '培养计划拉取失败，请检查网络',
          failure: isServer ? AppFailure.server : AppFailure.network,
          cause: e,
        );
      }
      final body = response.data ?? '';
      if (_isCasLoginPage(body, response.realUri) ||
          response.statusCode == 401 ||
          response.statusCode == 403) {
        throw const TrainingPlanException(
          '培养计划需要登录教务账号，请先在「我的」页登录后重试',
          failure: AppFailure.auth,
        );
      }
      if (response.statusCode != 200 || body.isEmpty) {
        throw TrainingPlanException('教务网站返回 HTTP ${response.statusCode}，请稍后重试');
      }
      return body;
    }

    final preferred = _preferRoute(url);
    try {
      final htmlText = await fetchOnce(preferred);
      checkAccess(htmlText);
      return htmlText;
    } catch (e) {
      if (cancelToken?.isCancelled ?? false) rethrow;
      if (!_viaWebVpn && url.host == catalogUrl.host) {
        final vpnUrl = _toWebVpn(url);
        final vpnHtml = await fetchOnce(vpnUrl);
        checkAccess(vpnHtml);
        _viaWebVpn = true;
        return vpnHtml;
      }
      rethrow;
    }
  }

  Future<List<TrainingPlan>> fetchCatalog({
    RequestCancelToken? cancelToken,
  }) async {
    final seen = <Uri>{};
    final result = <String, TrainingPlan>{};
    Uri? url = _preferRoute(catalogUrl);
    while (url != null && seen.add(url)) {
      if (seen.length > 30) {
        throw const TrainingPlanException('目录分页较多，请在学校网页查看完整目录');
      }
      final links = parseLinks(await _getHtml(url, cancelToken), url);
      for (final item in links.plans) {
        result[item.url.toString()] = item;
      }
      url = links.nextPage;
    }
    if (result.isEmpty) {
      throw const TrainingPlanException('未能识别培养计划目录，请在学校网页查看或稍后重试');
    }
    final plans = result.values.toList();
    await CacheStore.write(
      _catalogKey,
      plans.map((item) => item.toJson()).toList(),
    );
    return plans;
  }

  String _id(Uri url) => sha256.convert(utf8.encode(url.toString())).toString();

  static const Duration _documentsTtl = Duration(hours: 24);

  Future<List<TrainingPlan>> documents(
    TrainingPlan plan, {
    RequestCancelToken? cancelToken,
    bool forceRefresh = false,
  }) async {
    if (plan.isPdf) return [plan];
    final key = 'jwc_plan_documents_${_id(plan.url)}';
    if (!forceRefresh) {
      final entry = await CacheStore.read(key);
      if (entry != null && entry.isFresh(_documentsTtl)) {
        final cached = _decodePlans(entry.data);
        if (cached.isNotEmpty) return cached;
      }
    }
    final links = parseLinks(
      await _getHtml(plan.url, cancelToken),
      plan.url,
      catalog: false,
    );
    if (links.plans.isEmpty) {
      throw const TrainingPlanException('该页面暂未识别到 PDF 附件，请使用“学校网页”查看原文');
    }
    await CacheStore.write(
      key,
      links.plans.map((item) => item.toJson()).toList(),
    );
    return links.plans;
  }

  Future<bool> _validPdf(File file) async {
    if (!await file.exists() || await file.length() < 5) return false;
    final handle = await file.open();
    try {
      return ascii.decode(await handle.read(5), allowInvalid: true) == '%PDF-';
    } finally {
      await handle.close();
    }
  }

  static Future<Directory?> _existingCacheDir({
    Directory? baseDirectory,
  }) async {
    try {
      final base =
          baseDirectory ??
          await (directoryOverride?.call() ??
              getApplicationDocumentsDirectory());
      final folder = Directory('${base.path}/training-plans');
      return await folder.exists() ? folder : null;
    } catch (_) {
      return null;
    }
  }

  static bool _isCacheFile(String name, FileStat stat, DateTime now) {
    if (name.endsWith('.pdf')) return true;
    if (name.endsWith('.part')) {
      return now.difference(stat.modified) > const Duration(hours: 1);
    }
    return false;
  }

  /// 统计已缓存培养计划 PDF 的体积（字节）。
  static Future<int> cacheSize({Directory? directory}) async {
    final folder = await _existingCacheDir(baseDirectory: directory);
    if (folder == null) return 0;
    final now = DateTime.now();
    var total = 0;
    try {
      await for (final entity in folder.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        try {
          final stat = await entity.stat();
          if (_isCacheFile(name, stat, now)) total += stat.size;
        } catch (_) {}
      }
    } catch (_) {}
    return total;
  }

  /// 清理本地缓存的培养计划 PDF（教务网原文仍存在时可按需重拉）。
  static Future<int> clearCache({Directory? directory}) async {
    final folder = await _existingCacheDir(baseDirectory: directory);
    if (folder == null) return 0;
    final now = DateTime.now();
    var deleted = 0;
    try {
      await for (final entity in folder.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = entity.uri.pathSegments.last;
        try {
          final stat = await entity.stat();
          if (_isCacheFile(name, stat, now)) {
            await entity.delete();
            deleted++;
          }
        } catch (_) {}
      }
    } catch (_) {}
    return deleted;
  }

  Future<Directory> _cacheFolder() async {
    final base =
        directory ??
        await (directoryOverride?.call() ?? getApplicationDocumentsDirectory());
    final folder = Directory('${base.path}/training-plans');
    await folder.create(recursive: true);
    return folder;
  }

  Future<void> _downloadToFile(
    Uri url,
    File targetFile, {
    RequestCancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final partial = File('${targetFile.path}.part');
    try {
      Future<void> fetch(Uri target) async {
        if (_explicitClient != null) {
          final response = await withDioCancel(
            cancelToken,
            (dioToken) => _client.download(
              target.toString(),
              partial.path,
              cancelToken: dioToken,
              onReceiveProgress: onProgress,
              deleteOnError: true,
            ),
          );
          if (response.statusCode != 200 || !await _validPdf(partial)) {
            throw const TrainingPlanException('下载结果不是 PDF，可能需要校园网访问；请在学校网页核对');
          }
          return;
        }

        final cas = await _resolveCasClient();
        if (cas != null) {
          await withDioCancel(
            cancelToken,
            (dioToken) => cas.downloadFile(
              target,
              partial.path,
              cancelToken: dioToken,
              onReceiveProgress: onProgress,
            ),
          );
          if (!await _validPdf(partial)) {
            throw const TrainingPlanException('下载结果不是 PDF，可能需要校园网或登录后重试');
          }
          return;
        }

        final response = await withDioCancel(
          cancelToken,
          (dioToken) => _client.download(
            target.toString(),
            partial.path,
            cancelToken: dioToken,
            onReceiveProgress: onProgress,
            deleteOnError: true,
          ),
        );
        if (response.statusCode != 200 || !await _validPdf(partial)) {
          throw const TrainingPlanException('下载结果不是 PDF，可能需要校园网访问；请在学校网页核对');
        }
      }

      final preferred = _explicitClient != null ? url : _preferRoute(url);
      try {
        await fetch(preferred);
      } catch (e) {
        if (cancelToken?.isCancelled ?? false) rethrow;
        if (_explicitClient == null &&
            !_viaWebVpn &&
            url.host == catalogUrl.host) {
          _viaWebVpn = true;
          try {
            await fetch(_toWebVpn(url));
          } catch (vpnError) {
            if (vpnError is TrainingPlanException) rethrow;
            throw TrainingPlanException(
              vpnError is StateError
                  ? vpnError.message
                  : 'PDF 下载失败，请检查校园网/WebVPN 连接后重试',
            );
          }
        } else {
          if (e is TrainingPlanException) rethrow;
          throw TrainingPlanException(
            e is StateError ? e.message : 'PDF 下载失败，请检查网络或登录状态后重试',
          );
        }
      }

      if (await targetFile.exists()) await targetFile.delete();
      await partial.rename(targetFile.path);
    } finally {
      if (await partial.exists()) await partial.delete();
    }
  }

  Future<String> download(
    TrainingPlan plan, {
    RequestCancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final folder = await _cacheFolder();
    final file = File('${folder.path}/${_id(plan.url)}.pdf');
    if (await _validPdf(file)) return file.path;
    final tempFull = File('${folder.path}/tmp_${_id(plan.url)}.full.pdf');
    if (await _validPdf(tempFull)) {
      await tempFull.rename(file.path);
      return file.path;
    }
    await _downloadToFile(
      plan.url,
      file,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    return file.path;
  }

  Future<PdfInspection?> _loadCachedInspection(Uri url) async {
    final raw = (await CacheStore.read('jwc_pdf_inspect_${_id(url)}'))?.data;
    if (raw is! Map) return null;
    try {
      final pageCount = (raw['pageCount'] as num?)?.toInt() ?? 0;
      final list = raw['outlines'] as List<dynamic>? ?? const [];
      final outlines = <PdfOutlineEntry>[];
      for (final item in list) {
        if (item is! Map) continue;
        final title = (item['title'] ?? '').toString().trim();
        final page = (item['page'] as num?)?.toInt() ?? 0;
        final level = (item['level'] as num?)?.toInt() ?? 0;
        if (title.isNotEmpty && page > 0) {
          outlines.add(PdfOutlineEntry(title: title, page: page, level: level));
        }
      }
      return PdfInspection(pageCount: pageCount, outlines: outlines);
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveCachedInspection(Uri url, PdfInspection inspection) async {
    await CacheStore.write('jwc_pdf_inspect_${_id(url)}', <String, dynamic>{
      'pageCount': inspection.pageCount,
      'outlines': <Map<String, dynamic>>[
        for (final o in inspection.outlines)
          <String, dynamic>{'title': o.title, 'page': o.page, 'level': o.level},
      ],
    });
  }

  /// 一键加载并按专业/年级裁切培养计划（学业页直达调用）。
  Future<TrainingPlanOpenResult> resolveMyPlan({
    required String major,
    int? cohort,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) async {
    var catalog = await loadCached();
    if (catalog.isEmpty) {
      onProgress?.call('正在拉取培养计划目录…', null);
      catalog = await fetchCatalog(cancelToken: cancelToken);
    }
    try {
      return await resolveForMajor(
        catalog: catalog,
        major: major,
        cohort: cohort,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    } on TrainingPlanException catch (e) {
      if (e.failure == AppFailure.auth || e.failure == AppFailure.network) {
        rethrow;
      }
      // 若本地目录缓存过期（例如缺最新年级），刷新一次目录再重试。
      if (cancelToken?.isCancelled ?? false) rethrow;
      onProgress?.call('正在刷新培养计划目录…', null);
      final fresh = await fetchCatalog(cancelToken: cancelToken);
      if (fresh.length == catalog.length &&
          fresh.every((a) => catalog.any((b) => b.url == a.url))) {
        rethrow;
      }
      return resolveForMajor(
        catalog: fresh,
        major: major,
        cohort: cohort,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }
  }

  /// 一键合并本年级完整上、下册培养计划（大类专用）。
  Future<TrainingPlanOpenResult> openMergedVolumes({
    int? cohort,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) async {
    var catalog = await loadCached();
    if (catalog.isEmpty) {
      onProgress?.call('正在拉取培养计划目录…', null);
      catalog = await fetchCatalog(cancelToken: cancelToken);
    }
    return mergeCohortVolumes(
      catalog: catalog,
      cohort: cohort,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
  }

  String _majorCacheId({required String major, int? cohort}) {
    final norm = TrainingPlan.normalizedMajor(major);
    final raw = '${cohort ?? 0}|$norm';
    return 'major_${sha256.convert(utf8.encode(raw))}';
  }

  /// 读取已缓存在本地的本专业精简 PDF 元信息（无则 null）。
  Future<PdfTrimMeta?> loadTrimMeta({
    required String major,
    int? cohort,
  }) async {
    final cacheId = _majorCacheId(major: major, cohort: cohort);
    final raw = (await CacheStore.read('jwc_plan_trim_$cacheId'))?.data;
    if (raw is! Map) return null;
    try {
      return PdfTrimMeta(
        trimmed: raw['trimmed'] == true,
        pageCount: (raw['pageCount'] as num?)?.toInt() ?? 0,
        sourcePageCount: (raw['sourcePageCount'] as num?)?.toInt() ?? 0,
        matchedTitles: (raw['matchedTitles'] as List<dynamic>? ?? const [])
            .map((e) => e.toString())
            .toList(),
        ranges: (raw['ranges'] as List<dynamic>? ?? const [])
            .whereType<List<dynamic>>()
            .where((r) => r.length >= 2)
            .map(
              (r) => PdfPageRange((r[0] as num).toInt(), (r[1] as num).toInt()),
            )
            .toList(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveTrimMeta({
    required String major,
    int? cohort,
    required PdfTrimMeta meta,
  }) async {
    final cacheId = _majorCacheId(major: major, cohort: cohort);
    await CacheStore.write('jwc_plan_trim_$cacheId', <String, dynamic>{
      'trimmed': meta.trimmed,
      'pageCount': meta.pageCount,
      'sourcePageCount': meta.sourcePageCount,
      'matchedTitles': meta.matchedTitles,
      'ranges': <List<int>>[
        for (final r in meta.ranges) <int>[r.start, r.end],
      ],
    });
  }

  static bool _isAuxPlanDoc(String title) =>
      title.contains('阅读指南') ||
      title.contains('一览表') ||
      title.contains('通识教育课程') ||
      title.contains('学科基础课程') ||
      title.contains('专升本') ||
      title.contains('留学生');

  int? _effectiveCohort(List<TrainingPlan> catalog, int? cohort) {
    if (cohort != null) return cohort;
    final cohorts = catalog.map((p) => p.cohort).whereType<int>().toList();
    if (cohorts.isEmpty) return null;
    cohorts.sort((a, b) => b.compareTo(a));
    return cohorts.first;
  }

  /// 从目录中筛选某年级的培养计划上/下册（仅保留主培养计划卷，排除指南/专升本等附属文档）。
  Future<List<TrainingPlan>> volumesForCohort(
    List<TrainingPlan> catalog, {
    int? cohort,
    RequestCancelToken? cancelToken,
  }) async {
    final targetCohort = _effectiveCohort(catalog, cohort);
    final candidates = catalog.where((p) {
      if (targetCohort != null &&
          p.cohort != null &&
          p.cohort != targetCohort) {
        return false;
      }
      return p.title.contains('培养计划') ||
          p.title.contains('培养方案') ||
          p.title.contains('上册') ||
          p.title.contains('下册');
    }).toList();
    if (targetCohort != null) {
      final exactCohort = candidates
          .where((p) => p.cohort == targetCohort)
          .toList();
      if (exactCohort.isNotEmpty) {
        candidates
          ..clear()
          ..addAll(exactCohort);
      }
    }

    final expanded = <String, TrainingPlan>{};
    for (final plan in candidates) {
      if (cancelToken?.isCancelled ?? false) break;
      if (plan.isPdf) {
        expanded[plan.url.toString()] = plan;
      } else if (plan.isSummary ||
          plan.title.contains('上册') ||
          plan.title.contains('下册')) {
        try {
          for (final doc in await documents(plan, cancelToken: cancelToken)) {
            expanded[doc.url.toString()] = doc;
          }
        } catch (_) {
          // 单个汇总页解析失败不阻断其他条目
        }
      }
    }

    var list = expanded.values.toList();
    final mainVolumes = list.where((p) => !_isAuxPlanDoc(p.title)).toList();
    if (mainVolumes.isNotEmpty) {
      list = mainVolumes;
    }
    list.sort((a, b) {
      int score(TrainingPlan p) {
        if (p.title.contains('上册')) return 0;
        if (p.title.contains('下册')) return 1;
        return 2;
      }

      return score(a).compareTo(score(b));
    });
    return list;
  }

  /// 将某年级的培养计划上、下册合并为一个完整 PDF（大类学生按需浏览用）。
  Future<TrainingPlanOpenResult> mergeCohortVolumes({
    required List<TrainingPlan> catalog,
    int? cohort,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) async {
    final targetCohort = _effectiveCohort(catalog, cohort);
    final volumes = await volumesForCohort(
      catalog,
      cohort: targetCohort,
      cancelToken: cancelToken,
    );
    if (volumes.isEmpty) {
      throw const TrainingPlanException('未找到本年级的完整培养计划文件');
    }
    if (volumes.length == 1) {
      final single = volumes.single;
      onProgress?.call('正在下载 ${single.title}', null);
      final path = await download(
        single,
        cancelToken: cancelToken,
        onProgress: (r, t) =>
            onProgress?.call('正在下载 ${single.title}', t > 0 ? r / t : null),
      );
      return TrainingPlanOpenResult(path: path, title: single.title);
    }

    final folder = await _cacheFolder();
    final keyRaw = volumes.map((v) => v.url.toString()).join('|');
    final mergedId = 'merged_${sha256.convert(utf8.encode(keyRaw))}';
    final mergedFile = File('${folder.path}/$mergedId.pdf');
    final label = targetCohort == null ? '完整培养计划(上下册)' : '$targetCohort级完整培养计划';
    if (await _validPdf(mergedFile)) {
      return TrainingPlanOpenResult(path: mergedFile.path, title: label);
    }

    final tempFiles = <File>[];
    try {
      final sources = <PdfExtractSource>[];
      for (final vol in volumes) {
        final tmp = File('${folder.path}/tmp_${_id(vol.url)}.pdf');
        tempFiles.add(tmp);
        if (!await _validPdf(tmp)) {
          onProgress?.call('正在拉取 ${vol.title}', null);
          await _downloadToFile(
            vol.url,
            tmp,
            cancelToken: cancelToken,
            onProgress: (r, t) =>
                onProgress?.call('正在拉取 ${vol.title}', t > 0 ? r / t : null),
          );
        }
        final info = await _trimService.platform.inspect(tmp.path);
        if (info == null || info.pageCount <= 0) {
          throw const TrainingPlanException('当前平台不支持合并上下册，请分别打开上册或下册');
        }
        sources.add(
          PdfExtractSource(
            path: tmp.path,
            ranges: <PdfPageRange>[PdfPageRange(1, info.pageCount)],
          ),
        );
      }
      onProgress?.call('正在拼接上下册 PDF…', null);
      final count = await _trimService.platform.extractPages(
        inputs: sources,
        outputPath: mergedFile.path,
      );
      if (count == null || count <= 0 || !await _validPdf(mergedFile)) {
        throw const TrainingPlanException('拼接上下册失败，请分别打开上册或下册');
      }
      return TrainingPlanOpenResult(path: mergedFile.path, title: label);
    } finally {
      for (final f in tempFiles) {
        if (await f.exists()) {
          try {
            await f.delete();
          } catch (_) {}
        }
      }
    }
  }

  /// 按登录账号的专业与年级自动定位并裁切培养计划 PDF。
  ///
  /// - 招生大类：合并「专业大类与对应专业一览表」与「学科基础课程(大类阶段)」；
  /// - 具体专业：优先匹配单专业 PDF，否则按「先上册、命中即停、未中再下册」
  ///   的顺序检出书签并无损裁切，裁切后删除完整临时大文件。
  Future<TrainingPlanOpenResult> resolveForMajor({
    required List<TrainingPlan> catalog,
    required String major,
    int? cohort,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) async {
    final folder = await _cacheFolder();
    final cacheId = _majorCacheId(major: major, cohort: cohort);
    final trimmedFile = File('${folder.path}/$cacheId.pdf');
    if (await _validPdf(trimmedFile)) {
      final meta = await loadTrimMeta(major: major, cohort: cohort);
      return TrainingPlanOpenResult(
        path: trimmedFile.path,
        title: '$major 培养计划',
        meta: meta,
      );
    }

    final isBroad = PdfTrimService.isBroadCategory(major);
    if (isBroad) {
      return _resolveBroadCategory(
        catalog: catalog,
        major: major,
        cohort: cohort,
        trimmedFile: trimmedFile,
        folder: folder,
        cancelToken: cancelToken,
        onProgress: onProgress,
      );
    }

    // 1. 若目录里已有该年级的单专业独立 PDF，直接下载返回。
    final standalone = catalog.where((p) {
      if (!p.isPdf || !p.matchesMajor(major)) return false;
      if (cohort != null && p.cohort != null && p.cohort != cohort) {
        return false;
      }
      return true;
    }).toList();
    if (standalone.isNotEmpty) {
      final doc = standalone.first;
      onProgress?.call('正在下载 ${doc.title}', null);
      final path = await download(
        doc,
        cancelToken: cancelToken,
        onProgress: (r, t) =>
            onProgress?.call('正在下载 ${doc.title}', t > 0 ? r / t : null),
      );
      return TrainingPlanOpenResult(
        path: path,
        title: doc.title,
        fullDocument: doc,
      );
    }

    // 2. 汇编上下册：先下第一册并检查书签，命中即裁切并删除完整临时文件；未中再下另一册。
    final targetCohort = _effectiveCohort(catalog, cohort);
    final volumes = await volumesForCohort(
      catalog,
      cohort: targetCohort,
      cancelToken: cancelToken,
    );
    if (volumes.isEmpty) {
      throw const TrainingPlanException('未找到对应年级的培养计划文件，请在学校网页查看');
    }

    var totalOutlines = 0;
    for (var i = 0; i < volumes.length; i++) {
      final volume = volumes[i];
      if (cancelToken?.isCancelled ?? false) {
        throw const TrainingPlanException('已取消获取');
      }

      // 若此前已缓存该分册的书签/标题结构且确认不含目标专业，直接跳过下载，避免重试时反复拉取。
      final cachedInsp = await _loadCachedInspection(volume.url);
      if (cachedInsp != null && cachedInsp.outlines.isNotEmpty) {
        totalOutlines += cachedInsp.outlines.length;
        if (PdfTrimService.matchMajorRanges(cachedInsp, major).ranges.isEmpty) {
          continue;
        }
      }

      final tempFile = File('${folder.path}/tmp_${_id(volume.url)}.full.pdf');
      var keepTempOnExit = false;
      try {
        if (!await _validPdf(tempFile)) {
          onProgress?.call('正在拉取 ${volume.title}', null);
          await _downloadToFile(
            volume.url,
            tempFile,
            cancelToken: cancelToken,
            onProgress: (r, t) =>
                onProgress?.call('正在拉取 ${volume.title}', t > 0 ? r / t : null),
          );
        }
        onProgress?.call('正在识别「$major」章节…', null);
        final inspection = await _trimService.platform.inspect(tempFile.path);
        if (inspection != null) {
          totalOutlines += inspection.outlines.length;
          var effectiveInspection = inspection;
          var matched = PdfTrimService.matchMajorRanges(inspection, major);
          final sourcePages = inspection.pageCount;
          if (matched.ranges.isEmpty && inspection.pageCount > 0) {
            onProgress?.call('未含专业书签，正在扫描正文标题…', null);
            final headings = await _trimService.platform.scanPageHeadings(
              tempFile.path,
            );
            if (headings != null && headings.isNotEmpty) {
              final scanned = PdfTrimService.headingsToInspection(
                inspection.pageCount,
                headings,
              );
              if (scanned.outlines.isNotEmpty) {
                effectiveInspection = scanned;
                totalOutlines += scanned.outlines.length;
              }
              matched = PdfTrimService.matchMajorRanges(scanned, major);
            }
          }
          if (effectiveInspection.outlines.isNotEmpty) {
            await _saveCachedInspection(volume.url, effectiveInspection);
          }
          if (matched.ranges.isNotEmpty) {
            keepTempOnExit = true;
            onProgress?.call('正在无损裁切目标页…', null);
            final extractedCount = await _trimService.platform.extractPages(
              inputs: <PdfExtractSource>[
                PdfExtractSource(path: tempFile.path, ranges: matched.ranges),
              ],
              outputPath: trimmedFile.path,
            );
            if (extractedCount != null &&
                extractedCount > 0 &&
                await _validPdf(trimmedFile)) {
              keepTempOnExit = false;
              final meta = PdfTrimMeta(
                trimmed: true,
                pageCount: extractedCount,
                sourcePageCount: sourcePages,
                matchedTitles: matched.titles,
                ranges: matched.ranges,
              );
              await _saveTrimMeta(major: major, cohort: cohort, meta: meta);
              return TrainingPlanOpenResult(
                path: trimmedFile.path,
                title: '$major 培养计划',
                meta: meta,
                fullDocument: volume,
              );
            }
            throw TrainingPlanException(
              '已定位到「$major」(${matched.ranges.join("、")})，但裁切文件写入失败',
            );
          }
        } else {
          // 桌面/无原生裁切能力时，保留当前卷直接打开。
          final permFile = File('${folder.path}/${_id(volume.url)}.pdf');
          if (await permFile.exists()) await permFile.delete();
          await tempFile.rename(permFile.path);
          return TrainingPlanOpenResult(
            path: permFile.path,
            title: volume.title,
            fullDocument: volume,
          );
        }
      } finally {
        if (!keepTempOnExit && await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {}
        }
      }
    }

    throw TrainingPlanException(
      '在 ${targetCohort ?? ''} 级培养计划（已查 ${volumes.length} 卷 / 书签 $totalOutlines 条）中未匹配到「$major」，可在学校网页查看原文',
    );
  }

  Future<TrainingPlanOpenResult> _resolveBroadCategory({
    required List<TrainingPlan> catalog,
    required String major,
    int? cohort,
    required File trimmedFile,
    required Directory folder,
    RequestCancelToken? cancelToken,
    void Function(String stage, double? progress)? onProgress,
  }) async {
    final targetCohort = _effectiveCohort(catalog, cohort);
    bool matchCohort(TrainingPlan p) =>
        targetCohort == null || p.cohort == null || p.cohort == targetCohort;

    // 优先从匹配年级的文章/附件中查找两个独立 PDF：
    // 1. 20XX级本科专业大类与对应专业一览表
    // 2. 学科基础课程(大类阶段)
    final scopedCatalog =
        targetCohort != null && catalog.any((p) => p.cohort == targetCohort)
        ? catalog
              .where((p) => p.cohort == targetCohort || p.cohort == null)
              .toList()
        : catalog;
    final allDocs = <TrainingPlan>[];
    for (final p in scopedCatalog) {
      if (!matchCohort(p) && !p.title.contains('学科基础课程')) continue;
      if (p.isPdf) {
        allDocs.add(p);
      } else if (p.title.contains('专业大类') ||
          p.title.contains('学科基础课程') ||
          p.isSummary) {
        try {
          allDocs.addAll(await documents(p, cancelToken: cancelToken));
        } catch (_) {}
      }
    }

    TrainingPlan? findDoc(bool Function(TrainingPlan) pred) {
      final hits = allDocs.where(pred).toList();
      if (hits.isEmpty) return null;
      if (cohort != null) {
        final exact = hits.where((p) => p.cohort == cohort).toList();
        if (exact.isNotEmpty) return exact.first;
      }
      return hits.first;
    }

    final overviewDoc = findDoc(
      (p) => p.title.contains('专业大类与对应专业一览表') || p.title.contains('专业大类'),
    );
    final basicDoc = findDoc((p) => p.title.contains('学科基础课程'));

    if (overviewDoc != null && basicDoc != null) {
      final tmp1 = File('${folder.path}/tmp_${_id(overviewDoc.url)}.pdf');
      final tmp2 = File('${folder.path}/tmp_${_id(basicDoc.url)}.pdf');
      try {
        onProgress?.call('正在拉取大类专业一览表…', null);
        await _downloadToFile(
          overviewDoc.url,
          tmp1,
          cancelToken: cancelToken,
          onProgress: (r, t) =>
              onProgress?.call('正在拉取大类专业一览表…', t > 0 ? r / t : null),
        );
        onProgress?.call('正在拉取学科基础课程(大类阶段)…', null);
        await _downloadToFile(
          basicDoc.url,
          tmp2,
          cancelToken: cancelToken,
          onProgress: (r, t) =>
              onProgress?.call('正在拉取学科基础课程(大类阶段)…', t > 0 ? r / t : null),
        );
        final info1 = await _trimService.platform.inspect(tmp1.path);
        final info2 = await _trimService.platform.inspect(tmp2.path);
        if (info1 != null &&
            info2 != null &&
            info1.pageCount > 0 &&
            info2.pageCount > 0) {
          onProgress?.call('正在合并大类培养计划…', null);
          final count = await _trimService.platform.extractPages(
            inputs: <PdfExtractSource>[
              PdfExtractSource(
                path: tmp1.path,
                ranges: <PdfPageRange>[PdfPageRange(1, info1.pageCount)],
              ),
              PdfExtractSource(
                path: tmp2.path,
                ranges: <PdfPageRange>[PdfPageRange(1, info2.pageCount)],
              ),
            ],
            outputPath: trimmedFile.path,
          );
          if (count != null && count > 0 && await _validPdf(trimmedFile)) {
            final meta = PdfTrimMeta(
              trimmed: true,
              pageCount: count,
              sourcePageCount: info1.pageCount + info2.pageCount,
              matchedTitles: <String>[overviewDoc.title, basicDoc.title],
              ranges: <PdfPageRange>[
                PdfPageRange(1, info1.pageCount),
                PdfPageRange(1, info2.pageCount),
              ],
            );
            await _saveTrimMeta(major: major, cohort: cohort, meta: meta);
            return TrainingPlanOpenResult(
              path: trimmedFile.path,
              title: '$major 大类培养计划',
              meta: meta,
              fullDocument: basicDoc,
            );
          }
        }
        // 无原生合并能力时回退保留学科基础课程文档
        final fallback = File('${folder.path}/${_id(basicDoc.url)}.pdf');
        if (await fallback.exists()) await fallback.delete();
        await tmp2.rename(fallback.path);
        return TrainingPlanOpenResult(
          path: fallback.path,
          title: basicDoc.title,
          fullDocument: basicDoc,
        );
      } finally {
        for (final f in <File>[tmp1, tmp2]) {
          if (await f.exists()) {
            try {
              await f.delete();
            } catch (_) {}
          }
        }
      }
    }

    // 回退：若未找到单独文件，则从该年级上册汇编 PDF 书签中截取一览表与学科基础课程章节。
    final volumes = await volumesForCohort(
      catalog,
      cohort: cohort,
      cancelToken: cancelToken,
    );
    for (final volume in volumes) {
      final tempFile = File('${folder.path}/tmp_${_id(volume.url)}.full.pdf');
      try {
        onProgress?.call('正在拉取 ${volume.title}', null);
        await _downloadToFile(
          volume.url,
          tempFile,
          cancelToken: cancelToken,
          onProgress: (r, t) =>
              onProgress?.call('正在拉取 ${volume.title}', t > 0 ? r / t : null),
        );
        final inspection = await _trimService.platform.inspect(tempFile.path);
        if (inspection == null) continue;
        final matched = PdfTrimService.matchBroadCategoryRanges(inspection);
        if (matched.ranges.isEmpty) continue;
        final count = await _trimService.platform.extractPages(
          inputs: <PdfExtractSource>[
            PdfExtractSource(path: tempFile.path, ranges: matched.ranges),
          ],
          outputPath: trimmedFile.path,
        );
        if (count != null && count > 0 && await _validPdf(trimmedFile)) {
          final meta = PdfTrimMeta(
            trimmed: true,
            pageCount: count,
            sourcePageCount: inspection.pageCount,
            matchedTitles: matched.titles,
            ranges: matched.ranges,
          );
          await _saveTrimMeta(major: major, cohort: cohort, meta: meta);
          return TrainingPlanOpenResult(
            path: trimmedFile.path,
            title: '$major 大类培养计划',
            meta: meta,
            fullDocument: volume,
          );
        }
      } finally {
        if (await tempFile.exists()) {
          try {
            await tempFile.delete();
          } catch (_) {}
        }
      }
    }

    throw const TrainingPlanException('未找到大类一览表或学科基础课程文件，可在学校网页查看原文');
  }
}
