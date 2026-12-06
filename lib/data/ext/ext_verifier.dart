import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'ext_models.dart';
import 'ml_dsa_65.dart';
import 'rsa_spki.dart';

/// `.ltplug` 签名校验与解析器（RSA-3072 + ML-DSA-65 混合抗量子验签）。
///
/// 校验流程：
/// 1. 检查外层 JSON 体积上限（<= [kExtMaxPackageBytes]）与信封字段；
/// 2. 按 `keyId` 查找内置受信任 RSA-3072 与 ML-DSA-65 公钥（未配置或未知 `keyId` 一律拒绝）；
/// 3. 先校验 `signature` 对 `utf8.encode(payload)` 的 RSA-SHA256 签名；
/// 4. 若该 `keyId` 绑定了 ML-DSA-65 公钥，强制要求并校验 `pqAlg == 'ml-dsa-65'` 与 `pqSignature`（禁止降级）；
/// 5. 验签通过后才 `jsonDecode(payload)` 并执行严格的载荷字段校验。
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

  static const String pqAlgorithmMlDsa65 = 'ml-dsa-65';

  /// 开发者受信任后量子公钥表（keyId -> ML-DSA-65 SPKI PEM，NIST FIPS 204）。
  ///
  /// 使用 `node tools/plugin/keygen.mjs --pq-out scratch/ext-pq-private.pem` 生成。
  static const Map<String, String> trustedPqPublicKeys = <String, String>{
    'primary-2026': '''
-----BEGIN PUBLIC KEY-----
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
Sq5HDVSN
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
    Map<String, String>? trustedPqKeys,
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
      rsaKey = RsaSpki.parse(publicKeyPem);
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

    final effectivePqKeys =
        trustedPqKeys ??
        (trustedKeys == null ? trustedPqPublicKeys : const <String, String>{});
    final pqPublicKeyPem = effectivePqKeys[keyId];
    final pqAlg = (decodedEnvelope['pqAlg'] ?? '').toString().trim();
    final pqSigRaw = decodedEnvelope['pqSignature'];
    final pqSignatureB64 = pqSigRaw is String ? pqSigRaw.trim() : '';

    if (pqPublicKeyPem != null && pqPublicKeyPem.trim().isNotEmpty) {
      if (pqAlg != pqAlgorithmMlDsa65 || pqSignatureB64.isEmpty) {
        throw const ExtException.auth('扩展包缺少强制的后量子签名（ML-DSA-65），已拒绝降级安装');
      }
      final MlDsa65PublicKey pqKey;
      try {
        pqKey = MlDsa65.parseSpkiPem(pqPublicKeyPem);
      } catch (e) {
        throw ExtException.auth('受信任后量子公钥格式无效', e);
      }
      final Uint8List pqSigBytes;
      try {
        pqSigBytes = Uint8List.fromList(
          base64Decode(pqSignatureB64.replaceAll(RegExp(r'\s+'), '')),
        );
      } catch (e) {
        throw ExtException.auth('扩展包后量子签名编码无效', e);
      }
      if (!MlDsa65.verify(payloadBytes, pqSigBytes, pqKey)) {
        throw const ExtException.auth('扩展包后量子签名校验失败，文件可能已被篡改或来源不受信任');
      }
    } else if (pqAlg.isNotEmpty || pqSignatureB64.isNotEmpty) {
      throw ExtException.auth('未受信任的后量子签名密钥：$keyId');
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
