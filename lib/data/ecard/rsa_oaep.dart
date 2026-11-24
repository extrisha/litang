import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// RSA 公钥（modulus + exponent）。
class RsaPublicKey {
  const RsaPublicKey({required this.modulus, required this.exponent});

  final BigInt modulus;
  final BigInt exponent;

  /// 密钥字节长度（如 3072-bit 为 384 字节）。
  int get byteLength => (modulus.bitLength + 7) ~/ 8;
}

/// 纯 Dart 实现的 RSAES-OAEP-SHA1（RFC 8017 §7.1.1），与 WeLink `wk_login.dll` 一致。
class RsaOaep {
  RsaOaep._();

  static const int _hLen = 20;

  /// 解析 SubjectPublicKeyInfo（SPKI）Base64 或 PEM 公钥。
  static RsaPublicKey parseSpki(String base64OrPem) {
    final cleaned = base64OrPem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) {
      throw const FormatException('公钥为空');
    }
    final der = base64Decode(cleaned);
    final outer = _DerReader(der).readTlv(0x30);
    final innerReader = _DerReader(outer);
    // 跳过 AlgorithmIdentifier SEQUENCE
    innerReader.readTlv(0x30);
    final bitString = innerReader.readTlv(0x03);
    if (bitString.length < 2 || bitString[0] != 0x00) {
      throw const FormatException('无效的 SPKI BIT STRING');
    }
    final keySeq = _DerReader(bitString.sublist(1)).readTlv(0x30);
    final keyReader = _DerReader(keySeq);
    final modulus = _bytesToBigInt(keyReader.readIntegerBytes());
    final exponent = _bytesToBigInt(keyReader.readIntegerBytes());
    if (modulus <= BigInt.zero || exponent <= BigInt.one) {
      throw const FormatException('无效的 RSA 公钥参数');
    }
    return RsaPublicKey(modulus: modulus, exponent: exponent);
  }

  /// 使用 OAEP-SHA1 + MGF1-SHA1（空 label）加密明文字节。
  static Uint8List encryptBytes(
    Uint8List plaintext,
    RsaPublicKey key, {
    Random? random,
  }) {
    final k = key.byteLength;
    final maxLen = k - 2 * _hLen - 2;
    if (maxLen <= 0) {
      throw ArgumentError('RSA 密钥长度过短: $k');
    }
    if (plaintext.length > maxLen) {
      throw ArgumentError('明文长度超出 OAEP 上限: ${plaintext.length} > $maxLen');
    }

    final lHash = sha1.convert(const <int>[]).bytes;
    final dbLen = k - _hLen - 1;
    final db = Uint8List(dbLen);
    db.setRange(0, _hLen, lHash);
    final psLen = k - plaintext.length - 2 * _hLen - 2;
    db[_hLen + psLen] = 0x01;
    db.setRange(_hLen + psLen + 1, dbLen, plaintext);

    final rng = random ?? Random.secure();
    final seed = Uint8List(_hLen);
    for (var i = 0; i < _hLen; i++) {
      seed[i] = rng.nextInt(256);
    }

    final dbMask = _mgf1Sha1(seed, dbLen);
    final maskedDb = Uint8List(dbLen);
    for (var i = 0; i < dbLen; i++) {
      maskedDb[i] = db[i] ^ dbMask[i];
    }

    final seedMask = _mgf1Sha1(maskedDb, _hLen);
    final maskedSeed = Uint8List(_hLen);
    for (var i = 0; i < _hLen; i++) {
      maskedSeed[i] = seed[i] ^ seedMask[i];
    }

    final em = Uint8List(k);
    em[0] = 0x00;
    em.setRange(1, 1 + _hLen, maskedSeed);
    em.setRange(1 + _hLen, k, maskedDb);

    final m = _bytesToBigInt(em);
    final c = m.modPow(key.exponent, key.modulus);
    return _bigIntToBytes(c, k);
  }

  /// UTF-8 编码 [plaintext] 并加密为 Base64 字符串。
  static String encryptBase64(
    String plaintext,
    String spkiBase64OrPem, {
    Random? random,
  }) {
    final key = parseSpki(spkiBase64OrPem);
    final bytes = Uint8List.fromList(utf8.encode(plaintext));
    final encrypted = encryptBytes(bytes, key, random: random);
    return base64Encode(encrypted);
  }

  static Uint8List _mgf1Sha1(Uint8List seed, int length) {
    final out = Uint8List(length);
    var offset = 0;
    var counter = 0;
    final counterBytes = Uint8List(4);
    while (offset < length) {
      counterBytes[0] = (counter >> 24) & 0xFF;
      counterBytes[1] = (counter >> 16) & 0xFF;
      counterBytes[2] = (counter >> 8) & 0xFF;
      counterBytes[3] = counter & 0xFF;
      final input = Uint8List(seed.length + 4)
        ..setRange(0, seed.length, seed)
        ..setRange(seed.length, seed.length + 4, counterBytes);
      final digest = sha1.convert(input).bytes;
      final take = min(digest.length, length - offset);
      out.setRange(offset, offset + take, digest);
      offset += take;
      counter++;
    }
    return out;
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

class _DerReader {
  _DerReader(this._bytes);

  final Uint8List _bytes;
  int _offset = 0;

  Uint8List readTlv(int expectedTag) {
    if (_offset >= _bytes.length) {
      throw const FormatException('ASN.1 DER 意外结束');
    }
    final tag = _bytes[_offset++];
    if (tag != expectedTag) {
      throw FormatException(
        'ASN.1 标签不匹配: 期望 0x${expectedTag.toRadixString(16)}',
      );
    }
    final len = _readLength();
    if (_offset + len > _bytes.length) {
      throw const FormatException('ASN.1 DER 长度越界');
    }
    final slice = _bytes.sublist(_offset, _offset + len);
    _offset += len;
    return slice;
  }

  Uint8List readIntegerBytes() {
    final raw = readTlv(0x02);
    if (raw.isEmpty) {
      throw const FormatException('ASN.1 INTEGER 为空');
    }
    // 跳过正整数前导符号填充 0x00
    var start = 0;
    while (start < raw.length - 1 && raw[start] == 0x00) {
      start++;
    }
    return raw.sublist(start);
  }

  int _readLength() {
    if (_offset >= _bytes.length) {
      throw const FormatException('ASN.1 长度字节缺失');
    }
    final first = _bytes[_offset++];
    if (first < 0x80) {
      return first;
    }
    final numBytes = first & 0x7F;
    if (numBytes == 0 || numBytes > 4 || _offset + numBytes > _bytes.length) {
      throw const FormatException('不支持的 ASN.1 长度编码');
    }
    var len = 0;
    for (var i = 0; i < numBytes; i++) {
      len = (len << 8) | _bytes[_offset++];
    }
    return len;
  }
}
