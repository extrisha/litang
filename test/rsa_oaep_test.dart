import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:project_usst/data/ecard/rsa_oaep.dart';

const String _testSpki3072 =
    'MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAx7gRmxEksdeuu6nkjs6D'
    'FVV3VSIpVPqfcGegmV8nKuRBWxQAmWYYuNNWvKlv0h816ttnBkZeZJbdHTjRg8yJ'
    'CPAPLn98mnfqcK60667B/WbjLUPeEM97gTmVYlYwABLNA1axGwpc4Nkm+Pd1nhxo'
    'CY1kG5U3Z/S9Oewk/zFqftojjdWozXvHB2gZReV5lgNiKCw/QVcYwGBqmfbAo+gb'
    '/cv740mJ6JmXw/x024eRAmbP7Mm5KkWUhkpoh3JF5//OikP61nUn6vcyiKHYWoFc'
    'l46T7sIdvWcJtu1dQEz0YQGaYEtt2DjgQOTW+90hl3V85PGomk2zYT/OeQHGuzGF'
    'f+1RFM7i6S/X3uI+Cx6WVXShIMadxlMNq3JNtvmtRZ4/NigG/hzCrrFb0qSVVojg'
    '/u5rLTyXj6QWrjtbRereUFegoGjf011WPrFKZ/S0ikBY4mPoKQeg6kLZv2iDQiVd'
    'sKbttbJ8DXFsW4WUj1fO83Mmpypm6T2rn0nhY/zbo/SFAgMBAAE=';

class _SeededRandom implements Random {
  _SeededRandom(this._seed);
  int _seed;

  @override
  int nextInt(int max) {
    _seed = (_seed * 1103515245 + 12345) & 0x7FFFFFFF;
    return _seed % max;
  }

  @override
  bool nextBool() => nextInt(2) == 1;

  @override
  double nextDouble() => nextInt(10000) / 10000.0;
}

void main() {
  group('RsaOaep', () {
    test('解析 3072-bit SPKI 公钥（Base64 与 PEM 均可）', () {
      final keyFromB64 = RsaOaep.parseSpki(_testSpki3072);
      expect(keyFromB64.byteLength, 384);
      expect(keyFromB64.exponent, BigInt.from(65537));

      final pem =
          '-----BEGIN PUBLIC KEY-----\n$_testSpki3072\n-----END PUBLIC KEY-----';
      final keyFromPem = RsaOaep.parseSpki(pem);
      expect(keyFromPem.modulus, keyFromB64.modulus);
    });

    test('加密输出为 512 字符 Base64（384 字节）且确定性随机源可复现', () {
      const tenantId = '9E3B46CB89164F9A94C0DDD2D2E35446';
      final c1 = RsaOaep.encryptBase64(
        tenantId,
        _testSpki3072,
        random: _SeededRandom(42),
      );
      final c2 = RsaOaep.encryptBase64(
        tenantId,
        _testSpki3072,
        random: _SeededRandom(42),
      );
      final c3 = RsaOaep.encryptBase64(
        tenantId,
        _testSpki3072,
        random: _SeededRandom(99),
      );

      expect(c1.length, 512);
      expect(base64Decode(c1).length, 384);
      expect(c1, c2);
      expect(c1, isNot(c3));
    });

    test('非法公钥抛出 FormatException', () {
      expect(
        () => RsaOaep.parseSpki('not-valid-base64!!!'),
        throwsA(isA<FormatException>()),
      );
      expect(() => RsaOaep.parseSpki(''), throwsA(isA<FormatException>()));
    });
  });
}
