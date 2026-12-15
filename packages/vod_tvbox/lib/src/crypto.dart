import 'dart:typed_data';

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
