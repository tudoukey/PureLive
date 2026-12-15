// SHA-512 constants are 64-bit literals; this package targets native
// platforms where Dart ints are 64-bit, never JavaScript.
// ignore_for_file: avoid_js_rounded_ints

import 'dart:typed_data';

/// Minimal self-contained crypto for the Fanqie protocol: MD5 (request
/// stubs and signing), SHA-512 (device-registration envelope), AES
/// (registration envelope and chapter content) and SM3 (signing).
/// No third-party dependency, matching the other SwipeWorld packages.

/// Lowercase hex encoding.
String hexEncode(List<int> data) => data.map((b) => (b & 0xff).toRadixString(16).padLeft(2, '0')).join();

/// Hex decoding; throws [FormatException] on odd length or bad digits.
Uint8List hexDecode(String hex) {
  final s = hex.trim();
  if (s.length.isOdd) throw FormatException('odd hex length', hex);
  final out = Uint8List(s.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

int _rol32(int v, int n) {
  final x = v & 0xffffffff;
  return ((x << n) | (x >>> (32 - n))) & 0xffffffff;
}

/// MD5 (RFC 1321).
abstract final class Md5 {
  static const _s = <int>[
    7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, //
    5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20,
    4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23,
    6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21,
  ];
  static const _k = <int>[
    0xd76aa478,
    0xe8c7b756,
    0x242070db,
    0xc1bdceee,
    0xf57c0faf,
    0x4787c62a,
    0xa8304613,
    0xfd469501,
    0x698098d8,
    0x8b44f7af,
    0xffff5bb1,
    0x895cd7be,
    0x6b901122,
    0xfd987193,
    0xa679438e,
    0x49b40821,
    0xf61e2562,
    0xc040b340,
    0x265e5a51,
    0xe9b6c7aa,
    0xd62f105d,
    0x02441453,
    0xd8a1e681,
    0xe7d3fbc8,
    0x21e1cde6,
    0xc33707d6,
    0xf4d50d87,
    0x455a14ed,
    0xa9e3e905,
    0xfcefa3f8,
    0x676f02d9,
    0x8d2a4c8a,
    0xfffa3942,
    0x8771f681,
    0x6d9d6122,
    0xfde5380c,
    0xa4beea44,
    0x4bdecfa9,
    0xf6bb4b60,
    0xbebfbc70,
    0x289b7ec6,
    0xeaa127fa,
    0xd4ef3085,
    0x04881d05,
    0xd9d4d039,
    0xe6db99e5,
    0x1fa27cf8,
    0xc4ac5665,
    0xf4292244,
    0x432aff97,
    0xab9423a7,
    0xfc93a039,
    0x655b59c3,
    0x8f0ccc92,
    0xffeff47d,
    0x85845dd1,
    0x6fa87e4f,
    0xfe2ce6e0,
    0xa3014314,
    0x4e0811a1,
    0xf7537e82,
    0xbd3af235,
    0x2ad7d2bb,
    0xeb86d391,
  ];

  /// Digests [data] into 16 bytes.
  static Uint8List digest(List<int> data) {
    final bitLength = data.length * 8;
    final padded = BytesBuilder()
      ..add(data)
      ..addByte(0x80);
    while (padded.length % 64 != 56) {
      padded.addByte(0);
    }
    final lengthBytes = ByteData(8)..setUint64(0, bitLength, Endian.little);
    padded.add(lengthBytes.buffer.asUint8List());
    final bytes = padded.toBytes();
    var a0 = 0x67452301;
    var b0 = 0xefcdab89;
    var c0 = 0x98badcfe;
    var d0 = 0x10325476;
    final m = Uint32List(16);
    for (var block = 0; block < bytes.length; block += 64) {
      for (var i = 0; i < 16; i++) {
        final o = block + i * 4;
        m[i] = bytes[o] | (bytes[o + 1] << 8) | (bytes[o + 2] << 16) | (bytes[o + 3] << 24);
      }
      var a = a0;
      var b = b0;
      var c = c0;
      var d = d0;
      for (var i = 0; i < 64; i++) {
        final int f;
        final int g;
        if (i < 16) {
          f = (b & c) | (~b & d);
          g = i;
        } else if (i < 32) {
          f = (d & b) | (~d & c);
          g = (5 * i + 1) % 16;
        } else if (i < 48) {
          f = b ^ c ^ d;
          g = (3 * i + 5) % 16;
        } else {
          f = c ^ (b | ~d);
          g = (7 * i) % 16;
        }
        final tmp = d;
        d = c;
        c = b;
        b = (b + _rol32((a + (f & 0xffffffff) + _k[i] + m[g]) & 0xffffffff, _s[i])) & 0xffffffff;
        a = tmp;
      }
      a0 = (a0 + a) & 0xffffffff;
      b0 = (b0 + b) & 0xffffffff;
      c0 = (c0 + c) & 0xffffffff;
      d0 = (d0 + d) & 0xffffffff;
    }
    final out = Uint8List(16);
    final words = [a0, b0, c0, d0];
    for (var i = 0; i < 4; i++) {
      out[i * 4] = words[i] & 0xff;
      out[i * 4 + 1] = (words[i] >> 8) & 0xff;
      out[i * 4 + 2] = (words[i] >> 16) & 0xff;
      out[i * 4 + 3] = (words[i] >> 24) & 0xff;
    }
    return out;
  }
}

/// SHA-512 (FIPS 180-4). Dart ints are 64-bit two's complement, so the
/// additions wrap exactly like the reference uint64 arithmetic.
abstract final class Sha512 {
  static const _k = <int>[
    0x428a2f98d728ae22,
    0x7137449123ef65cd,
    0xb5c0fbcfec4d3b2f,
    0xe9b5dba58189dbbc,
    0x3956c25bf348b538,
    0x59f111f1b605d019,
    0x923f82a4af194f9b,
    0xab1c5ed5da6d8118,
    0xd807aa98a3030242,
    0x12835b0145706fbe,
    0x243185be4ee4b28c,
    0x550c7dc3d5ffb4e2,
    0x72be5d74f27b896f,
    0x80deb1fe3b1696b1,
    0x9bdc06a725c71235,
    0xc19bf174cf692694,
    0xe49b69c19ef14ad2,
    0xefbe4786384f25e3,
    0x0fc19dc68b8cd5b5,
    0x240ca1cc77ac9c65,
    0x2de92c6f592b0275,
    0x4a7484aa6ea6e483,
    0x5cb0a9dcbd41fbd4,
    0x76f988da831153b5,
    0x983e5152ee66dfab,
    0xa831c66d2db43210,
    0xb00327c898fb213f,
    0xbf597fc7beef0ee4,
    0xc6e00bf33da88fc2,
    0xd5a79147930aa725,
    0x06ca6351e003826f,
    0x142929670a0e6e70,
    0x27b70a8546d22ffc,
    0x2e1b21385c26c926,
    0x4d2c6dfc5ac42aed,
    0x53380d139d95b3df,
    0x650a73548baf63de,
    0x766a0abb3c77b2a8,
    0x81c2c92e47edaee6,
    0x92722c851482353b,
    0xa2bfe8a14cf10364,
    0xa81a664bbc423001,
    0xc24b8b70d0f89791,
    0xc76c51a30654be30,
    0xd192e819d6ef5218,
    0xd69906245565a910,
    0xf40e35855771202a,
    0x106aa07032bbd1b8,
    0x19a4c116b8d2d0c8,
    0x1e376c085141ab53,
    0x2748774cdf8eeb99,
    0x34b0bcb5e19b48a8,
    0x391c0cb3c5c95a63,
    0x4ed8aa4ae3418acb,
    0x5b9cca4f7763e373,
    0x682e6ff3d6b2b8a3,
    0x748f82ee5defb2fc,
    0x78a5636f43172f60,
    0x84c87814a1f0ab72,
    0x8cc702081a6439ec,
    0x90befffa23631e28,
    0xa4506cebde82bde9,
    0xbef9a3f7b2c67915,
    0xc67178f2e372532b,
    0xca273eceea26619c,
    0xd186b8c721c0c207,
    0xeada7dd6cde0eb1e,
    0xf57d4f7fee6ed178,
    0x06f067aa72176fba,
    0x0a637dc5a2c898a6,
    0x113f9804bef90dae,
    0x1b710b35131c471b,
    0x28db77f523047d84,
    0x32caab7b40c72493,
    0x3c9ebe0a15c9bebc,
    0x431d67c49c100d4c,
    0x4cc5d4becb3e42b6,
    0x597f299cfc657e2a,
    0x5fcb6fab3ad6faec,
    0x6c44198c4a475817,
  ];

  static int _rotr(int v, int n) => (v >>> n) | (v << (64 - n));

  /// Digests [data] into 64 bytes.
  static Uint8List digest(List<int> data) {
    final bitLength = data.length * 8;
    final padded = BytesBuilder()
      ..add(data)
      ..addByte(0x80);
    while (padded.length % 128 != 112) {
      padded.addByte(0);
    }
    final lengthBytes = ByteData(16)..setUint64(8, bitLength);
    padded.add(lengthBytes.buffer.asUint8List());
    final bytes = padded.toBytes();
    final h = <int>[
      0x6a09e667f3bcc908,
      0xbb67ae8584caa73b,
      0x3c6ef372fe94f82b,
      0xa54ff53a5f1d36f1,
      0x510e527fade682d1,
      0x9b05688c2b3e6c1f,
      0x1f83d9abfb41bd6b,
      0x5be0cd19137e2179,
    ];
    final w = List<int>.filled(80, 0);
    for (var block = 0; block < bytes.length; block += 128) {
      for (var i = 0; i < 16; i++) {
        var v = 0;
        for (var j = 0; j < 8; j++) {
          v = (v << 8) | bytes[block + i * 8 + j];
        }
        w[i] = v;
      }
      for (var i = 16; i < 80; i++) {
        final s0 = _rotr(w[i - 15], 1) ^ _rotr(w[i - 15], 8) ^ (w[i - 15] >>> 7);
        final s1 = _rotr(w[i - 2], 19) ^ _rotr(w[i - 2], 61) ^ (w[i - 2] >>> 6);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
      }
      var a = h[0];
      var b = h[1];
      var c = h[2];
      var d = h[3];
      var e = h[4];
      var f = h[5];
      var g = h[6];
      var hh = h[7];
      for (var i = 0; i < 80; i++) {
        final s1 = _rotr(e, 14) ^ _rotr(e, 18) ^ _rotr(e, 41);
        final ch = (e & f) ^ (~e & g);
        final t1 = hh + s1 + ch + _k[i] + w[i];
        final s0 = _rotr(a, 28) ^ _rotr(a, 34) ^ _rotr(a, 39);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final t2 = s0 + maj;
        hh = g;
        g = f;
        f = e;
        e = d + t1;
        d = c;
        c = b;
        b = a;
        a = t1 + t2;
      }
      h[0] += a;
      h[1] += b;
      h[2] += c;
      h[3] += d;
      h[4] += e;
      h[5] += f;
      h[6] += g;
      h[7] += hh;
    }
    final out = Uint8List(64);
    for (var i = 0; i < 8; i++) {
      for (var j = 0; j < 8; j++) {
        out[i * 8 + j] = (h[i] >>> (56 - 8 * j)) & 0xff;
      }
    }
    return out;
  }
}

/// SM3 (GB/T 32905-2016), used by the request signer.
abstract final class Sm3 {
  /// Digests [data] into 32 bytes.
  static Uint8List digest(List<int> data) {
    final state = <int>[
      0x7380166f, 0x4914b2b9, 0x172442d7, 0xda8a0600, //
      0xa96f30bc, 0x163138aa, 0xe38dee4d, 0xb0fb0e4e,
    ];
    final padded = BytesBuilder()
      ..add(data)
      ..addByte(0x80);
    while (padded.length % 64 != 56) {
      padded.addByte(0);
    }
    final lengthBytes = ByteData(8)..setUint64(0, data.length * 8);
    padded.add(lengthBytes.buffer.asUint8List());
    final bytes = padded.toBytes();

    int p0(int x) => (x ^ _rol32(x, 9) ^ _rol32(x, 17)) & 0xffffffff;
    int p1(int x) => (x ^ _rol32(x, 15) ^ _rol32(x, 23)) & 0xffffffff;

    final w = Uint32List(68);
    final wp = Uint32List(64);
    for (var block = 0; block < bytes.length; block += 64) {
      for (var i = 0; i < 16; i++) {
        final o = block + i * 4;
        w[i] = (bytes[o] << 24) | (bytes[o + 1] << 16) | (bytes[o + 2] << 8) | bytes[o + 3];
      }
      for (var j = 16; j < 68; j++) {
        w[j] = (p1(w[j - 16] ^ w[j - 9] ^ _rol32(w[j - 3], 15)) ^ _rol32(w[j - 13], 7) ^ w[j - 6]) & 0xffffffff;
      }
      for (var j = 0; j < 64; j++) {
        wp[j] = w[j] ^ w[j + 4];
      }
      var a = state[0];
      var b = state[1];
      var c = state[2];
      var d = state[3];
      var e = state[4];
      var f = state[5];
      var g = state[6];
      var h = state[7];
      for (var j = 0; j < 64; j++) {
        final tj = j < 16 ? 0x79cc4519 : 0x7a879d8a;
        final ss1 = _rol32((_rol32(a, 12) + e + _rol32(tj, j % 32)) & 0xffffffff, 7);
        final ss2 = ss1 ^ _rol32(a, 12);
        final ff = j < 16 ? a ^ b ^ c : (a & b) | (a & c) | (b & c);
        final gg = j < 16 ? e ^ f ^ g : (e & f) | (~e & g);
        final tt1 = (ff + d + ss2 + wp[j]) & 0xffffffff;
        final tt2 = (gg + h + ss1 + w[j]) & 0xffffffff;
        d = c;
        c = _rol32(b, 9);
        b = a;
        a = tt1;
        h = g;
        g = _rol32(f, 19);
        f = e;
        e = p0(tt2);
      }
      final round = [a, b, c, d, e, f, g, h];
      for (var i = 0; i < 8; i++) {
        state[i] = (state[i] ^ round[i]) & 0xffffffff;
      }
    }
    final out = Uint8List(32);
    for (var i = 0; i < 8; i++) {
      out[i * 4] = (state[i] >> 24) & 0xff;
      out[i * 4 + 1] = (state[i] >> 16) & 0xff;
      out[i * 4 + 2] = (state[i] >> 8) & 0xff;
      out[i * 4 + 3] = state[i] & 0xff;
    }
    return out;
  }
}

/// AES (FIPS 197) block cipher with CBC helpers. Key may be 16, 24 or
/// 32 bytes; the chapter content key is 16 or 32 bytes.
abstract final class Aes {
  static final Uint8List _sbox = _buildSbox();
  static final Uint8List _invSbox = _invert(_sbox);

  /// Encrypts [plain] (multiple of 16, no padding) in CBC mode.
  static Uint8List encryptCbcRaw(List<int> key, List<int> iv, List<int> plain) {
    _checkBlocks(plain);
    final roundKeys = _expandKey(key);
    final out = Uint8List(plain.length);
    var previous = iv;
    for (var i = 0; i < plain.length; i += 16) {
      final block = [for (var j = 0; j < 16; j++) plain[i + j] ^ previous[j]];
      final encrypted = _encryptBlock(roundKeys, block);
      out.setRange(i, i + 16, encrypted);
      previous = encrypted;
    }
    return out;
  }

  /// Decrypts [cipher] (multiple of 16, no unpadding) in CBC mode.
  static Uint8List decryptCbcRaw(List<int> key, List<int> iv, List<int> cipher) {
    _checkBlocks(cipher);
    final roundKeys = _expandKey(key);
    final out = Uint8List(cipher.length);
    var previous = iv;
    for (var i = 0; i < cipher.length; i += 16) {
      final block = cipher.sublist(i, i + 16);
      final decrypted = _decryptBlock(roundKeys, block);
      for (var j = 0; j < 16; j++) {
        out[i + j] = decrypted[j] ^ previous[j];
      }
      previous = block;
    }
    return out;
  }

  /// PKCS7-pads [data] to a multiple of 16.
  static Uint8List pkcs7Pad(List<int> data) {
    final pad = 16 - data.length % 16;
    return Uint8List.fromList([...data, ...List<int>.filled(pad, pad)]);
  }

  /// Strips PKCS7 padding; throws [FormatException] when invalid.
  static Uint8List pkcs7Unpad(List<int> data) {
    if (data.isEmpty || data.length % 16 != 0) {
      throw const FormatException('invalid pkcs7 length');
    }
    final pad = data[data.length - 1];
    if (pad < 1 || pad > 16 || pad > data.length) {
      throw const FormatException('invalid pkcs7 padding');
    }
    for (var i = data.length - pad; i < data.length; i++) {
      if (data[i] != pad) throw const FormatException('invalid pkcs7 padding');
    }
    return Uint8List.fromList(data.sublist(0, data.length - pad));
  }

  static void _checkBlocks(List<int> data) {
    if (data.isEmpty || data.length % 16 != 0) {
      throw FormatException('aes input length ${data.length} is not a positive multiple of 16');
    }
  }

  static List<Uint8List> _expandKey(List<int> key) {
    if (key.length != 16 && key.length != 24 && key.length != 32) {
      throw FormatException('aes key must be 16/24/32 bytes, got ${key.length}');
    }
    final nk = key.length ~/ 4;
    final rounds = nk + 6;
    final words = <List<int>>[for (var i = 0; i < nk; i++) key.sublist(i * 4, i * 4 + 4)];
    var rcon = 1;
    for (var i = nk; i < 4 * (rounds + 1); i++) {
      var temp = List<int>.of(words[i - 1]);
      if (i % nk == 0) {
        temp = [_sbox[temp[1]] ^ rcon, _sbox[temp[2]], _sbox[temp[3]], _sbox[temp[0]]];
        rcon = _xtime(rcon);
      } else if (nk > 6 && i % nk == 4) {
        temp = [_sbox[temp[0]], _sbox[temp[1]], _sbox[temp[2]], _sbox[temp[3]]];
      }
      words.add([for (var j = 0; j < 4; j++) words[i - nk][j] ^ temp[j]]);
    }
    return [
      for (var round = 0; round <= rounds; round++)
        Uint8List.fromList([for (var word = 0; word < 4; word++) ...words[round * 4 + word]]),
    ];
  }

  static Uint8List _encryptBlock(List<Uint8List> roundKeys, List<int> block) {
    final rounds = roundKeys.length - 1;
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys[0]);
    for (var round = 1; round < rounds; round++) {
      _subBytes(state, _sbox);
      _shiftRows(state);
      _mixColumns(state);
      _addRoundKey(state, roundKeys[round]);
    }
    _subBytes(state, _sbox);
    _shiftRows(state);
    _addRoundKey(state, roundKeys[rounds]);
    return state;
  }

  static Uint8List _decryptBlock(List<Uint8List> roundKeys, List<int> block) {
    final rounds = roundKeys.length - 1;
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys[rounds]);
    for (var round = rounds - 1; round >= 1; round--) {
      _invShiftRows(state);
      _subBytes(state, _invSbox);
      _addRoundKey(state, roundKeys[round]);
      _invMixColumns(state);
    }
    _invShiftRows(state);
    _subBytes(state, _invSbox);
    _addRoundKey(state, roundKeys[0]);
    return state;
  }

  static void _addRoundKey(Uint8List state, Uint8List roundKey) {
    for (var i = 0; i < 16; i++) {
      state[i] ^= roundKey[i];
    }
  }

  static void _subBytes(Uint8List state, Uint8List box) {
    for (var i = 0; i < 16; i++) {
      state[i] = box[state[i]];
    }
  }

  static void _shiftRows(Uint8List state) {
    final old = Uint8List.fromList(state);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        state[c * 4 + r] = old[((c + r) % 4) * 4 + r];
      }
    }
  }

  static void _invShiftRows(Uint8List state) {
    final old = Uint8List.fromList(state);
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 4; c++) {
        state[c * 4 + r] = old[((c - r) % 4) * 4 + r];
      }
    }
  }

  static void _mixColumns(Uint8List state) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = state[i];
      final a1 = state[i + 1];
      final a2 = state[i + 2];
      final a3 = state[i + 3];
      state[i] = _mul(a0, 2) ^ _mul(a1, 3) ^ a2 ^ a3;
      state[i + 1] = a0 ^ _mul(a1, 2) ^ _mul(a2, 3) ^ a3;
      state[i + 2] = a0 ^ a1 ^ _mul(a2, 2) ^ _mul(a3, 3);
      state[i + 3] = _mul(a0, 3) ^ a1 ^ a2 ^ _mul(a3, 2);
    }
  }

  static void _invMixColumns(Uint8List state) {
    for (var c = 0; c < 4; c++) {
      final i = c * 4;
      final a0 = state[i];
      final a1 = state[i + 1];
      final a2 = state[i + 2];
      final a3 = state[i + 3];
      state[i] = _mul(a0, 14) ^ _mul(a1, 11) ^ _mul(a2, 13) ^ _mul(a3, 9);
      state[i + 1] = _mul(a0, 9) ^ _mul(a1, 14) ^ _mul(a2, 11) ^ _mul(a3, 13);
      state[i + 2] = _mul(a0, 13) ^ _mul(a1, 9) ^ _mul(a2, 14) ^ _mul(a3, 11);
      state[i + 3] = _mul(a0, 11) ^ _mul(a1, 13) ^ _mul(a2, 9) ^ _mul(a3, 14);
    }
  }

  static int _xtime(int x) => ((x << 1) ^ (x & 0x80 != 0 ? 0x1b : 0)) & 0xff;

  static int _mul(int a, int b) {
    var result = 0;
    var x = a;
    var y = b;
    while (y != 0) {
      if (y & 1 != 0) result ^= x;
      x = _xtime(x);
      y >>= 1;
    }
    return result;
  }

  static Uint8List _buildSbox() {
    final box = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      final inv = i == 0 ? 0 : _gfPow(i, 254);
      var s = inv;
      s ^= ((inv << 1) | (inv >> 7)) & 0xff;
      s ^= ((inv << 2) | (inv >> 6)) & 0xff;
      s ^= ((inv << 3) | (inv >> 5)) & 0xff;
      s ^= ((inv << 4) | (inv >> 4)) & 0xff;
      box[i] = (s ^ 0x63) & 0xff;
    }
    return box;
  }

  static int _gfPow(int base, int exponent) {
    var result = 1;
    var x = base;
    var e = exponent;
    while (e != 0) {
      if (e & 1 != 0) result = _mul(result, x);
      x = _mul(x, x);
      e >>= 1;
    }
    return result;
  }

  static Uint8List _invert(Uint8List box) {
    final inv = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      inv[box[i]] = i;
    }
    return inv;
  }
}
