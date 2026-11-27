import 'dart:convert';

import 'package:dio/dio.dart';

import '../app_exception.dart';
import '../auth/cas_client.dart';
import 'pdf_text_extractor.dart';

/// 专业排名解析/获取失败。
///
/// 继承 [AppException]，页面统一用 `e.message` 展示。
class RankException extends AppException {
  const RankException(
    String message, {
    AppFailure failure = AppFailure.server,
    Object? cause,
  }) : super(failure, message, cause);
}

/// 专业排名（从教务「专业排名证明」PDF 里解析出来）。
class RankInfo {
  const RankInfo({
    required this.rank,
    required this.total,
    required this.major,
    required this.rawText,
    required this.updatedAt,
  });

  final int rank;
  final int total;
  final String major;
  final String rawText;
  final DateTime updatedAt;

  double get percentile => total <= 0 ? 0 : (1 - rank / total) * 100;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'rank': rank,
    'total': total,
    'major': major,
    'rawText': rawText,
    'updatedAt': updatedAt.toIso8601String(),
  };

  static RankInfo fromJson(Map<String, dynamic> json) => RankInfo(
    rank: (json['rank'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
    major: json['major'] as String? ?? '',
    rawText: json['rawText'] as String? ?? '',
    updatedAt:
        DateTime.tryParse(json['updatedAt'] as String? ?? '') ?? DateTime.now(),
  );
}

/// 生成「专业排名证明」PDF 并解析排名。
class RankApi {
  RankApi(this.client);

  final CasClient client;

  static const String _base = 'https://jwgl.usst.edu.cn/jwglxt';
  static const String _listUrl =
      'https://jwgl.usst.edu.cn/jwglxt/xszsdy/xszsdy_cxXszsdyIndex.html?doType=query&gnmkdm=N109835';
  static const String _rankTemplate = '10252-xsxxwh-zypmzm';

  static final RegExp _rankPattern = RegExp(
    r'该生在该专业现排名为第\s*(\d+)\s*名[，,]\s*该专业共有学生\s*(\d+)\s*名',
  );

  static bool _looksLikeLoginHtml(String raw) =>
      CasTokens.parse(raw) != null ||
      RegExp(
        r'login_slogin|authserver|用户登录|统一身份认证',
        caseSensitive: false,
      ).hasMatch(raw);

  static bool _isPdfBytes(List<int> bytes) =>
      bytes.length >= 5 &&
      bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46 &&
      bytes[4] == 0x2D;

  static RankException _mapDioError(Object e, String message) {
    if (e is DioException &&
        e.type == DioExceptionType.badResponse &&
        (e.response?.statusCode ?? 0) >= 500) {
      return RankException(
        '教务服务暂时不可用，请稍后重试',
        failure: AppFailure.server,
        cause: e,
      );
    }
    return RankException(message, failure: AppFailure.network, cause: e);
  }

  Future<RankInfo> fetch() async {
    final Response<String> listResp;
    try {
      listResp = await client.getJson(
        Uri.parse(_listUrl),
        data: <String, String>{
          'page': '1',
          'rows': '20',
          'sidx': '',
          'sord': 'asc',
        },
      );
    } catch (e) {
      throw _mapDioError(e, '获取排名信息失败，请检查网络');
    }
    final listStatus = listResp.statusCode ?? 0;
    if (listStatus == 401 || listStatus == 403) {
      throw const RankException('教务登录已失效，请重新登录', failure: AppFailure.auth);
    }
    if (listStatus < 200 || listStatus >= 300) {
      throw RankException('获取排名信息失败（HTTP $listStatus）');
    }
    final raw = listResp.data ?? '';
    if (!raw.trimLeft().startsWith('{')) {
      throw const RankException('教务登录已失效，请重新登录', failure: AppFailure.auth);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException catch (e) {
      throw RankException(
        '学籍信息解析失败，请稍后重试',
        failure: AppFailure.parse,
        cause: e,
      );
    }
    if (decoded is! Map) {
      throw const RankException('学籍信息解析失败，请稍后重试', failure: AppFailure.parse);
    }
    final items = decoded['items'];
    if (items is! List || items.isEmpty || items.first is! Map) {
      throw const RankException('没有查到你的学籍信息');
    }
    final row = items.first as Map;
    final major = row['zymc']?.toString() ?? '';

    final params = <String, String>{
      'ids': row['xh_id']?.toString() ?? '',
      'gsdygx': _rankTemplate,
      'lx': 'xsxxwh',
      'jg_id': row['jg_id']?.toString() ?? '',
      'njdm_id': row['njdm_id']?.toString() ?? '',
      'zyh_id': row['zyh_id']?.toString() ?? '',
      'bh_id': row['bh_id']?.toString() ?? '',
      'xh': row['xh']?.toString() ?? '',
      'sfby_dm': row['sfby']?.toString() ?? '',
      'sfzx': row['sfzx']?.toString() ?? '',
      'sfgz': '0',
    };

    final count = await _post('/bysxxcx/xscjzbdy_cxXsCount.html', params);
    if (!count.contains('可打印')) {
      final cleanCount = count.replaceAll('"', '').trim();
      final safeMsg = (cleanCount.isEmpty || cleanCount.startsWith('<'))
          ? '教务暂时不允许打印排名证明'
          : cleanCount;
      throw RankException(safeMsg);
    }
    final fileType = (await _post(
      '/bysxxcx/xscjzbdy_cxGswjlx.html',
      params,
    )).replaceAll('"', '').trim();
    if (fileType.isEmpty) {
      throw const RankException('教务没有返回证明文件类型');
    }
    params['wjlx'] = fileType;
    final filePath = await _post('/bysxxcx/xscjzbdy_dyList.html', params);
    final path = _cleanPath(filePath);
    if (!path.contains('.pdf')) {
      final safeMsg = (path.isEmpty || path.startsWith('<'))
          ? '生成排名证明失败'
          : path;
      throw RankException(safeMsg);
    }
    // dyList 返回的是 /jwglxt/... 的绝对路径，不能再拼 _base（会变成 /jwglxt/jwglxt/...）
    final url = resolvePdfUrl(path);
    final List<int> bytes;
    try {
      bytes = await client.downloadBytes(Uri.parse(url));
    } catch (e) {
      throw _mapDioError(e, '排名证明下载失败，请检查网络');
    }
    if (!_isPdfBytes(bytes)) {
      final preview = utf8.decode(
        bytes.take(512).toList(),
        allowMalformed: true,
      );
      if (_looksLikeLoginHtml(preview)) {
        throw const RankException('教务登录已失效，请重新登录', failure: AppFailure.auth);
      }
      throw const RankException('排名证明文件格式异常，请稍后重试', failure: AppFailure.parse);
    }
    final text = PdfTextExtractor.extract(bytes);
    final match = _rankPattern.firstMatch(text);
    if (match == null) {
      throw const RankException('没有从证明里解析到排名信息', failure: AppFailure.parse);
    }
    return RankInfo(
      rank: int.parse(match.group(1)!),
      total: int.parse(match.group(2)!),
      major: major,
      rawText: text,
      updatedAt: DateTime.now(),
    );
  }

  Future<String> _post(String path, Map<String, String> data) async {
    final Response<String> resp;
    try {
      resp = await client.getJson(Uri.parse('$_base$path'), data: data);
    } catch (e) {
      throw _mapDioError(e, '排名证明请求失败，请检查网络');
    }
    final status = resp.statusCode ?? 0;
    if (status == 401 || status == 403) {
      throw const RankException('教务登录已失效，请重新登录', failure: AppFailure.auth);
    }
    if (status < 200 || status >= 300) {
      throw RankException('排名证明请求失败（HTTP $status）');
    }
    final body = resp.data ?? '';
    if (_looksLikeLoginHtml(body)) {
      throw const RankException('教务登录已失效，请重新登录', failure: AppFailure.auth);
    }
    return body;
  }

  /// 把 dyList 返回的路径拼成完整 URL（path 自带 /jwglxt 前缀）。
  /// 校验协议与主机，强制升级为 HTTPS 且限制为校内域名，防止向外部第三方泄露教务凭据。
  static String resolvePdfUrl(String path) {
    final trimmed = path.trim();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      final uri = Uri.tryParse(trimmed);
      if (uri != null) {
        final host = uri.host.toLowerCase();
        if (host == 'jwgl.usst.edu.cn' || host.endsWith('.usst.edu.cn')) {
          return uri.replace(scheme: 'https').toString();
        }
        // 若第三方传入外部域名，强制去除外部主机，回落到官方教务地址
        final safePath = uri.path.startsWith('/') ? uri.path : '/${uri.path}';
        return 'https://jwgl.usst.edu.cn$safePath';
      }
    }
    final normalized = trimmed.startsWith('/') ? trimmed : '/$trimmed';
    return 'https://jwgl.usst.edu.cn$normalized';
  }

  static String _cleanPath(String raw) {
    var text = raw.trim();
    if (text.startsWith('"') && text.endsWith('"')) {
      try {
        text = jsonDecode(text) as String;
      } catch (_) {
        // 保持原样
      }
    }
    text = text.replaceAll(r'\/', '/').replaceAll('"', '');
    return text.split('#').first.trim();
  }

  /// 从 PDF 文本里解析排名（单独暴露，方便测试）。
  static ({int rank, int total})? parseRank(String text) {
    final match = _rankPattern.firstMatch(text);
    if (match == null) {
      return null;
    }
    return (
      rank: int.parse(match.group(1)!),
      total: int.parse(match.group(2)!),
    );
  }
}
