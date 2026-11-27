import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/http/api_client.dart';

/// 校园气象概况（专门供桌面小组件决策出行与雨具）
class WeatherSummary {
  const WeatherSummary({
    required this.hasRainOrSnow,
    required this.weatherStatus,
    required this.rainTimeWindow,
    required this.probabilityText,
    required this.umbrellaAdvice,
    required this.tempRange,
    required this.iconType,
    required this.updatedAt,
    this.isFallback = false,
  });

  /// 是否有雨或雪
  final bool hasRainOrSnow;

  /// 天气基本状况（如 "小雨"、"晴"、"多云"）
  final String weatherStatus;

  /// 降水提示（如 "今日小雨"、"夜间小雨"、"今日全天无雨"）
  final String rainTimeWindow;

  /// 降水描述（如 "有降水"、"全天干爽"）
  final String probabilityText;

  /// 伞具建议（如 "带伞"、"稍后带伞"）
  final String umbrellaAdvice;

  /// 当日温度范围（如 "14° ~ 19°C"）
  final String tempRange;

  /// 图标类型: "rain" | "snow" | "cloudy" | "sunny"
  final String iconType;

  final DateTime updatedAt;

  /// 是否是离线兜底数据。为 true 时不要写进小组件，否则会把上一次的有效
  /// 天气覆盖成「暂无气象信息」。
  final bool isFallback;

  /// 离线或默认兜底数据
  factory WeatherSummary.fallback() {
    return WeatherSummary(
      hasRainOrSnow: false,
      weatherStatus: '多云',
      rainTimeWindow: '暂无气象信息',
      probabilityText: '网络未连接',
      umbrellaAdvice: '',
      tempRange: '--° ~ --°C',
      iconType: 'cloudy',
      updatedAt: DateTime.now(),
      isFallback: true,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'hasRainOrSnow': hasRainOrSnow,
    'weatherStatus': weatherStatus,
    'rainTimeWindow': rainTimeWindow,
    'probabilityText': probabilityText,
    'umbrellaAdvice': umbrellaAdvice,
    'tempRange': tempRange,
    'iconType': iconType,
    'updatedAt': updatedAt.toIso8601String(),
  };
}

/// 上理军工路校区气象服务。
///
/// 只用**中国天气网**（`weather.cma.cn`，国家站 58362 宝山）：
/// 之前用的 Open-Meteo 是境外服务，国内网络经常连不上，导致小组件长期
/// 抓不到天气；换成境内源后虽然只有「今天有没有雨」的粒度，但稳定。
class WeatherService {
  WeatherService._();
  static final WeatherService instance = WeatherService._();

  /// 宝山站离军工路校区最近。
  static const String cmaStationId = '58362';

  static const String cmaUrl =
      'https://weather.cma.cn/api/weather/view?stationid=58362';

  WeatherSummary? _cachedSummary;
  DateTime? _lastFetchTime;

  @visibleForTesting
  void resetForTesting() {
    _cachedSummary = null;
    _lastFetchTime = null;
  }

  /// 抓取今日天气并附带错误原因（供设置页主动刷新与同步复用）。
  Future<({WeatherSummary summary, String? error})> fetchTodayStatus({
    bool forceRefresh = true,
  }) async {
    final now = DateTime.now();
    final last = _lastFetchTime;
    final diff = last == null ? null : now.difference(last);
    final sameDay =
        last != null &&
        last.year == now.year &&
        last.month == now.month &&
        last.day == now.day;
    if (!forceRefresh &&
        _cachedSummary != null &&
        sameDay &&
        diff != null &&
        !diff.isNegative &&
        diff < const Duration(minutes: 30)) {
      return (summary: _cachedSummary!, error: null);
    }

    try {
      final resp = await ApiClient.dio.get<dynamic>(cmaUrl);
      final raw = resp.data;
      final Map<String, dynamic> body;
      if (raw is Map<String, dynamic>) {
        body = raw;
      } else if (raw is Map) {
        body = Map<String, dynamic>.from(raw);
      } else if (raw is String && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        body = decoded is Map
            ? Map<String, dynamic>.from(decoded)
            : const <String, dynamic>{};
      } else {
        body = const <String, dynamic>{};
      }
      final summary = parseCma(body);
      _cachedSummary = summary;
      _lastFetchTime = now;
      return (summary: summary, error: null);
    } catch (e, stack) {
      debugPrint('[WeatherService] 天气抓取失败: $e\n$stack');
      return (
        summary: _cachedSummary ?? WeatherSummary.fallback(),
        error: '$e',
      );
    }
  }

