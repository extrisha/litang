import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../ecard/rsa_oaep.dart';
import 'ext_models.dart';

/// `.ltplug` 签名校验与解析器（纯 Dart RSASSA-PKCS1-v1_5 SHA-256）。
///
/// 校验流程：
/// 1. 检查外层 JSON 体积上限（<= [kExtMaxPackageBytes]）与信封字段；
/// 2. 按 `keyId` 查找内置受信任公钥（未配置或未知 `keyId` 一律拒绝）；
/// 3. 先校验 `signature` 对 `utf8.encode(payload)` 的 RSA-SHA256 签名；
/// 4. 验签通过后才 `jsonDecode(payload)` 并执行严格的载荷字段校验。
class ExtVerifier {
  ExtVerifier._();

  /// 开发者受信任公钥表（keyId -> SPKI PEM）。
  ///
  /// 使用 `node tools/plugin/keygen.mjs --out scratch/ext-private.pem` 生成密钥对后，
  /// 将输出的公钥复制到此处；私钥严禁入库。
  static const Map<String, String> trustedPublicKeys = <String, String>{
    'primary-2026': '''
-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAvVlCc87vb+xgC9O1S44e
PBI3vlpAvhoqOjZym++DKduppWhWugDVpnOgL968BnPnTFNIjM1WEgZfAKom73pf
8x75WKc8M6ZoMDiICI56JSO/23/2mffqGgbDq8wzm+hS/wez+xA3jABWA/tX9edt
X7GhVPr0goC0cHPwacVGSRz3sHf5IQJCdnWTmeQFzxFFDIyL8ZRhhe45vkhiifh2
xABxPnBLkuuIANsgznOiZ4xBS9DOUvyNSW+HU8obfwZURYxddB5xnct0qEtZI98U
XBtE3cwY+RdYcRqkbIA+jQ5UBcgQv7zlLnTvbLeIfslduCeGTozE4bJK2RZvVuuF
Idn8yd5p7VHcs/5wIGsMwjFnZ87QEf4/DrF2SdCB5cj1axpDgXBZ993X4bb6UPhA
G0gCDdNKo0x5uCmCop6TGtPhdkTBbT1jQWeOnXiQziSz+v4S3RRnfWIS1AvI3onF
fVZtYtUf4iHp0hxepufIOgu4DyzV62O22spgZD6w+xUpAgMBAAE=
-----END PUBLIC KEY-----
''',
  };

  static const int _minRsaBytes = 256; // 2048-bit

  /// ASN.1 DER DigestInfo 前缀（SHA-256，19 字节，RFC 8017 Appendix B.1）。
  static const List<int> _sha256DigestInfoPrefix = <int>[
    0x30,
    0x31,
    0x30,
    0x0d,
    0x06,
    0x09,
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x02,
    0x01,
    0x05,
    0x00,
    0x04,
    0x20,
  ];

