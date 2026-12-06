import 'dart:convert';
import 'dart:typed_data';

/// Parsed ML-DSA-65 (NIST FIPS 204) public key.
class MlDsa65PublicKey {
  const MlDsa65PublicKey(this.rawBytes);

  /// Raw 1952-byte FIPS 204 public key (`rho || t1`).
  final Uint8List rawBytes;
}

/// Pure-Dart NIST FIPS 204 ML-DSA-65 signature verifier with zero dependencies.
class MlDsa65 {
  MlDsa65._();

  static const int q = 8380417;
  static const int d = 13;
  static const int n = 256;
  static const int k = 6;
  static const int l = 5;
  static const int tau = 49;
  static const int gamma1 = 524288; // 2^19
  static const int gamma2 = 261888; // (q - 1) / 32
  static const int alpha = 523776; // 2 * gamma2
  static const int beta = 196; // tau * eta (49 * 4)
  static const int omega = 55;
  static const int cTildeBytes = 48;
  static const int publicKeyBytes = 1952;
  static const int signatureBytes = 3309;
  static const int _inv256 = 8347681;
  static const int _zeta = 1753;

  // OID 2.16.840.1.101.3.4.3.18 (id-ml-dsa-65)
  static const List<int> _mlDsa65OidBytes = <int>[
    0x60,
    0x86,
    0x48,
    0x01,
    0x65,
    0x03,
    0x04,
    0x03,
    0x12,
  ];

  static final Int32List _zetas = _buildZetas();

  static Int32List _buildZetas() {
    final out = Int32List(n);
    for (var i = 0; i < n; i++) {
      out[i] = _modPow(_zeta, _bitRev8(i), q);
    }
    return out;
  }

  static int _bitRev8(int v) {
    var x = v & 0xff;
    var r = 0;
    for (var i = 0; i < 8; i++) {
      r = (r << 1) | (x & 1);
      x >>= 1;
    }
    return r;
  }

  static int _modPow(int base, int exp, int mod) {
    var result = 1;
    var b = base % mod;
    var e = exp;
    while (e > 0) {
      if ((e & 1) != 0) {
        result = (result * b) % mod;
      }
      e >>= 1;
      b = (b * b) % mod;
    }
    return result;
  }

  /// Parses an X.509 SubjectPublicKeyInfo PEM for `id-ml-dsa-65`.
  static MlDsa65PublicKey parseSpkiPem(String pem) {
    final body = pem
        .replaceAll('-----BEGIN PUBLIC KEY-----', '')
        .replaceAll('-----END PUBLIC KEY-----', '')
        .replaceAll(RegExp(r'\s+'), '');
    if (body.isEmpty) {
      throw const FormatException('ML-DSA-65 公钥内容为空');
    }
    final der = Uint8List.fromList(base64Decode(body));
    final reader = _DerReader(der);

    final spki = reader.readTag(0x30);
    if (!reader.isAtEnd) {
      throw const FormatException('SPKI 尾部存在多余字节');
    }

    final spkiReader = _DerReader(spki);
    final algSeq = spkiReader.readTag(0x30);
    final algReader = _DerReader(algSeq);
    final oid = algReader.readTag(0x06);
    if (!_bytesEqual(oid, _mlDsa65OidBytes)) {
      throw const FormatException('不是 ML-DSA-65 (FIPS 204) 公钥 OID');
    }
    if (!algReader.isAtEnd) {
      // FIPS 204 SPKI specifies absent parameters (or at most NULL in legacy encoders).
      final trailing = algReader.readTag(0x05);
      if (trailing.isNotEmpty || !algReader.isAtEnd) {
        throw const FormatException('ML-DSA-65 算法参数无效');
      }
    }

    final bitString = spkiReader.readTag(0x03);
    if (!spkiReader.isAtEnd || bitString.isEmpty || bitString[0] != 0x00) {
      throw const FormatException('ML-DSA-65 BIT STRING 格式无效');
    }
    final rawPk = Uint8List.sublistView(bitString, 1);
    if (rawPk.length != publicKeyBytes) {
      throw FormatException('ML-DSA-65 公钥长度无效：${rawPk.length}');
    }
    return MlDsa65PublicKey(Uint8List.fromList(rawPk));
  }

