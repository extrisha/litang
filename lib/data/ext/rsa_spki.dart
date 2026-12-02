import 'dart:convert';
import 'dart:typed_data';

/// RSA 公钥（modulus + exponent）。
class RsaPublicKey {
  const RsaPublicKey({required this.modulus, required this.exponent});

  final BigInt modulus;
  final BigInt exponent;

  /// 密钥字节长度（如 3072-bit 为 384 字节）。
  int get byteLength => (modulus.bitLength + 7) ~/ 8;
}

/// ASN.1 DER SubjectPublicKeyInfo（SPKI）RSA 公钥解析器。
class RsaSpki {
  RsaSpki._();

  /// 解析 SubjectPublicKeyInfo（SPKI）Base64 或 PEM 公钥。
  static RsaPublicKey parse(String base64OrPem) {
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

  static BigInt _bytesToBigInt(Uint8List bytes) {
    var result = BigInt.zero;
    for (final b in bytes) {
      result = (result << 8) | BigInt.from(b);
    }
    return result;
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
