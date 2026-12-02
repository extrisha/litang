import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ext/ext_verifier.dart';
import 'package:project_usst/data/ext/rsa_spki.dart';

void main() {
  test('RsaSpki.parse 解析合法 PEM 与裸 Base64 公钥', () {
    final pem = ExtVerifier.trustedPublicKeys.values.first;
    final fromPem = RsaSpki.parse(pem);
    expect(fromPem.byteLength, greaterThanOrEqualTo(256));
    expect(fromPem.exponent, BigInt.from(65537));

    final bare = pem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll(RegExp(r'\s+'), '');
    final fromBare = RsaSpki.parse(bare);
    expect(fromBare.modulus, fromPem.modulus);
    expect(fromBare.exponent, fromPem.exponent);
  });

  test('RsaSpki.parse 对空串、非法 Base64 与畸形 ASN.1 DER 抛 FormatException', () {
    for (final bad in <String>[
      '',
      '   ',
      '-----BEGIN PUBLIC KEY-----\n-----END PUBLIC KEY-----',
      '***not-base64***',
      // 错误外层标签 (0x04 OCTET STRING 而非 0x30 SEQUENCE)
      base64Encode(Uint8List.fromList(<int>[0x04, 0x01, 0x00])),
      // 截断 DER
      base64Encode(Uint8List.fromList(<int>[0x30, 0x10, 0x30, 0x00])),
      // BIT STRING 未使用位数非 0x00
      base64Encode(
        Uint8List.fromList(<int>[
          0x30,
          0x06,
          0x30,
          0x00,
          0x03,
          0x02,
          0x01,
          0x00,
        ]),
      ),
      // exponent == 1（非法 RSA 指数）
      base64Encode(
        Uint8List.fromList(<int>[
          0x30,
          0x0e,
          0x30,
          0x00,
          0x03,
          0x0a,
          0x00,
          0x30,
          0x07,
          0x02,
          0x02,
          0x00,
          0xff,
          0x02,
          0x01,
          0x01,
        ]),
      ),
    ]) {
      expect(() => RsaSpki.parse(bad), throwsFormatException);
    }
  });
}
