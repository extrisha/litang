import 'dart:convert';

import '../app_exception.dart';

/// 校园卡业务异常，继承 [AppException] 以便页面统一处理。
class EcardException extends AppException {
  const EcardException(
    AppFailure failure,
    String message, {
    Object? cause,
    this.needsWebAuth = false,
  }) : super(failure, message, cause);

  /// 是否需要拉起统一身份认证 WebView 完成授权。
  final bool needsWebAuth;
}

/// 消费二维码数据。
class EcardQrData {
  const EcardQrData({required this.qrcode, required this.fetchedAt});

  final String qrcode;
  final DateTime fetchedAt;
}

/// 单条一卡通消费 / 充值流水。
class EcardTransaction {
  const EcardTransaction({
    required this.transName,
    required this.tradeType,
    required this.amount,
    required this.termName,
    required this.transTime,
  });

  final String transName;
  final int tradeType;
  final double amount;
  final String termName;
  final String transTime;

  /// 与官方 `bill.vue` 一致：`tradetype == 2 && amount > 0` 为消费支出（取负）。
  double get signedAmount => (tradeType == 2 && amount > 0) ? -amount : amount;

  bool get isExpense => signedAmount < 0;

  bool get isIncome => signedAmount > 0;

  String get formattedAmount {
    final val = signedAmount;
    final absStr = val.abs().toStringAsFixed(2);
    if (val > 0) return '+$absStr';
    if (val < 0) return '-$absStr';
    return absStr;
  }
}

/// 单月一卡通消费流水汇总。
class EcardMonthlyTransactions {
  const EcardMonthlyTransactions({
    required this.month,
    required this.count,
    required this.items,
  });

  final String month;
  final int count;
  final List<EcardTransaction> items;

  double get totalExpense => items
      .where((e) => e.isExpense)
      .fold<double>(0, (sum, e) => sum + e.signedAmount.abs());

  double get totalIncome => items
      .where((e) => e.isIncome)
      .fold<double>(0, (sum, e) => sum + e.signedAmount);
}

int? _ecardAsInt(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toInt() : null;
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

double? _ecardAsDouble(Object? raw) {
  if (raw is num) return raw.isFinite ? raw.toDouble() : null;
  if (raw is String) {
    final parsed = double.tryParse(raw.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

String _ecardAsString(Object? raw) => raw is String ? raw.trim() : '';

/// 纯解析器：从 `/qrcode/*` 响应解析出二维码文本，不抛异常（§2.2 规则 4）。
String parseEcardQrText(Object? raw) {
  final map = decodeEcardJsonMap(raw);
  if (map == null || _ecardAsInt(map['code']) != 0) return '';
  final data = map['data'];
  if (data is! Map) return '';
  return _ecardAsString(data['qrcode']);
}

/// 纯解析器：从 `/user/transdtl` 响应解析月度流水，不抛异常（§2.2 规则 4）。
EcardMonthlyTransactions? parseEcardMonthlyTransactions(
  String month,
  Object? raw,
) {
  final map = decodeEcardJsonMap(raw);
  if (map == null || _ecardAsInt(map['code']) != 0) return null;
  final data = map['data'];
  if (data is! Map) {
    return EcardMonthlyTransactions(month: month, count: 0, items: const []);
  }
  final cnt = _ecardAsInt(data['cnt']) ?? 0;
  final rawList = data['dtls'];
  final items = <EcardTransaction>[];
  if (rawList is List) {
    for (final entry in rawList) {
      if (entry is! Map) continue;
      final amount = _ecardAsDouble(entry['amount']) ?? 0.0;
      items.add(
        EcardTransaction(
          transName: _ecardAsString(entry['transname']),
          tradeType: _ecardAsInt(entry['tradetype']) ?? 0,
          amount: amount,
          termName: _ecardAsString(entry['termname']),
          transTime: _ecardAsString(entry['transtime']),
        ),
      );
    }
  }
  return EcardMonthlyTransactions(
    month: month,
    count: cnt > 0 ? cnt : items.length,
    items: items,
  );
}

/// 统一将响应体（Map 或 JSON 字符串）安全解成 Map，不抛异常。
Map<String, dynamic>? decodeEcardJsonMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return <String, dynamic>{
      for (final e in raw.entries)
        if (e.key is String) e.key as String: e.value,
    };
  }
  if (raw is String) {
    final trimmed = raw.trim();
    if (!trimmed.startsWith('{')) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) {
        return <String, dynamic>{
          for (final e in decoded.entries)
            if (e.key is String) e.key as String: e.value,
        };
      }
    } catch (_) {
      return null;
    }
  }
  return null;
}
