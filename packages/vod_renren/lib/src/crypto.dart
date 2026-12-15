import 'dart:typed_data';

/// Minimal SHA-256 (FIPS 180-4), enough for request signing.
abstract final class Sha256 {
  static const _k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];

  /// Digests [data] into 32 bytes.
  static Uint8List digest(List<int> data) {
    final h = <int>[0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    final bitLength = data.length * 8;
    final padded = BytesBuilder()
      ..add(data)
      ..addByte(0x80);
    while (padded.length % 64 != 56) {
      padded.addByte(0);
    }
    final lengthBytes = ByteData(8)..setUint64(0, bitLength);
    padded.add(lengthBytes.buffer.asUint8List());
    final bytes = padded.toBytes();
    final w = Uint32List(64);
    for (var block = 0; block < bytes.length; block += 64) {
      for (var i = 0; i < 16; i++) {
        final o = block + i * 4;
        w[i] = (bytes[o] << 24) | (bytes[o + 1] << 16) | (bytes[o + 2] << 8) | bytes[o + 3];
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr(w[i - 15], 7) ^ _rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        final s1 = _rotr(w[i - 2], 17) ^ _rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
      }
      var a = h[0];
      var b = h[1];
      var c = h[2];
      var d = h[3];
      var e = h[4];
      var f = h[5];
      var g = h[6];
      var hh = h[7];
      for (var i = 0; i < 64; i++) {
        final s1 = _rotr(e, 6) ^ _rotr(e, 11) ^ _rotr(e, 25);
        final ch = (e & f) ^ (~e & g);
        final t1 = (hh + s1 + ch + _k[i] + w[i]) & 0xffffffff;
        final s0 = _rotr(a, 2) ^ _rotr(a, 13) ^ _rotr(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final t2 = (s0 + maj) & 0xffffffff;
        hh = g;
        g = f;
        f = e;
        e = (d + t1) & 0xffffffff;
        d = c;
        c = b;
        b = a;
        a = (t1 + t2) & 0xffffffff;
      }
      h[0] = (h[0] + a) & 0xffffffff;
      h[1] = (h[1] + b) & 0xffffffff;
      h[2] = (h[2] + c) & 0xffffffff;
      h[3] = (h[3] + d) & 0xffffffff;
      h[4] = (h[4] + e) & 0xffffffff;
      h[5] = (h[5] + f) & 0xffffffff;
      h[6] = (h[6] + g) & 0xffffffff;
      h[7] = (h[7] + hh) & 0xffffffff;
    }
    final out = Uint8List(32);
    for (var i = 0; i < 8; i++) {
      out[i * 4] = (h[i] >> 24) & 0xff;
      out[i * 4 + 1] = (h[i] >> 16) & 0xff;
      out[i * 4 + 2] = (h[i] >> 8) & 0xff;
      out[i * 4 + 3] = h[i] & 0xff;
    }
    return out;
  }

  static int _rotr(int x, int n) => ((x >> n) | (x << (32 - n))) & 0xffffffff;
}

/// HMAC-SHA256 (RFC 2104) over [Sha256].
abstract final class HmacSha256 {
  /// MACs [message] with [key] into 32 bytes.
  static Uint8List mac(List<int> key, List<int> message) {
    var k = key.length > 64 ? Sha256.digest(key) : key;
    if (k.length < 64) {
      k = [...k, ...List<int>.filled(64 - k.length, 0)];
    }
    final inner = Sha256.digest([for (final b in k) b ^ 0x36, ...message]);
    return Sha256.digest([for (final b in k) b ^ 0x5c, ...inner]);
  }
}

/// AES-128 block cipher (FIPS 197) with ECB/CBC helpers and PKCS7 padding.
abstract final class Aes128 {
  static final Uint8List _sbox = _buildSbox();
  static final Uint8List _invSbox = _invert(_sbox);

  /// Encrypts [plain] under [key] in ECB mode with PKCS7 padding.
  static Uint8List encryptEcb(List<int> key, List<int> plain) {
    final data = _pad(plain);
    final roundKeys = _expandKey(key);
    final out = Uint8List(data.length);
    for (var i = 0; i < data.length; i += 16) {
      out.setRange(i, i + 16, _encryptBlock(roundKeys, data.sublist(i, i + 16)));
    }
    return out;
  }

  /// Decrypts ECB [cipher] under [key], stripping PKCS7 padding.
  static Uint8List decryptEcb(List<int> key, List<int> cipher) {
    _checkBlocks(cipher);
    final roundKeys = _expandKey(key);
    final out = Uint8List(cipher.length);
    for (var i = 0; i < cipher.length; i += 16) {
      out.setRange(i, i + 16, _decryptBlock(roundKeys, cipher.sublist(i, i + 16)));
    }
    return _unpad(out);
  }

  /// Encrypts [plain] under [key] and [iv] in CBC mode with PKCS7 padding.
  static Uint8List encryptCbc(List<int> key, List<int> iv, List<int> plain) {
    final data = _pad(plain);
    final roundKeys = _expandKey(key);
    final out = Uint8List(data.length);
    var previous = iv;
    for (var i = 0; i < data.length; i += 16) {
      final block = [for (var j = 0; j < 16; j++) data[i + j] ^ previous[j]];
      final encrypted = _encryptBlock(roundKeys, block);
      out.setRange(i, i + 16, encrypted);
      previous = encrypted;
    }
    return out;
  }

  /// Decrypts CBC [cipher] under [key] and [iv], stripping PKCS7 padding.
  static Uint8List decryptCbc(List<int> key, List<int> iv, List<int> cipher) {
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
    return _unpad(out);
  }

  static void _checkBlocks(List<int> cipher) {
    if (cipher.isEmpty || cipher.length % 16 != 0) {
      throw FormatException('cipher length ${cipher.length} is not a positive multiple of 16');
    }
  }

  static Uint8List _pad(List<int> plain) {
    final pad = 16 - plain.length % 16;
    return Uint8List.fromList([...plain, ...List<int>.filled(pad, pad)]);
  }

  static Uint8List _unpad(Uint8List data) {
    if (data.isEmpty) throw const FormatException('empty plaintext');
    final pad = data[data.length - 1];
    if (pad < 1 || pad > 16 || pad > data.length) {
      throw FormatException('invalid PKCS7 padding $pad');
    }
    for (var i = data.length - pad; i < data.length; i++) {
      if (data[i] != pad) throw const FormatException('corrupted PKCS7 padding');
    }
    return data.sublist(0, data.length - pad);
  }

  static List<Uint8List> _expandKey(List<int> key) {
    if (key.length != 16) throw FormatException('AES-128 key must be 16 bytes, got ${key.length}');
    final words = <List<int>>[for (var i = 0; i < 4; i++) key.sublist(i * 4, i * 4 + 4)];
    var rcon = 1;
    for (var i = 4; i < 44; i++) {
      var temp = List<int>.of(words[i - 1]);
      if (i % 4 == 0) {
        temp = [_sbox[temp[1]] ^ rcon, _sbox[temp[2]], _sbox[temp[3]], _sbox[temp[0]]];
        rcon = _xtime(rcon);
      }
      words.add([for (var j = 0; j < 4; j++) words[i - 4][j] ^ temp[j]]);
    }
    return [
      for (var round = 0; round < 11; round++)
        Uint8List.fromList([for (var word = 0; word < 4; word++) ...words[round * 4 + word]]),
    ];
  }

  static Uint8List _encryptBlock(List<Uint8List> roundKeys, List<int> block) {
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys[0]);
    for (var round = 1; round < 10; round++) {
      _subBytes(state, _sbox);
      _shiftRows(state);
      _mixColumns(state);
      _addRoundKey(state, roundKeys[round]);
    }
    _subBytes(state, _sbox);
    _shiftRows(state);
    _addRoundKey(state, roundKeys[10]);
    return state;
  }

  static Uint8List _decryptBlock(List<Uint8List> roundKeys, List<int> block) {
    final state = Uint8List.fromList(block);
    _addRoundKey(state, roundKeys[10]);
    for (var round = 9; round >= 1; round--) {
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

  // State is column-major: index = column * 4 + row, as on the wire.
  static void _shiftRows(Uint8List state) {
    final copy = Uint8List.fromList(state);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        state[col * 4 + row] = copy[((col + row) % 4) * 4 + row];
      }
    }
  }

  static void _invShiftRows(Uint8List state) {
    final copy = Uint8List.fromList(state);
    for (var row = 0; row < 4; row++) {
      for (var col = 0; col < 4; col++) {
        state[col * 4 + row] = copy[((col - row) % 4) * 4 + row];
      }
    }
  }

  static void _mixColumns(Uint8List state) {
    for (var col = 0; col < 4; col++) {
      final o = col * 4;
      final a = state[o];
      final b = state[o + 1];
      final c = state[o + 2];
      final d = state[o + 3];
      state[o] = _mul(a, 2) ^ _mul(b, 3) ^ c ^ d;
      state[o + 1] = a ^ _mul(b, 2) ^ _mul(c, 3) ^ d;
      state[o + 2] = a ^ b ^ _mul(c, 2) ^ _mul(d, 3);
      state[o + 3] = _mul(a, 3) ^ b ^ c ^ _mul(d, 2);
    }
  }

  static void _invMixColumns(Uint8List state) {
    for (var col = 0; col < 4; col++) {
      final o = col * 4;
      final a = state[o];
      final b = state[o + 1];
      final c = state[o + 2];
      final d = state[o + 3];
      state[o] = _mul(a, 14) ^ _mul(b, 11) ^ _mul(c, 13) ^ _mul(d, 9);
      state[o + 1] = _mul(a, 9) ^ _mul(b, 14) ^ _mul(c, 11) ^ _mul(d, 13);
      state[o + 2] = _mul(a, 13) ^ _mul(b, 9) ^ _mul(c, 14) ^ _mul(d, 11);
      state[o + 3] = _mul(a, 11) ^ _mul(b, 13) ^ _mul(c, 9) ^ _mul(d, 14);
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
      final inverse = i == 0 ? 0 : _gfPow(i, 254);
      var s = inverse;
      var rotated = inverse;
      for (var j = 0; j < 4; j++) {
        rotated = ((rotated << 1) | (rotated >> 7)) & 0xff;
        s ^= rotated;
      }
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
    final inverse = Uint8List(256);
    for (var i = 0; i < 256; i++) {
      inverse[box[i]] = i;
    }
    return inverse;
  }
}