  /// Verifies a pure ML-DSA-65 signature (NIST FIPS 204 Algorithm 3 / 8).
  static bool verify(
    Uint8List message,
    Uint8List signature,
    MlDsa65PublicKey publicKey, {
    Uint8List? context,
  }) {
    final pk = publicKey.rawBytes;
    if (pk.length != publicKeyBytes || signature.length != signatureBytes) {
      return false;
    }
    final ctx = context ?? Uint8List(0);
    if (ctx.length > 255) {
      return false;
    }

    // 1. Unpack pk = (rho, t1)
    final rho = Uint8List.sublistView(pk, 0, 32);
    final t1 = _unpackT1(pk, 32);

    // 2. Unpack sig = (cTilde, z, h)
    final cTilde = Uint8List.sublistView(signature, 0, cTildeBytes);
    final z = _unpackZAndCheckBound(signature, cTildeBytes);
    if (z == null) {
      return false;
    }
    final h = _unpackHints(signature, cTildeBytes + l * 640);
    if (h == null) {
      return false;
    }

    // 3. tr = H(pk, 64)
    final tr = _shake256(<List<int>>[pk], 64);

    // 4. mu = H(tr || 0x00 || len(ctx) || ctx || M, 64)
    final mu = _shake256(<List<int>>[
      tr,
      <int>[0x00, ctx.length],
      ctx,
      message,
    ], 64);

    // 5. c = SampleInBall(cTilde) -> NTT(c)
    final cHat = _sampleInBall(cTilde);
    _ntt(cHat);

    // 6. NTT(z[s]) for s in 0..l-1
    for (var s = 0; s < l; s++) {
      _ntt(z[s]);
    }

    // 7. Compute wApprox = invNTT(A_hat * z_hat - c_hat * (t1 * 2^d)_hat)
    final w1Packed = Uint8List(k * 128);
    var w1Off = 0;
    final aHat = Int32List(n);
    final t1Scaled = Int32List(n);
    final acc = Int32List(n);

    for (var r = 0; r < k; r++) {
      acc.fillRange(0, n, 0);
      for (var s = 0; s < l; s++) {
        _rejNttPoly(rho, s, r, aHat);
        final zs = z[s];
        for (var j = 0; j < n; j++) {
          acc[j] = _addMod(acc[j], (aHat[j] * zs[j]) % q);
        }
      }

      final t1r = t1[r];
      for (var j = 0; j < n; j++) {
        t1Scaled[j] = (t1r[j] << d) % q;
      }
      _ntt(t1Scaled);

      for (var j = 0; j < n; j++) {
        final ct = (cHat[j] * t1Scaled[j]) % q;
        acc[j] = _subMod(acc[j], ct);
      }
      _invNtt(acc);

      // 8. w1[r] = UseHint(h[r], wApprox[r]) and pack 4-bit coefficients
      final hr = h[r];
      for (var j = 0; j < n; j += 2) {
        final w0 = _useHint(hr[j], acc[j]);
        final w1 = _useHint(hr[j + 1], acc[j + 1]);
        w1Packed[w1Off++] = (w0 & 0x0f) | ((w1 & 0x0f) << 4);
      }
    }

    // 9. cTildePrime = H(mu || w1Packed, 48)
    final cTildePrime = _shake256(<List<int>>[mu, w1Packed], cTildeBytes);

    var diff = 0;
    for (var i = 0; i < cTildeBytes; i++) {
      diff |= cTilde[i] ^ cTildePrime[i];
    }
    return diff == 0;
  }

  static List<Int32List> _unpackT1(Uint8List pk, int offset) {
    final out = List<Int32List>.generate(k, (_) => Int32List(n));
    var off = offset;
    for (var r = 0; r < k; r++) {
      final poly = out[r];
      for (var j = 0; j < n; j += 4) {
        final b0 = pk[off++];
        final b1 = pk[off++];
        final b2 = pk[off++];
        final b3 = pk[off++];
        final b4 = pk[off++];
        poly[j] = b0 | ((b1 & 0x03) << 8);
        poly[j + 1] = (b1 >> 2) | ((b2 & 0x0f) << 6);
        poly[j + 2] = (b2 >> 4) | ((b3 & 0x3f) << 4);
        poly[j + 3] = (b3 >> 6) | (b4 << 2);
      }
    }
    return out;
  }

