import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'ext_models.dart';

/// 校验扩展结构。旧信封中的 keyId 仅作元数据保留。
class ExtVerifier {
  ExtVerifier._();

  static ExtPackage verifyAndParse(String rawJson) {
    final bytes = utf8.encode(rawJson);
    if (bytes.length > kExtMaxPackageBytes) {
      throw const ExtException.parse('扩展包体积超出 2 MB 上限');
    }
    try {
      final root = jsonDecode(rawJson);
      if (root is! Map<String, dynamic>) {
        throw const ExtException.parse('扩展包必须是 JSON 对象');
      }
      Object? payload = root;
      var keyId = 'local';
      if (root.containsKey('format') || root.containsKey('payload')) {
        if (root['format'] != 'ltplug') {
          throw const ExtException.parse('不支持的扩展包格式');
        }
        final key = root['keyId'];
        if (key is String && key.trim().isNotEmpty) keyId = key.trim();
        payload = root['payload'];
        if (payload is String) payload = jsonDecode(payload);
      }
      if (payload is! Map<String, dynamic>) {
        throw const ExtException.parse('扩展载荷必须是 JSON 对象');
      }
      return ExtPackage.fromPayloadMap(
        payload,
        keyId: keyId,
        rawEnvelopeJson: rawJson,
        sha256Fingerprint: sha256.convert(bytes).toString(),
      );
    } on FormatException catch (e) {
      throw ExtException.parse('扩展包 JSON 格式错误', e);
    } on TypeError catch (e) {
      throw ExtException.parse('扩展包字段类型错误', e);
    }
  }
}