  /// 获取今日天气概况（带 30 分钟内存缓存）
  Future<WeatherSummary> getTodayWeather({bool forceRefresh = false}) async =>
      (await fetchTodayStatus(forceRefresh: forceRefresh)).summary;

  /// 解析中国天气网的响应。
  ///
  /// 结构：`data.daily[0]` 是今天（high/low/dayCode/dayText/nightCode/nightText），
  /// `data.now.temperature` 是实况温度。缺字段就抛错，让调用方保留旧数据。
  @visibleForTesting
  static WeatherSummary parseCma(Map<String, dynamic> json) {
    if (json['code'] is int && json['code'] != 0) {
      throw Exception('中国天气网返回 code=${json['code']}');
    }
    final body = json['data'];
    if (body is! Map) throw const FormatException('中国天气网缺少 data');
    final daily = body['daily'];
    if (daily is! List || daily.isEmpty) {
      throw const FormatException('中国天气网没有当天预报');
    }
    final today = daily.first;
    if (today is! Map) throw const FormatException('中国天气网 daily 格式异常');

    final high = (today['high'] as num?)?.toDouble();
    final low = (today['low'] as num?)?.toDouble();
    final dayCode = (today['dayCode'] as num?)?.toInt() ?? -1;
    final nightCode = (today['nightCode'] as num?)?.toInt() ?? -1;
    final dayText = (today['dayText'] as String?) ?? '';
    final nightText = (today['nightText'] as String?) ?? '';

    final dayWet = isCmaWet(dayCode);
    final nightWet = isCmaWet(nightCode);
    final snow = dayWet ? isCmaSnow(dayCode) : isCmaSnow(nightCode);

    final String window;
    final String umbrella;
    if (dayWet) {
      window = dayText.isEmpty ? '今日有雨' : '今日$dayText';
      umbrella = '带伞';
    } else if (nightWet) {
      window = nightText.isEmpty ? '夜间有雨' : '夜间$nightText';
      umbrella = '稍后带伞';
    } else {
      window = '今日全天无雨';
      umbrella = '';
    }

    final String tempRange;
    if (high == null || low == null || !high.isFinite || !low.isFinite) {
      tempRange = '--° ~ --°C';
    } else {
      tempRange = '${low.round()}° ~ ${high.round()}°C';
    }

    return WeatherSummary(
      hasRainOrSnow: dayWet || nightWet,
      weatherStatus: dayText.isEmpty ? '多云' : dayText,
      rainTimeWindow: window,
      probabilityText: (dayWet || nightWet) ? '有降水' : '全天干爽',
      umbrellaAdvice: umbrella,
      tempRange: tempRange,
      iconType: (dayWet || nightWet)
          ? (snow ? 'snow' : 'rain')
          : (dayText.contains('晴') ? 'sunny' : 'cloudy'),
      updatedAt: DateTime.now(),
    );
  }

  /// 中国天气网天气现象码里带降水的那些。
  @visibleForTesting
  static bool isCmaWet(int code) => const <int>{
    3,
    4,
    5,
    6,
    7,
    8,
    9,
    10,
    11,
    12,
    13,
    14,
    15,
    16,
    17,
    19,
    21,
    22,
    23,
    24,
    25,
    26,
    27,
    28,
  }.contains(code);

  @visibleForTesting
  static bool isCmaSnow(int code) =>
      const <int>{13, 14, 15, 16, 17, 26, 27, 28}.contains(code);
}