  static List<Int32List>? _unpackZAndCheckBound(Uint8List sig, int offset) {
    const maxAbs = gamma1 - beta;
    final out = List<Int32List>.generate(l, (_) => Int32List(n));
    var off = offset;
    for (var s = 0; s < l; s++) {
      final poly = out[s];
      for (var j = 0; j < n; j += 2) {
        final b0 = sig[off++];
        final b1 = sig[off++];
        final b2 = sig[off++];
        final b3 = sig[off++];
        final b4 = sig[off++];

        final raw0 = b0 | (b1 << 8) | ((b2 & 0x0f) << 16);
        final raw1 = (b2 >> 4) | (b3 << 4) | (b4 << 12);

        final z0 = gamma1 - raw0;
        final z1 = gamma1 - raw1;
        if (z0.abs() >= maxAbs || z1.abs() >= maxAbs) {
          return null;
        }
        poly[j] = z0 < 0 ? z0 + q : z0;
        poly[j + 1] = z1 < 0 ? z1 + q : z1;
      }
    }
    return out;
  }

  static List<Uint8List>? _unpackHints(Uint8List sig, int offset) {
    final out = List<Uint8List>.generate(k, (_) => Uint8List(n));
    var index = 0;
    for (var r = 0; r < k; r++) {
      final limit = sig[offset + omega + r];
      if (limit < index || limit > omega) {
        return null;
      }
      final first = index;
      final hr = out[r];
      while (index < limit) {
        final pos = sig[offset + index];
        if (index > first && sig[offset + index - 1] >= pos) {
          return null;
        }
        hr[pos] = 1;
        index++;
      }
    }
    for (var i = index; i < omega; i++) {
      if (sig[offset + i] != 0) {
        return null;
      }
    }
    return out;
  }

  static Int32List _sampleInBall(Uint8List cTilde) {
    final xof = _KeccakXof.shake256()
      ..absorb(cTilde)
      ..finalize();
    final signBytes = xof.squeeze(8);
    final signsLo =
        signBytes[0] |
        (signBytes[1] << 8) |
        (signBytes[2] << 16) |
        (signBytes[3] << 24);
    final signsHi =
        signBytes[4] |
        (signBytes[5] << 8) |
        (signBytes[6] << 16) |
        (signBytes[7] << 24);

    final c = Int32List(n);
    for (var i = n - tau; i < n; i++) {
      var j = 0;
      do {
        j = xof.nextByte();
      } while (j > i);
      c[i] = c[j];
      final bitIdx = i - (n - tau);
      final signBit = bitIdx < 32
          ? ((signsLo >> bitIdx) & 1)
          : ((signsHi >> (bitIdx - 32)) & 1);
      c[j] = signBit == 1 ? (q - 1) : 1;
    }
    return c;
  }

  static void _rejNttPoly(Uint8List rho, int s, int r, Int32List out) {
    final xof = _KeccakXof.shake128()
      ..absorb(rho)
      ..absorb(<int>[s, r])
      ..finalize();
    var j = 0;
    while (j < n) {
      final b0 = xof.nextByte();
      final b1 = xof.nextByte();
      final b2 = xof.nextByte();
      final cand = b0 | (b1 << 8) | ((b2 & 0x7f) << 16);
      if (cand < q) {
        out[j++] = cand;
      }
    }
  }