  /// 校验并解析 `.ltplug` 文本内容。
  static ExtPackage verifyAndParse(
    String rawJson, {
    Map<String, String>? trustedKeys,
  }) {
    final rawBytes = utf8.encode(rawJson);
    if (rawBytes.isEmpty) {
      throw const ExtException.parse('扩展包内容为空');
    }
    if (rawBytes.length > kExtMaxPackageBytes) {
      throw const ExtException.parse('扩展包体积超出 2 MB 上限');
    }

    final Object? decodedEnvelope;
    try {
      decodedEnvelope = jsonDecode(rawJson);
    } catch (e) {
      throw ExtException.parse('扩展包不是合法的 JSON 文件', e);
    }
    if (decodedEnvelope is! Map) {
      throw const ExtException.parse('扩展包顶层结构无效');
    }

    final format = decodedEnvelope['format']?.toString();
    if (format != 'ltplug') {
      throw const ExtException.parse('不是受支持的 .ltplug 扩展包');
    }

    final keyId = (decodedEnvelope['keyId'] ?? '').toString().trim();
    if (keyId.isEmpty) {
      throw const ExtException.auth('扩展包缺少签名密钥标识');
    }

    final payloadRaw = decodedEnvelope['payload'];
    if (payloadRaw is! String || payloadRaw.isEmpty) {
      throw const ExtException.parse('扩展包缺少有效载荷');
    }

    final signatureB64 = decodedEnvelope['signature'];
    if (signatureB64 is! String || signatureB64.trim().isEmpty) {
      throw const ExtException.auth('扩展包缺少签名');
    }

    final keys = trustedKeys ?? trustedPublicKeys;
    if (keys.isEmpty) {
      throw const ExtException.auth('当前构建未配置受信任的扩展公钥，无法导入');
    }
    final publicKeyPem = keys[keyId];
    if (publicKeyPem == null || publicKeyPem.trim().isEmpty) {
      throw ExtException.auth('未受信任的签名密钥：$keyId');
    }

    final RsaPublicKey rsaKey;
    try {
      rsaKey = RsaOaep.parseSpki(publicKeyPem);
    } catch (e) {
      throw ExtException.auth('受信任公钥格式无效', e);
    }

    final Uint8List sigBytes;
    try {
      sigBytes = Uint8List.fromList(
        base64Decode(signatureB64.replaceAll(RegExp(r'\s+'), '')),
      );
    } catch (e) {
      throw ExtException.auth('扩展包签名编码无效', e);
    }

    final payloadBytes = Uint8List.fromList(utf8.encode(payloadRaw));
    if (!verifyRsaSha256(payloadBytes, sigBytes, rsaKey)) {
      throw const ExtException.auth('扩展包签名校验失败，文件可能已被篡改或来源不受信任');
    }

    final Object? payloadJson;
    try {
      payloadJson = jsonDecode(payloadRaw);
    } catch (e) {
      throw ExtException.parse('扩展载荷 JSON 解析失败', e);
    }
    if (payloadJson is! Map) {
      throw const ExtException.parse('扩展载荷格式无效');
    }

    final normalizedPayload = payloadJson.map(
      (key, value) => MapEntry(key.toString(), value),
    );
    final fingerprint = sha256.convert(rawBytes).toString();

    return ExtPackage.fromPayloadMap(
      normalizedPayload,
      keyId: keyId,
      rawEnvelopeJson: rawJson,
      sha256Fingerprint: fingerprint,
    );
  }

  /// 验证 RSASSA-PKCS1-v1_5 SHA-256 签名（要求密钥长度 >= 2048 bit）。
  static bool verifyRsaSha256(
    Uint8List message,
    Uint8List signature,
    RsaPublicKey key,
  ) {
    final k = key.byteLength;
    if (k < _minRsaBytes || signature.length != k) {
      return false;
    }

    final s = _bytesToBigInt(signature);
    if (s < BigInt.zero || s >= key.modulus) {
      return false;
    }

    final m = s.modPow(key.exponent, key.modulus);
    final em = _bigIntToBytes(m, k);

    final digest = sha256.convert(message).bytes;
    final tLen = _sha256DigestInfoPrefix.length + digest.length; // 51
    final psLen = k - tLen - 3;
    if (psLen < 8) {
      return false;
    }

    final expected = Uint8List(k);
    expected[0] = 0x00;
    expected[1] = 0x01;
    for (var i = 2; i < 2 + psLen; i++) {
      expected[i] = 0xFF;
    }
    expected[2 + psLen] = 0x00;
    expected.setRange(
      3 + psLen,
      3 + psLen + _sha256DigestInfoPrefix.length,
      _sha256DigestInfoPrefix,
    );
    expected.setRange(3 + psLen + _sha256DigestInfoPrefix.length, k, digest);

    var diff = 0;
    for (var i = 0; i < k; i++) {
      diff |= em[i] ^ expected[i];
    }
    return diff == 0;
  }

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b);
    }
    return result;
  }

  static Uint8List _bigIntToBytes(BigInt value, int length) {
    final out = Uint8List(length);
    var v = value;
    for (var i = length - 1; i >= 0; i--) {
      out[i] = (v & BigInt.from(0xFF)).toInt();
      v >>= 8;
    }
    return out;
  }
}
