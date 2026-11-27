import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../cache_store.dart';

/// 校园卡 / WeLink 本地加密会话。
class EcardStoredSession {
  const EcardStoredSession({
    required this.username,
    required this.deviceId,
    this.middleGroundToken = '',
    this.middleGroundExpiresAt = 0,
    this.refreshToken = '',
    this.refreshExpiresAt = 0,
    this.swToken = '',
    this.updatedAt = 0,
  });

  final String username;
  final String deviceId;
  final String middleGroundToken;
  final int middleGroundExpiresAt;
  final String refreshToken;
  final int refreshExpiresAt;
  final String swToken;
  final int updatedAt;

  EcardStoredSession copyWith({
    String? username,
    String? deviceId,
    String? middleGroundToken,
    int? middleGroundExpiresAt,
    String? refreshToken,
    int? refreshExpiresAt,
    String? swToken,
    int? updatedAt,
  }) => EcardStoredSession(
    username: username ?? this.username,
    deviceId: deviceId ?? this.deviceId,
    middleGroundToken: middleGroundToken ?? this.middleGroundToken,
    middleGroundExpiresAt: middleGroundExpiresAt ?? this.middleGroundExpiresAt,
    refreshToken: refreshToken ?? this.refreshToken,
    refreshExpiresAt: refreshExpiresAt ?? this.refreshExpiresAt,
    swToken: swToken ?? this.swToken,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}

/// 校园卡凭据安全存储（走 Keystore / Keychain，不进普通缓存或日志）。
class EcardSessionStore {
  EcardSessionStore({FlutterSecureStorage? storage})
    : _storage = storage ?? kDefaultSecureStorage;

  static const String _key = 'usst_ecard_session_v1';
  final FlutterSecureStorage _storage;

  Future<EcardStoredSession?> load() async {
    try {
      final raw = await _storage.read(key: _key);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      return decode(Map<String, dynamic>.from(decoded));
    } catch (e) {
      debugPrint('[ecard] 读取本地会话失败: ${e.runtimeType}');
      return null;
    }
  }

  Future<void> save(EcardStoredSession session) async {
    try {
      await _storage.write(key: _key, value: encode(session));
    } catch (e) {
      // 存储失败不影响本次会话继续使用
      debugPrint('[ecard] 保存本地会话失败: ${e.runtimeType}');
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: _key);
    } catch (e) {
      debugPrint('[ecard] 清除本地会话失败: ${e.runtimeType}');
    }
  }

  static String encode(EcardStoredSession session) =>
      jsonEncode(<String, dynamic>{
        'username': session.username,
        'deviceId': session.deviceId,
        'middleGroundToken': session.middleGroundToken,
        'middleGroundExpiresAt': session.middleGroundExpiresAt,
        'refreshToken': session.refreshToken,
        'refreshExpiresAt': session.refreshExpiresAt,
        'swToken': session.swToken,
        'updatedAt': session.updatedAt,
      });

  static EcardStoredSession decode(Map<String, dynamic> map) =>
      EcardStoredSession(
        username: (map['username'] as String? ?? '').trim(),
        deviceId: (map['deviceId'] as String? ?? '').trim(),
        middleGroundToken: map['middleGroundToken'] as String? ?? '',
        middleGroundExpiresAt:
            (map['middleGroundExpiresAt'] as num?)?.toInt() ?? 0,
        refreshToken: map['refreshToken'] as String? ?? '',
        refreshExpiresAt: (map['refreshExpiresAt'] as num?)?.toInt() ?? 0,
        swToken: map['swToken'] as String? ?? '',
        updatedAt: (map['updatedAt'] as num?)?.toInt() ?? 0,
      );

  /// 生成随机 UUIDv4（首次安装作为设备 `uuid` 头使用）。
  static String generateUuidV4([Random? random]) {
    final rng = random ?? Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    String hex(int b) => b.toRadixString(16).padLeft(2, '0');
    final h = bytes.map(hex).join();
    return '${h.substring(0, 8)}-${h.substring(8, 12)}-'
        '${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20, 32)}';
  }

  /// 本地解析 `Bearer <JWT>` 中的 `exp`（秒级时间戳）；失败返回 0。
  static int parseJwtExp(String token) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) return 0;
    final rawJwt = trimmed.contains(' ')
        ? trimmed.split(' ').last.trim()
        : trimmed;
    final parts = rawJwt.split('.');
    if (parts.length < 2) return 0;
    try {
      final padded = parts[1].padRight((parts[1].length + 3) & ~3, '=');
      final payload = jsonDecode(utf8.decode(base64Url.decode(padded)));
      if (payload is! Map) return 0;
      return (payload['exp'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }
}