  static void _ntt(Int32List a) {
    var kIdx = 0;
    for (var len = 128; len >= 1; len >>= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final zeta = _zetas[++kIdx];
        for (var j = start; j < start + len; j++) {
          final t = (zeta * a[j + len]) % q;
          a[j + len] = _subMod(a[j], t);
          a[j] = _addMod(a[j], t);
        }
      }
    }
  }

  static void _invNtt(Int32List a) {
    var kIdx = n;
    for (var len = 1; len < n; len <<= 1) {
      for (var start = 0; start < n; start += 2 * len) {
        final zeta = q - _zetas[--kIdx];
        for (var j = start; j < start + len; j++) {
          final t = a[j];
          a[j] = _addMod(t, a[j + len]);
          final diff = _subMod(t, a[j + len]);
          a[j + len] = (zeta * diff) % q;
        }
      }
    }
    for (var j = 0; j < n; j++) {
      a[j] = (a[j] * _inv256) % q;
    }
  }

  static int _useHint(int h, int r) {
    final rp = r % q;
    var r0 = rp % alpha;
    if (r0 > (alpha >> 1)) {
      r0 -= alpha;
    }
    int r1;
    if (rp - r0 == q - 1) {
      r1 = 0;
      r0 -= 1;
    } else {
      r1 = (rp - r0) ~/ alpha;
    }
    if (h == 0) {
      return r1;
    }
    if (r0 > 0) {
      return r1 == 15 ? 0 : r1 + 1;
    }
    return r1 == 0 ? 15 : r1 - 1;
  }

  static int _addMod(int a, int b) {
    final s = a + b;
    return s >= q ? s - q : s;
  }

  static int _subMod(int a, int b) {
    final d = a - b;
    return d < 0 ? d + q : d;
  }

  static Uint8List _shake256(List<List<int>> chunks, int outLen) {
    final xof = _KeccakXof.shake256();
    for (final c in chunks) {
      xof.absorb(c);
    }
    xof.finalize();
    return xof.squeeze(outLen);
  }

  static bool _bytesEqual(Uint8List a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _DerReader {
  _DerReader(this.bytes);

  final Uint8List bytes;
  int offset = 0;

  bool get isAtEnd => offset >= bytes.length;

  Uint8List readTag(int expectedTag) {
    if (offset >= bytes.length || bytes[offset] != expectedTag) {
      throw FormatException('DER tag mismatch: expected $expectedTag');
    }
    offset++;
    if (offset >= bytes.length) {
      throw const FormatException('DER truncated length');
    }
    var len = bytes[offset++];
    if ((len & 0x80) != 0) {
      final count = len & 0x7f;
      if (count == 0 || count > 4 || offset + count > bytes.length) {
        throw const FormatException('DER invalid long length');
      }
      len = 0;
      for (var i = 0; i < count; i++) {
        len = (len << 8) | bytes[offset++];
      }
    }
    if (offset + len > bytes.length) {
      throw const FormatException('DER truncated value');
    }
    final slice = Uint8List.sublistView(bytes, offset, offset + len);
    offset += len;
    return slice;
  }
}

/// 32-bit-safe Keccak-f[1600] XOF supporting SHAKE128 and SHAKE256.
class _KeccakXof {
  _KeccakXof._(this._rate);

  factory _KeccakXof.shake128() => _KeccakXof._(168);
  factory _KeccakXof.shake256() => _KeccakXof._(136);

  final int _rate;
  final Uint32List _lo = Uint32List(25);
  final Uint32List _hi = Uint32List(25);
  final Uint8List _buf = Uint8List(200);
  int _bufPos = 0;
  bool _finalized = false;

  static const List<int> _rcLo = <int>[
    0x00000001, 0x00008082, 0x0000808a, 0x80008000,
    0x0000808b, 0x80000001, 0x80008081, 0x00008009,
    0x0000008a, 0x00000088, 0x80008009, 0x8000000a,
    0x8000808b, 0x0000008b, 0x00008089, 0x00008003,
    0x00008002, 0x00000080, 0x0000800a, 0x8000000a,
    0x80008081, 0x00008080, 0x80000001, 0x80008008,
  ];

  static const List<int> _rcHi = <int>[
    0x00000000, 0x00000000, 0x80000000, 0x80000000,
    0x00000000, 0x00000000, 0x80000000, 0x80000000,
    0x00000000, 0x00000000, 0x00000000, 0x00000000,
    0x00000000, 0x80000000, 0x80000000, 0x80000000,
    0x80000000, 0x80000000, 0x00000000, 0x80000000,
    0x80000000, 0x80000000, 0x00000000, 0x80000000,
  ];

  static const List<int> _rotOffsets = <int>[
    0, 1, 62, 28, 27,
    36, 44, 6, 55, 20,
    3, 10, 43, 25, 39,
    41, 45, 15, 21, 8,
    18, 2, 61, 56, 14,
  ];

  static const List<int> _piDest = <int>[
    0, 10, 20, 5, 15,
    16, 1, 11, 21, 6,
    7, 17, 2, 12, 22,
    23, 8, 18, 3, 13,
    14, 24, 9, 19, 4,
  ];

  void absorb(List<int> data) {
    for (var i = 0; i < data.length; i++) {
      _buf[_bufPos++] = data[i];
      if (_bufPos == _rate) {
        _xorBlockIntoState();
        _keccakF1600();
        _bufPos = 0;
      }
    }
  }

  void finalize() {
    if (_finalized) return;
    _finalized = true;
    _buf.fillRange(_bufPos, _rate, 0);
    _buf[_bufPos] ^= 0x1f;
    _buf[_rate - 1] ^= 0x80;
    _xorBlockIntoState();
    _keccakF1600();
    _extractBlock();
    _bufPos = 0;
  }

  int nextByte() {
    if (_bufPos >= _rate) {
      _keccakF1600();
      _extractBlock();
      _bufPos = 0;
    }
    return _buf[_bufPos++];
  }

  Uint8List squeeze(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = nextByte();
    }
    return out;
  }

  void _xorBlockIntoState() {
    final lanes = _rate >> 3;
    for (var i = 0; i < lanes; i++) {
      final b = i << 3;
      final lo =
          _buf[b] |
          (_buf[b + 1] << 8) |
          (_buf[b + 2] << 16) |
          (_buf[b + 3] << 24);
      final hi =
          _buf[b + 4] |
          (_buf[b + 5] << 8) |
          (_buf[b + 6] << 16) |
          (_buf[b + 7] << 24);
      _lo[i] ^= lo;
      _hi[i] ^= hi;
    }
  }

  void _extractBlock() {
    final lanes = _rate >> 3;
    for (var i = 0; i < lanes; i++) {
      final b = i << 3;
      final lo = _lo[i];
      final hi = _hi[i];
      _buf[b] = lo & 0xff;
      _buf[b + 1] = (lo >>> 8) & 0xff;
      _buf[b + 2] = (lo >>> 16) & 0xff;
      _buf[b + 3] = (lo >>> 24) & 0xff;
      _buf[b + 4] = hi & 0xff;
      _buf[b + 5] = (hi >>> 8) & 0xff;
      _buf[b + 6] = (hi >>> 16) & 0xff;
      _buf[b + 7] = (hi >>> 24) & 0xff;
    }
  }

  void _keccakF1600() {
    final cLo = Uint32List(5);
    final cHi = Uint32List(5);
    final bLo = Uint32List(25);
    final bHi = Uint32List(25);

    for (var round = 0; round < 24; round++) {
      // Theta
      for (var x = 0; x < 5; x++) {
        cLo[x] = _lo[x] ^ _lo[x + 5] ^ _lo[x + 10] ^ _lo[x + 15] ^ _lo[x + 20];
        cHi[x] = _hi[x] ^ _hi[x + 5] ^ _hi[x + 10] ^ _hi[x + 15] ^ _hi[x + 20];
      }
      for (var x = 0; x < 5; x++) {
        final xp = (x + 1) % 5;
        final xm = (x + 4) % 5;
        final tLo = cLo[xm] ^ (((cLo[xp] << 1) | (cHi[xp] >>> 31)) & 0xffffffff);
        final tHi = cHi[xm] ^ (((cHi[xp] << 1) | (cLo[xp] >>> 31)) & 0xffffffff);
        for (var y = 0; y < 25; y += 5) {
          _lo[x + y] ^= tLo;
          _hi[x + y] ^= tHi;
        }
      }

      // Rho + Pi
      for (var i = 0; i < 25; i++) {
        final r = _rotOffsets[i];
        final dest = _piDest[i];
        final sLo = _lo[i];
        final sHi = _hi[i];
        if (r == 0) {
          bLo[dest] = sLo;
          bHi[dest] = sHi;
        } else if (r < 32) {
          bLo[dest] = ((sLo << r) | (sHi >>> (32 - r))) & 0xffffffff;
          bHi[dest] = ((sHi << r) | (sLo >>> (32 - r))) & 0xffffffff;
        } else if (r == 32) {
          bLo[dest] = sHi;
          bHi[dest] = sLo;
        } else {
          final k = r - 32;
          bLo[dest] = ((sHi << k) | (sLo >>> (32 - k))) & 0xffffffff;
          bHi[dest] = ((sLo << k) | (sHi >>> (32 - k))) & 0xffffffff;
        }
      }

      // Chi
      for (var y = 0; y < 25; y += 5) {
        for (var x = 0; x < 5; x++) {
          final i0 = y + x;
          final i1 = y + ((x + 1) % 5);
          final i2 = y + ((x + 2) % 5);
          _lo[i0] = bLo[i0] ^ ((~bLo[i1]) & bLo[i2]);
          _hi[i0] = bHi[i0] ^ ((~bHi[i1]) & bHi[i2]);
        }
      }

      // Iota
      _lo[0] ^= _rcLo[round];
      _hi[0] ^= _rcHi[round];
    }
  }
}
