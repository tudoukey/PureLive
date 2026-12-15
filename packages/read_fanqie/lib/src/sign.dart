import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:read_fanqie/src/crypto.dart';

/// Request signing for the Fanqie app API: X-Gorgon, X-Helios,
/// X-Medusa, X-Ladon, X-Argus and friends. Ported from the desktop
/// client's signer (itself a port of openfanqie's MIT-licensed
/// src/sign); the byte-exact test vectors are pinned in the tests.
///
/// All uint32 arithmetic is masked explicitly; uint64 values ride on
/// Dart's wrapping 64-bit ints with `>>>` for unsigned shifts.

const _gorgonSdkVersion = 67503104;
const _appId = '1967';
const _channelId = '1588093228';

final Uint8List _medusaSignKey = hexDecode('8ebdfa3806ecc5cee79423e6029ed82540bc2218bb7eaef71cb691f7aa8aa2f5');
final Uint8List _medusaAesKey = hexDecode('f1593376766ea98d34f31b057a9d5be4');
final Uint8List _medusaAesIv = hexDecode('1fe109a4125283f418de9e051a969e12');

final Uint8List _sbox = base64Decode(
  '+n0Ia5xZs0sEXznQOEqRmQBnpiCf9U2Ccybu3xhmgzOAAxn72f6uqqmwUsYL83klTni0NqxdGieeiNu9PGPsSRXBMB/cuFbUbM3KCUPINaPvHvSW0vwOcnuUhNHqRVpiAj/TEoE0K91+5ijypUYTATsh9mE3KSoN7Yyvv51cuyR2D3XkU4nhmI2xmmVwT1RMWKtub4sjxAcRDLrPoKSO2AU9FLLadMPX577Wf95IFj6FkKFVt3dCIsmGUC4X+WQxLJvxbRxEaOPpqJOXyzJX6+Vxaq3AzMfF/WAdoi1Hp+JRaV56zgpBtpWP97mH4DoGEIq1+FvV8LyS/3wvwugbQOwb2r26mJEMsiuDQTRn+wrYdrVGBVlhI3WQhyrjUBVMrLF5667llUcEaPCGPVGLD8qO5LlO8hKCvA7V9+8oJc9bXelqVQLhM76T5/WtnT45JKji+hdX0HoNCDDWuKON/QeaxB5uImSX0h2wv0VmP2zd2yeApxHcpsVS+MC2yFwAc2B7oBkTqsk1SEvTpM2fmfMQREBUfin0Bh+iq6EvPPavhWI2IX9e3yAas7Tm/3KEj2UmlFp36kN4x0rMLBRrxuh0U/zUHM4xcAMYjJY4MonxOl/X+alpt2M3WMI7w3HLnpIBigtNiJu7T21v4P6lSd5WFgntnMEt7oF92XzRLkJbTcGmXepE/UVOG6E/0YnhfS+q26utWcuxzpooyeD2cDlK1/8w9d28VzsRjbLuALbmGlp8+d7EzS6Au7lMpZ+ECMZvQmzwJ+eLOpxR+2chdUExp8ogQyq3v9l68rX4jCwjg0+PYKAEEzcU4wHFY2ZcdIHfWL1okD3SszT0GZMyKdZJrg1L2AeerB4tC0C4crp2EHGo5FYdSP7lwkeR2ocmnR+Ia8CYviUJlzOjhRZef9xuVOn3qcjow3fQgivsAmKKkg4+sA8F8/GWeDiGNhg8JM8KtFPMYWWkx5TVFX5t73kiNRJqjlIGVXtGZFCV4gzt0xcDopuZ6xz8r9Rzafpf9ywev8jh8592gHFIqpStZPuJxmDDMrNN0uBE3V+oscdoIzTJbRJ/t+sVvqnReJOgDJKk10fjisJwqyZBmnmn2BSFj8BvVtCMEbkuPOKdzw7eA11GPs04Qw8zWtkaZWwiO/wwpojqN6K0jY5RnNZA7vn4hPSul+nKCkVnVwQvg1zVxcSCtqORmB9KrJaBbssbCQivGJVJfVTt+hYxOtq4ZvWl8f4QAQZ0zGPffCgl9s6yT4vlvIdpu4YhBwA25wtQWZsc6GJYGWHyvSdeuh3mmUI9DSq13Fsp8C1MU3tqc04/df9LoTUXVXI5INOw/e8C7Hd+5CvbkMEFnnrUUmskEw==',
);
final Uint8List _branch2Orders = hexDecode(
  '0f0704000908030a060b050d0e010c020f05080c0009020103070e060b0a0d04060500070c000a04080f010b0d09020e060b02050403080101070a000d0c090e0d070e0f0b0208030c0509010004060a0d0902060f0b0a040807000c0503010e0c090f07060f030e020d0405010b0a000c050a090e0802040407030f01060b000b0f0408020a0700090d06010e03050c0b060a0508020c03070f0e090d0001040906080f050800040a0b030d01020c0e090d0c0604070a03030f00080105020e01000d0f090a0b0e0402080703060c0501080a0c0f0905060b000304020e070d04080f000c0f0e0d0a01060207090503040205080d0b0a0606000e0f070c09030a08040f000b01060d0c0709030e05020a070b050f00020e0108030d0c0609040d070f08050f06040b0a0e0c090002030d0c020704010b0e0e08060f09050003',
);
const _branch2Sv = <int>[
  0xa7aefe20,
  0x7149f1d6,
  0x47e4ca07,
  0xe9b58f67,
  0x93b924de,
  0xc614d0f5,
  0x38afe0ef,
  0xb2bbad73,
  0xe24444c3,
  0x9d3aec9b,
  0xdf7b37e4,
  0xd8b16d40,
  0xf8ac31b8,
  0x76b9a90b,
  0x31d833ee,
  0x953fce64,
  0x353595a4,
  0x4609c13b,
  0x36925008,
  0x8c6d0925,
  0x5df5c177,
  0x1cfbf52b,
  0x8a4fa7f0,
  0x114ca35e,
  0x8193f984,
  0x7a7a8733,
  0x316ab4d5,
  0x3c20cfc9,
  0xa6d84453,
  0x3a18500c,
  0x798ec47a,
  0x97a76b28,
  0x66c4ff96,
  0x51716443,
  0x0dd2fc3b,
  0xb5696da7,
  0xbbeb3ac5,
  0x5c53d204,
  0xd32608ce,
  0x7279b9ec,
  0xf4188ecf,
  0xf7d793db,
  0x332cc491,
  0xab76ae15,
  0x9bebe727,
  0x18a01384,
  0x5be9f8a7,
  0x5f90a754,
  0x39b663c0,
  0x36673c83,
  0x7c92f514,
  0x9d7d94d7,
  0xe2e8d9aa,
  0x5f7e9ea9,
  0x7abd4551,
  0x569e05da,
  0x40a25632,
  0x3df5a9a5,
  0xbab37d80,
  0x454286dc,
  0x3f5d4e78,
  0x03d7b75d,
  0xb1fe4af7,
  0xa5ab26a3,
];

int _u32(int v) => v & 0xffffffff;

int _rol32(int v, int n) {
  final x = _u32(v);
  final s = n & 31;
  return s == 0 ? x : _u32((x << s) | (x >>> (32 - s)));
}

int _ror32(int v, int n) {
  final x = _u32(v);
  final s = n & 31;
  return s == 0 ? x : _u32((x >>> s) | (x << (32 - s)));
}

int _ror64(int v, int n) {
  final s = n & 63;
  return s == 0 ? v : (v >>> s) | (v << (64 - s));
}

int _bitReverse(int v) {
  var result = 0;
  for (var i = 0; i < 8; i++) {
    result = (result << 1) | ((v >> i) & 1);
  }
  return result;
}

Uint8List _le32(int v) => Uint8List.fromList([v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);

Uint8List _be32(int v) => Uint8List.fromList([(v >> 24) & 0xff, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff]);

int _le32At(List<int> data, int off) =>
    data[off] | (data[off + 1] << 8) | (data[off + 2] << 16) | (data[off + 3] << 24);

int _be32At(List<int> data, int off) =>
    (data[off] << 24) | (data[off + 1] << 16) | (data[off + 2] << 8) | data[off + 3];

Uint8List _concat(List<List<int>> parts) {
  final builder = BytesBuilder(copy: false);
  parts.forEach(builder.add);
  return builder.toBytes();
}

/// Folds bytes into the rolling iv of the obfuscated routine.
int _getIv(int iv, List<int> data) {
  var value = _u32(iv);
  for (var i = 0; i < data.length; i++) {
    final b = data[i];
    if (i.isEven) {
      value = _u32((value >>> 4) ^ value ^ _u32(value << 6) ^ b);
    } else {
      final inner = _u32((value >>> 7) ^ value ^ (b | _u32(value << 12)));
      value = _u32(~inner);
    }
  }
  return value;
}

int _sumMd5(List<int> data) {
  var check = 0x20220420;
  for (var i = 0; i < 12; i++) {
    final int temp;
    if (i.isEven) {
      temp = _u32((check >>> 3) ^ check);
      check = _u32(data[i] ^ _u32(check << 7));
    } else {
      temp = _u32((check >>> 5) ^ check);
      check = _u32(~(data[i] | _u32(check << 11)));
    }
    check = _u32(check ^ temp);
  }
  return _u32((check | 4) ^ 0x01000000);
}

// ---------------------------------------------------------------- proto

Uint8List _varint(int v) {
  final out = <int>[];
  var x = v;
  while ((x & ~0x7f) != 0) {
    out.add((x & 0x7f) | 128);
    x >>>= 7;
  }
  out.add(x & 0x7f);
  return Uint8List.fromList(out);
}

int _zigzag(int v) => (v << 1) ^ (v >> 63);

Uint8List _protoKey(int tag, int wire) => _varint((tag << 3) | wire);

Uint8List _protoBytes(int tag, List<int> body) {
  if (body.isEmpty) return Uint8List(0);
  return _concat([_protoKey(tag, 2), _varint(body.length), body]);
}

Uint8List _protoString(int tag, String s) => _protoBytes(tag, utf8.encode(s));

Uint8List _protoSInt(int tag, int value) => _concat([_protoKey(tag, 0), _varint(_zigzag(value))]);

Uint8List _protoFloat(int tag, double value) {
  final bytes = ByteData(4)..setFloat32(0, value, Endian.little);
  return _concat([_protoKey(tag, 5), bytes.buffer.asUint8List()]);
}

// --------------------------------------------------------------- gorgon

Uint8List _rc4Gorgon(List<int> data, List<int> key) {
  final s = Uint8List.fromList(List<int>.generate(256, (i) => i));
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 255;
    // Deliberately not a swap: one-way assignment, matching the
    // original obfuscated KSA.
    s[i] = s[j];
  }
  final out = Uint8List(data.length);
  var i = 0;
  j = 0;
  for (var n = 0; n < data.length; n++) {
    i++;
    final x = s[i & 255];
    j += x;
    final y = s[j & 255];
    s[i & 255] = y;
    out[n] = data[n] ^ s[(y + y) & 255];
  }
  return out;
}

/// Builds the `x-gorgon` header value.
String xGorgon(String query, List<int>? body, int khronos, int random) {
  final queryMd5 = Md5.digest(utf8.encode(query));
  final bodyMd5 = body == null ? Uint8List(16) : Md5.digest(body);
  final input = _concat([
    queryMd5.sublist(0, 4),
    bodyMd5.sublist(0, 4),
    const [0, 0, 0, 0],
    _le32(_gorgonSdkVersion),
    _be32(khronos),
  ]);
  final r = _u32(random);
  final key = [0x4a, 0x40, 0x16, (r >> 8) & 0xff, 0x47, 0x6c, 0x01, r & 0xff];
  final out = _rc4Gorgon(input, key);
  final n = out.length;
  for (var i = 0; i < n; i++) {
    final value = out[i];
    final swapped = ((value >> 4) | (value << 4)) & 0xff;
    final next = i + 1 < n ? out[i + 1] : out[0];
    out[i] = (~(_bitReverse(next ^ swapped) ^ 20)) & 0xff;
  }
  final result = _concat([
    [0x84, 0x04, r & 0xff, (r >> 8) & 0xff, 0x40, 0x01],
    out,
  ]);
  return hexEncode(result);
}

// --------------------------------------------------------------- helios

List<int> _diffuse(List<int> words) {
  final table = <int>[words[0]];
  var b0 = words[0];
  var b8 = words[1];
  final queue = List<int>.of(words.sublist(2));
  for (var i = 0; i < 34; i++) {
    var x8 = (_ror64(b8, 8) + b0) ^ i;
    queue.add(x8);
    x8 ^= _ror64(b0, 61);
    table.add(x8);
    b0 = x8;
    b8 = queue.removeAt(0);
  }
  return table;
}

Uint8List _heliosPad(int khronos) {
  final text = utf8.encode('$khronos-$_channelId-$_appId');
  final fill = 16 - (text.length % 16);
  final size = ((text.length + 1 + 15) ~/ 16) * 16;
  final out = Uint8List(size);
  for (var i = 0; i < size; i++) {
    out[i] = fill;
  }
  out.setRange(0, text.length, text);
  return out;
}

/// Builds the `x-helios` header value.
String assembleHelios(int khronos, int random) {
  final r = _u32(random);
  final seed = _concat([_le32(r), utf8.encode(_appId)]);
  final digest = Md5.digest(seed);
  // The original reads the hex ascii string of the digest as u64le words.
  final ascii = utf8.encode(hexEncode(digest));
  final words = List<int>.filled(4, 0);
  for (var i = 0; i < 4; i++) {
    var v = 0;
    for (var j = 0; j < 8; j++) {
      v |= ascii[i * 8 + j] << (8 * j);
    }
    words[i] = v;
  }
  final table = _diffuse(words);
  final padded = _heliosPad(khronos);
  final output = BytesBuilder(copy: false);
  for (var off = 0; off < padded.length; off += 16) {
    var a = 0;
    var b = 0;
    for (var j = 0; j < 8; j++) {
      a |= padded[off + j] << (8 * j);
      b |= padded[off + 8 + j] << (8 * j);
    }
    for (final t in table.take(34)) {
      b = t ^ (a + _ror64(b, 8));
      a = b ^ _ror64(a, 61);
    }
    final ab = Uint8List(16);
    for (var j = 0; j < 8; j++) {
      ab[j] = (a >>> (8 * j)) & 0xff;
      ab[8 + j] = (b >>> (8 * j)) & 0xff;
    }
    output.add(ab);
  }
  return base64Encode(_concat([_le32(r), output.toBytes()]));
}

// ------------------------------------------------------------- aes-v3

const _aesCon2 = <List<int>>[
  [1, 0, 2, 3],
  [2, 0, 3, 1],
  [0, 1, 3, 2],
  [1, 0, 2, 3],
];
const _aesOrder = <List<int>>[
  [0, 9, 14, 11, 4, 13, 2, 7, 8, 1, 6, 15, 12, 5, 10, 3],
  [0, 9, 14, 15, 4, 13, 2, 7, 8, 1, 6, 3, 12, 5, 10, 11],
  [0, 9, 14, 7, 4, 13, 2, 11, 8, 1, 6, 3, 12, 5, 10, 15],
  [0, 9, 14, 11, 4, 13, 2, 7, 8, 1, 6, 15, 12, 5, 10, 3],
];
const _aesInitWord = <int>[0xca025ddc, 0x823dc546, 0xc9420583, 0xc298225f];

Uint8List _xorBytes(List<int> a, List<int> b) =>
    Uint8List.fromList([for (var i = 0; i < a.length; i++) a[i] ^ b[i % b.length]]);

/// The custom "AES v3" bit-scatter cipher that encrypts the x-medusa
/// payload. Not real AES: a bespoke key schedule, then a 31-byte bit
/// transposition keyed by two cipher blocks.
final class _AesV3 {
  new(List<int> key, int khronos) : word = khronos & 3 {
    box = _sbox.sublist(word * 256, word * 256 + 256);
    con2 = _aesCon2[word];
    order = _aesOrder[word];
    keys = _expand(key, word);
  }

  final int word;
  late final Uint8List box;
  late final List<int> con2;
  late final List<int> order;
  late final List<Uint8List> keys;

  static List<Uint8List> _expand(List<int> key, int word) {
    final init = _aesInitWord[word];
    final box = _sbox.sublist(word * 256, word * 256 + 256);
    final le = _le32(init);
    final expanded = Uint8List(48);
    for (var i = 0; i < 16; i++) {
      expanded[i] = le[i % 4] ^ key[i];
    }
    var rounds = 8;
    for (var i = 4; i < 12; i++) {
      final at = 4 * (i - 1);
      var a = expanded[at];
      var b = expanded[at + 1];
      var c = expanded[at + 2];
      var d = expanded[at + 3];
      if (i & 3 == 0) {
        final t = (((init >>> (rounds & 24)) & 0xff) ^ box[b]) & 0xff;
        b = box[c];
        c = box[d];
        d = box[a];
        a = t;
      }
      rounds += 2;
      expanded[at + 4] = a ^ expanded[at - 12];
      expanded[at + 5] = b ^ expanded[at - 11];
      expanded[at + 6] = c ^ expanded[at - 10];
      expanded[at + 7] = d ^ expanded[at - 9];
    }
    return [for (var i = 0; i < 12; i++) expanded.sublist(i * 4, i * 4 + 4)];
  }

  void _addCon(List<Uint8List> state, int from) {
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        state[i][j] ^= keys[from + i][con2[j]];
      }
    }
  }

  void _sub(List<Uint8List> state) {
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        state[i][j] = box[state[i][j]];
      }
    }
    final old = [for (final row in state) Uint8List.fromList(row)];
    for (var i = 0; i < 4; i++) {
      state[i] = old[con2[i]];
    }
  }

  void _shift(List<Uint8List> state) {
    final flat = Uint8List(16);
    for (var i = 0; i < 4; i++) {
      flat.setRange(i * 4, i * 4 + 4, state[i]);
    }
    for (var i = 0; i < 16; i++) {
      state[i ~/ 4][i % 4] = flat[order[i]];
    }
  }

  void _shiftCon(List<Uint8List> state) {
    final old = [for (final row in state) Uint8List.fromList(row)];
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        state[i][j] = old[i][con2[j]];
      }
    }
  }

  static int _xt(int x) {
    var v = (x << 1) & 0xff;
    if (x & 128 != 0) v ^= 0x1b;
    return v;
  }

  static void _mixColumns(List<Uint8List> state) {
    for (var i = 0; i < 4; i++) {
      final t = state[0][i] ^ state[1][i] ^ state[2][i] ^ state[3][i];
      final u = state[0][i];
      state[0][i] ^= t ^ _xt(state[0][i] ^ state[1][i]);
      state[1][i] ^= t ^ _xt(state[1][i] ^ state[2][i]);
      state[2][i] ^= t ^ _xt(state[2][i] ^ state[3][i]);
      state[3][i] ^= t ^ _xt(state[3][i] ^ u);
    }
  }

  Uint8List block(List<int> value) {
    final state = [for (var i = 0; i < 4; i++) Uint8List.fromList(value.sublist(i * 4, i * 4 + 4))];
    _addCon(state, 0);
    for (var i = 1; i < 3; i++) {
      _sub(state);
      _shift(state);
      if (i == 1) {
        _shiftCon(state);
        _mixColumns(state);
      }
      _addCon(state, i * 4);
    }
    for (var i = 0; i < 4; i++) {
      for (var j = 0; j < 4; j++) {
        state[i][j] ^= keys[4 + i][j];
      }
    }
    final out = Uint8List(16);
    for (var i = 0; i < 4; i++) {
      out.setRange(i * 4, i * 4 + 4, state[i]);
    }
    return out;
  }
}

Uint8List _aesEncrypt(List<int> data, List<int> iv, int khronos) {
  final source = Uint8List.fromList(data);
  final plaintext = Uint8List(32);
  for (var i = 0; i < 31; i++) {
    final at = i * 8;
    var n = (source[at] >> 4) & 2;
    n |= source[at + 1] & 64;
    n |= (source[at + 2] >> 2) & 1;
    n |= (source[at + 3] << 3) & 128;
    n |= (source[at + 4] >> 1) & 4;
    n |= (source[at + 5] << 3) & 16;
    n |= (source[at + 6] << 5) & 32;
    plaintext[i] = n | ((source[at + 7] >> 4) & 8);
  }
  plaintext[31] = 1;
  final aes = _AesV3(_medusaAesKey, khronos);
  var previous = Uint8List.fromList(iv);
  final blockBytes = BytesBuilder(copy: false);
  for (var off = 0; off < 32; off += 16) {
    final value = aes.block(_xorBytes(plaintext.sublist(off, off + 16), previous));
    blockBytes.add(value);
    previous = value;
  }
  final keystream = blockBytes.toBytes();
  final out = source;
  for (var i = 0; i < 31; i++) {
    final at = i * 8;
    final k = keystream[i];
    out[at] = (out[at] & 0xdf) | ((k << 4) & 32);
    out[at + 1] = (out[at + 1] & 0xbf) | (k & 64);
    out[at + 2] = (out[at + 2] & 0xfb) | ((k << 2) & 4);
    out[at + 3] = (out[at + 3] & 0xef) | ((k >> 3) & 16);
    out[at + 4] = (out[at + 4] & 0xf7) | ((k + k) & 8);
    out[at + 5] = (out[at + 5] & 0xfd) | ((k >> 3) & 2);
    out[at + 6] = (out[at + 6] & 0xfe) | ((k >> 5) & 1);
    out[at + 7] = (out[at + 7] & 0x7f) | ((k << 4) & 128);
  }
  return _concat([
    [keystream[31]],
    out,
  ]);
}

// ------------------------------------------------------------------ f13

const _branch0Iv = <int>[0xc4a78580, 0xb3c0fd39, 0xc58c5686, 0xc9aa3ba7, 0xf5a7adf2, 0x963c2ed1];
const _branch0Tt = <int>[
  0xebb64faf,
  0x07aadcc2,
  0xcf3187bf,
  0xe01138ff,
  0x6d0bfcff,
  0x5a30a3be,
  0xb41ad638,
  0x34180eb8,
  0xf233eb6f,
  0xb1a584cc,
  0xccc30dc7,
  0x47d1db51,
  0xd55653de,
  0x70a84fa1,
  0x57473c12,
  0xf76f0288,
  0x2c077f0a,
  0xda0dcad0,
  0xfbb86f6c,
  0xfdc4cf00,
  0x688a020d,
  0xe676c6a6,
  0x8cd6338b,
  0x1a3c8d0e,
  0xcce8b06b,
  0x6ad0ed0b,
  0xa0522717,
  0xdc71ac83,
  0x2285db71,
  0xd5b4dda6,
  0x736f8650,
  0x6560306c,
  0x617ce2a6,
  0xe423417e,
  0x0a40e143,
  0x544e4032,
  0x88dffb2a,
  0x716c1ae0,
  0x4c467a88,
  0x05b23bb3,
  0xe1d0b866,
  0xbaa3dcb8,
  0xae3374d3,
  0xc3381a50,
  0x1702f75b,
  0xfe6da368,
  0xf0b4cf48,
  0x4e0ffbb8,
  0x72aad10d,
  0x26c53a3d,
  0xf2bce0f6,
  0xb4557581,
  0x4a257fdd,
  0x8c3182a2,
  0xab0b3b86,
  0x3d5dfb14,
  0x4f103634,
  0xd37b52d7,
  0x444eff16,
  0xeb0a33d1,
  0x6ca86f6e,
  0x00284ba7,
  0x08387cfa,
  0x5fb37586,
];
const _branch0Init = <int>[
  0x7aba4fc8, 0x67166507, 0x6403fa00, 0x340f512f, //
  984304912, 3005047866, 2874125293, 2152413264,
];
const _branch0Rounds = <List<int>>[
  [101, 5, 7, 6, 3, 2, 1, 0, 5, 4, 3],
  [96, 0, 6, 7, 5, 3, 2, 1, 5, 4, 4],
  [96, 7, 6, 2, 1, 4, 0, 5, 4, 3, 5],
  [99, 3, 6, 2, 4, 5, 1, 0, 0, 7, 6],
  [96, 0, 5, 6, 7, 3, 1, 2, 5, 4, 4],
  [100, 2, 0, 3, 5, 4, 6, 7, 2, 1, 5],
];

/// Picks the f13 branch for a query/body/timestamp triple; callers
/// rotate the ticket until the branch is not 1.
int branchOf(List<int> query, List<int> bodyMd5, List<int> ts) {
  var iv = _getIv(0x20230928, query);
  iv = _getIv(iv, bodyMd5);
  iv = _getIv(iv, ts);
  final low = iv & 15;
  return low - ((low * 171) >> 9) * 3;
}

List<int> _expandWords(List<int> data) {
  final di = <int>[];
  for (var off = 0; off + 4 <= data.length; off += 4) {
    di.add(_be32At(data, off));
  }
  var di0 = di[0];
  for (var i = 0; i < 112; i++) {
    final di1 = di[i + 1];
    final di14 = di[i + 14];
    final r1 = _rol32(di1, 14) ^ _rol32(di1, 25) ^ (di1 >>> 3);
    final r2 = _rol32(di14, 13) ^ _rol32(di14, 15) ^ (di14 >>> 10);
    di.add(_u32(di0 + di[i + 9] + r1 + r2));
    di0 = di1;
  }
  return di;
}

List<int> _mixRounds(List<int> state, List<int> rounds, List<int> di, List<int> tt, int ivV1) {
  var s = state;
  for (var i = 0; i < rounds[0]; i++) {
    final base = _u32(ivV1 + i);
    final w = di[base & 127];
    final n1 = _u32(((s[rounds[3]] ^ s[rounds[4]]) & s[rounds[1]]) ^ s[rounds[3]]);
    final n2 = _rol32(s[rounds[1]], 26) ^ _rol32(s[rounds[1]], 21) ^ _rol32(s[rounds[1]], 7);
    final n4 = _u32(w + n1 + n2 + tt[base & 63] + s[rounds[5]]);
    final n5 = _rol32(s[rounds[2]], 30) ^ _rol32(s[rounds[2]], 19) ^ _rol32(s[rounds[2]], 10);
    final n6 = _u32((s[rounds[2]] & s[rounds[6]]) | ((s[rounds[2]] | s[rounds[6]]) & s[rounds[7]]));
    final n7 = _u32(n5 + n6);
    final old = s[rounds[9]];
    final last = s[s.length - 1];
    s = [last, ...s.sublist(0, s.length - 1)];
    s[rounds[10]] = _u32(n7 + n4);
    s[rounds[8]] = _u32(old + n4);
  }
  return s;
}

Uint8List _branch0F13(List<int> querySm3, List<int> bodyMd5, List<int> ts, int khronos, int ivV0) {
  var ivIndex = ivV0;
  if (ivIndex >= _branch0Iv.length) ivIndex = _branch0Iv.length - 1;
  final ivV1 = _branch0Iv[ivIndex];
  final countV1 = _u32(ivV1 + khronos + 1) & 255;
  final countV2 = _u32(ivV1 + khronos);
  final tt = [for (final v in _branch0Tt) _ror32(v, countV1)];
  final n0 = _u32(countV2 + 2) & 7;
  const seed = [0xfa, 0x45, 0x61, 0xd7];
  final pad = [for (final b in seed) ((b | (b << 8)) >> n0) & 0xff];
  final data = _concat([
    querySm3,
    bodyMd5,
    ts,
    pad,
    const [0, 0, 0, 0, 0, 0, 0x01, 0xa0],
  ]);
  final di = _expandWords(data);
  final init = [for (final v in _branch0Init) _ror32(v, countV2 & 31)];
  final d = _mixRounds(List<int>.of(init), _branch0Rounds[ivIndex], di, tt, ivV1);
  final ret = Uint8List(32);
  for (var i = 0; i < 8; i++) {
    final v = _u32(d[i] + init[i]);
    ret[i * 4] = (v >> 24) & 0xff;
    ret[i * 4 + 1] = (v >> 16) & 0xff;
    ret[i * 4 + 2] = (v >> 8) & 0xff;
    ret[i * 4 + 3] = v & 0xff;
  }
  for (var i = 0; i < 16; i++) {
    ret[i] ^= ret[16 + i];
  }
  return _concat([ret.sublist(0, 16), _le32(_sumMd5(ret.sublist(0, 16)))]);
}

int _md5V3Step(int kind, int a, int b, int c, int d, int m, int shift, int constant) {
  final f = switch (kind) {
    0 => _u32((b & c) | (~b & d)),
    1 => _u32((b & d) | (c & ~d)),
    2 => _u32(b ^ c ^ d),
    _ => _u32(c ^ (b | ~d)),
  };
  return _u32(b + _rol32(_u32(a + f + m + constant), shift));
}

Uint8List _md5SumV3(List<int> message, int countV2, List<int> orders, int countV1) {
  final sv = [for (final v in _branch2Sv) _ror32(v, countV1)];
  final start = [
    _ror32(0x79e0f2fb, countV2),
    _ror32(0xc8b52570, countV2),
    _ror32(0xebc2f8cd, countV2),
    _ror32(0x7c104d93, countV2),
  ];
  final endCount = _u32(countV2 + 6) & 255;
  final end = [
    _ror32(0x19be4866, endCount),
    _ror32(0xe85986b4, endCount),
    _ror32(0xe19b326e, endCount),
    _ror32(0x71d1d7d4, endCount),
  ];
  final m = [for (var i = 0; i < 16; i++) _le32At(message, i * 4)];
  var a = start[0];
  var b = start[1];
  var c = start[2];
  var d = start[3];
  void run(int kind, List<int> shifts, int offset) {
    for (var i = 0; i < 16; i++) {
      final w = m[orders[offset + i]];
      final k = sv[offset + i];
      switch (i & 3) {
        case 0:
          a = _md5V3Step(kind, a, b, c, d, w, shifts[i], k);
        case 1:
          d = _md5V3Step(kind, d, a, b, c, w, shifts[i], k);
        case 2:
          c = _md5V3Step(kind, c, d, a, b, w, shifts[i], k);
        default:
          b = _md5V3Step(kind, b, c, d, a, w, shifts[i], k);
      }
    }
  }

  run(0, const [7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22, 7, 12, 17, 22], 0);
  run(1, const [5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20, 5, 9, 14, 20], 16);
  run(2, const [4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23, 4, 11, 16, 23], 32);
  run(3, const [6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21, 6, 10, 15, 21], 48);
  final words = _concat([
    _le32(_u32(start[0] + a) ^ end[0]),
    _le32(_u32(start[1] + b) ^ end[1]),
    _le32(_u32(start[2] + c) ^ end[2]),
    _le32(_u32(start[3] + d) ^ end[3]),
  ]);
  return _concat([words, _le32(_sumMd5(words))]);
}

Uint8List _branch2F13(int iv, List<int> querySm3, List<int> bodyMd5, List<int> ts, int khronos) {
  final v = (iv & 13) * 86;
  final ivV0 = ((v >> 15) & 255) + ((v >> 8) & 255);
  const n1s = [0x8980f29b, 0xeb549c7f, 0xb08726db, 0xd40cb5e6, 0xe8f559e4];
  var ivIndex = ivV0;
  if (ivIndex >= n1s.length) ivIndex = n1s.length - 1;
  final n1 = n1s[ivIndex];
  final countV1 = _u32(n1 + khronos + 1) & 255;
  final countV2 = _u32(n1 + khronos);
  final shift = _u32(countV2 + 5) & 7;
  const seed = [0x84, 0x96, 0x77, 0x9d, 0xd4, 0x15, 0x0b, 0xf8];
  final pad = [for (final b in seed) ((b | (b << 8)) >> shift) & 0xff];
  final input = _concat([
    querySm3,
    bodyMd5,
    ts,
    pad,
    const [0xa0, 0x01, 0x00, 0x00],
  ]);
  final begin = ivIndex << 6;
  return _md5SumV3(input, countV2, _branch2Orders.sublist(begin, begin + 64), countV1);
}

/// Combines the query hash, body hash and timestamp into the 20-byte
/// value embedded in x-medusa (field 13).
Uint8List hashF13(List<int> querySm3, List<int> bodyMd5, List<int> ts, int khronos) {
  var iv = _getIv(0x20230928, querySm3);
  iv = _getIv(iv, bodyMd5);
  iv = _getIv(iv, ts);
  final low = iv & 15;
  final ivV0 = (low * 171) >> 9;
  final branch = low - ivV0 * 3;
  if (branch == 2) {
    return _branch2F13(iv, querySm3, bodyMd5, ts, khronos);
  }
  if (branch != 0) {
    final summed = _concat([querySm3, bodyMd5]);
    return _concat([querySm3.sublist(0, 16), bodyMd5, _le32(_sumMd5(summed))]);
  }
  return _branch0F13(querySm3, bodyMd5, ts, khronos, ivV0);
}

// --------------------------------------------------------------- medusa

/// The xmxor transform over the medusa protobuf message.
Uint8List xmxor(List<int> data, List<int> key) {
  final n = data.length;
  final encoded = Uint8List(n);
  for (var i = 0; i < n; i++) {
    final at = (i * 4) & 28;
    final d0 = key[at];
    final d1 = key[at + 1];
    var d2 = ((((data[i] << 4) | (data[i] >> 4)) & 0xff) + d0) & 0xff;
    d2 = ((~d2) & 0xff) ^ d1;
    d2 = ((d2 << 3) | (d2 >> 5)) & 0xff;
    d2 = (d2 + d1) & 0xff;
    d2 ^= d0;
    encoded[n - i - 1] = (~d2) & 0xff;
  }
  final last = encoded[n - 1] ^ encoded[n - 2];
  final first = encoded[0];
  encoded[0] = (((~last) & 0xff) + first) & 0xff;
  encoded[1] = ((encoded[0] ^ encoded[n - 1] ^ 254) + encoded[1]) & 0xff;
  final shifted = ((encoded[1] << 3) | (encoded[1] >> 5)) & 0xff;
  final fix2 = (last - first) ^ (shifted ^ 2);
  encoded[2] = (encoded[2] + fix2) & 0xff;
  for (var i = 0; i < n - 4; i++) {
    final sh = ((encoded[i + 2] << 3) | (encoded[i + 2] >> 5)) & 0xff;
    final temp = sh ^ encoded[i + 1] ^ ((i + 3) & 0xff);
    encoded[i + 3] = (((~temp) & 0xff) + encoded[i + 3]) & 0xff;
  }
  encoded[n - 1] ^= encoded[n - 2];
  var sum = 0;
  for (var i = 1; i < n; i++) {
    sum += encoded[i];
  }
  encoded[0] = ((encoded[0] ^ encoded[1]) + (sum & 0xff)) & 0xff;
  return encoded;
}

/// Derives the medusa message key hash and xor seed from [random].
({Uint8List hash, Uint8List seed}) keyHash(List<int> signKey, int random) {
  final r = _u32(random);
  final h = Sm3.digest(_concat([signKey, _le32(r), signKey]));
  final d1 = (r >> 16) & 255;
  var d2 = _u32((d1 << 11) | (r >> 24));
  d2 ^= d1 >> 5;
  d2 ^= d1;
  d2 = _u32(~d2);
  return (hash: h, seed: _le32(d2));
}

Uint8List _deviceProto(String deviceId) {
  return _concat([
    _protoSInt(1, 1),
    _protoSInt(2, 2),
    _protoString(3, _appId),
    _protoString(4, deviceId),
    _protoString(5, 'Ai6svO3PyrwDOUSmO6ZcResxu'),
    _protoString(6, '!noperm!'),
    _protoSInt(7, -888888),
    _protoSInt(8, -888888),
    _protoSInt(9, 3),
    _protoSInt(10, -888888),
    _protoString(11, '!notset!'),
    _protoString(12, 'Asia/Shanghai,8'),
    _protoString(13, 'zh_CN'),
    _protoSInt(14, 4),
    _protoFloat(16, 255.24993896484375),
    _protoFloat(17, 35.58599090576172),
    _protoFloat(18, 3.467449188232422),
    _protoFloat(19, 3.467449188232422),
    _protoFloat(20, 255.1754913330078),
    _protoFloat(21, 42.17544174194336),
    _protoString(22, '16'),
    _protoSInt(23, 41),
    _protoSInt(24, 36),
    _protoSInt(25, 1728388016635),
    _protoSInt(26, 1728388016635),
    _protoSInt(27, 1728388016635),
    _protoSInt(28, 1728388016637),
    _protoSInt(29, -1),
    _protoString(30, '25053RT47C'),
    _protoString(31, 'Redmi'),
    _protoString(32, '25053RT47C'),
    _protoString(33, '25053RT47C'),
    _protoString(34, 'Xiaomi'),
    _protoString(35, 'Redmi'),
    _protoString(36, 'Redmi'),
    _protoSInt(38, 31),
  ]);
}

/// Randomness baked into one signed request. Zero fields draw fresh
/// randomness in [SignEntropy.draw]; tests pin every field.
final class SignEntropy {
  /// Creates entropy with pinned values (0 = draw at sign time).
  const new({
    this.envLaunch = 0,
    this.envPid = 0,
    this.nowSecs = 0,
    this.messageRandom = 0,
    this.random = 0,
    this.packedRandom = 0,
    this.gorgonRandom = 0,
    this.heliosRandom = 0,
  });

  /// Draws fresh entropy for [nowMillis].
  factory draw(int nowMillis, [Random? random]) {
    final rng = random ?? Random.secure();
    final buf = [for (var i = 0; i < 16; i++) rng.nextInt(256)];
    // envLaunch uses the uint64 value mod 21; compute it byte-wise so
    // the sign bit of the Dart int does not skew the result.
    var launchMod = 0;
    for (var i = 7; i >= 0; i--) {
      launchMod = (launchMod * 256 + buf[i]) % 21;
    }
    return SignEntropy(
      envLaunch: 100 + launchMod,
      envPid: 10001 + (_le32At(buf, 8) & 0xffff) % 2000,
      nowSecs: nowMillis ~/ 1000,
      messageRandom: _le32At(buf, 0),
      random: _le32At(buf, 4),
      packedRandom: _le32At(buf, 8),
      gorgonRandom: _le32At(buf, 12) & 0xffff,
      heliosRandom: _le32At(buf, 12),
    );
  }

  /// Environment launch counter.
  final int envLaunch;

  /// Environment pid.
  final int envPid;

  /// Seconds timestamp inside the medusa env message.
  final int nowSecs;

  /// Message random (field 3).
  final int messageRandom;

  /// Key-hash random.
  final int random;

  /// Packed-header random.
  final int packedRandom;

  /// X-Gorgon random.
  final int gorgonRandom;

  /// X-Helios random.
  final int heliosRandom;
}

/// Builds the `x-medusa` header value for [rawUrl].
String assembleMedusa(
  String rawUrl,
  List<int>? body,
  int khronos,
  String deviceId,
  String versionName,
  SignEntropy ent,
) {
  final bodyMd5 = body == null ? Uint8List(16) : Md5.digest(body);
  final qIndex = rawUrl.indexOf('?');
  final queryRaw = qIndex >= 0 ? rawUrl.substring(qIndex + 1) : '';
  final querySm3 = Sm3.digest(utf8.encode(queryRaw));
  final ts = _le32(khronos);
  final queryBodyTs = hashF13(querySm3, bodyMd5, ts, khronos);
  final check = _u32(((querySm3[0] & 63) << 14) | 0x18000001 | ((queryBodyTs[0] & 63) << 8));

  final nested = _concat([_protoSInt(1, 111), _protoSInt(2, 10), _protoSInt(3, 694367), _protoSInt(5, 586952199)]);
  final nested13 = _concat([_protoSInt(1, ent.nowSecs), _protoSInt(2, -2), _protoSInt(4, 200)]);
  final env = _concat([
    _protoSInt(1, ent.envLaunch),
    _protoSInt(2, 146331399),
    _protoSInt(3, 146331396),
    _protoSInt(5, 7),
    _protoString(6, 'v04.06.04.03-bugfix'),
    _protoSInt(7, ent.envPid),
    _protoBytes(12, _deviceProto(deviceId)),
    _protoBytes(13, nested13),
    _protoString(14, versionName),
  ]);
  final queryHash = Sm3.digest(_concat([utf8.encode(queryRaw), bodyMd5, utf8.encode('none')]));
  final fixed1 = hexDecode('f7e85ffad7d7dc3bd62ac87057cf6118');
  final fixed2 = hexDecode('4001000000000000');
  final message = _concat([
    _protoBytes(1, fixed1),
    _protoSInt(2, 3),
    _protoSInt(3, _u32(ent.messageRandom)),
    _protoString(4, _appId),
    _protoString(5, deviceId),
    _protoString(6, _channelId),
    _protoString(7, versionName),
    _protoString(8, 'v04.06.04-ml-android'),
    _protoSInt(9, 67503104),
    _protoBytes(10, fixed2),
    _protoSInt(12, khronos),
    _protoBytes(13, queryBodyTs),
    _protoBytes(14, querySm3.sublist(0, 6)),
    _protoBytes(15, nested),
    _protoString(16, 'AXYQOS6n2m60x1fVZHIrH3iol'),
    _protoSInt(17, khronos),
    _protoBytes(19, queryHash),
    _protoString(20, 'none'),
    _protoSInt(21, 312),
    _protoBytes(23, env),
    _protoString(
      24,
      '{"cmr":16777216,"cmr2":16777216,"un_h":1879194040,"vpn":0,"kd":0,'
      '"fkd":3672518972,"pd":-1872573247,"dyn":"","do":0,"tk":true}',
    ),
  ]);
  final (:hash, :seed) = keyHash(_medusaSignKey, ent.random);
  final transformed = _concat([fixed2, xmxor(message, hash)]);
  for (var i = 0, j = transformed.length - 1; i < j; i++, j--) {
    final tmp = transformed[i];
    transformed[i] = transformed[j];
    transformed[j] = tmp;
  }
  for (var i = 0; i < transformed.length; i++) {
    transformed[i] ^= seed[(~i) & 3];
  }
  final packed = _concat([
    const [0x35],
    _le32(ent.packedRandom),
    _le32(check),
    transformed,
    [(ent.random >> 16) & 0xff, (ent.random >> 24) & 0xff],
  ]);
  final encrypted = _aesEncrypt(packed, _medusaAesIv, khronos);
  final version = hexDecode('03000000f7e85ffad7d7dc3bd62ac87057cf6118');
  final prefix = Uint8List(20);
  for (var i = 0; i < 5; i++) {
    prefix.setRange(i * 4, i * 4 + 4, _le32(_le32At(version, i * 4) ^ khronos));
  }
  final out = _concat([
    prefix,
    [ent.random & 0xff, (ent.random >> 8) & 0xff, 0, 1],
    encrypted,
  ]);
  return base64Encode(out);
}

// -------------------------------------------------------------- request

const _unreserved = "-_.!~*'()";

/// Percent-encodes like the app's signer: RFC 3986 unreserved plus the
/// JS-specific extras stay literal.
String encodeComponent(String value) {
  final out = StringBuffer();
  for (final c in utf8.encode(value)) {
    final alpha = (c >= 0x41 && c <= 0x5a) || (c >= 0x61 && c <= 0x7a) || (c >= 0x30 && c <= 0x39);
    if (alpha || _unreserved.contains(String.fromCharCode(c))) {
      out.writeCharCode(c);
    } else {
      out.write('%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return out.toString();
}

/// Encodes ordered query pairs exactly as signed and sent.
String encodeQuery(List<(String, String)> pairs) =>
    pairs.map((kv) => '${encodeComponent(kv.$1)}=${encodeComponent(kv.$2)}').join('&');

/// One signed query string plus the headers to send.
typedef SignedRequest = ({String query, Map<String, String> headers, int ticket});

SignedRequest _signRequest(
  String path,
  List<(String, String)> pairs,
  int nowMillis,
  String deviceId,
  String versionName,
  List<int>? body,
  SignEntropy? entropy,
) {
  var ent = entropy ?? SignEntropy.draw(nowMillis);
  final bodyMd5 = body == null ? Uint8List(16) : Md5.digest(body);
  var query = '';
  var ticket = nowMillis;
  var khronos = 0;
  for (var offset = 0; offset < 32; offset++) {
    ticket = nowMillis + offset;
    khronos = ticket ~/ 1000;
    final withTicket = [...pairs, ('ts', '$khronos'), ('_rticket', '$ticket')];
    query = encodeQuery(withTicket);
    final sum = Sm3.digest(utf8.encode(query));
    if (branchOf(sum, bodyMd5, _le32(khronos)) != 1) break;
  }
  if (ent.nowSecs == 0) {
    ent = SignEntropy(
      envLaunch: ent.envLaunch,
      envPid: ent.envPid,
      nowSecs: khronos,
      messageRandom: ent.messageRandom,
      random: ent.random,
      packedRandom: ent.packedRandom,
      gorgonRandom: ent.gorgonRandom,
      heliosRandom: ent.heliosRandom,
    );
  }
  final rawUrl = 'https://reading.snssdk.com$path?$query';
  final headers = <String, String>{
    'Accept': 'application/json; charset=utf-8,application/x-protobuf',
    'x-xs-from-web': '0',
    'x-ss-req-ticket': '$ticket',
    'x-tt-request-tag': 't=0;n=0',
    'sdk-version': '2',
    'passport-sdk-version': '50561',
    'x-vc-bdturing-sdk-version': '3.7.2.cn',
    'x-khronos': '$khronos',
    'x-ladon': base64Encode(_be32(khronos)),
    'x-argus': base64Encode(_le32(khronos)),
    'x-gorgon': xGorgon(query, body, khronos, ent.gorgonRandom),
    'x-helios': assembleHelios(khronos, ent.heliosRandom),
    'x-medusa': assembleMedusa(rawUrl, body, khronos, deviceId, versionName, ent),
    'x-tt-dt': '',
  };
  if (body != null) {
    headers['Content-Type'] = 'application/json; charset=UTF-8';
    headers['x-ss-stub'] = hexEncode(Md5.digest(body)).toUpperCase();
  }
  return (query: query, headers: headers, ticket: ticket);
}

/// Signs a GET. The medusa path is fixed to the search tab endpoint —
/// this mirrors the app, the server accepts it for every reading
/// endpoint.
SignedRequest signGet(
  List<(String, String)> pairs,
  int nowMillis,
  String deviceId,
  String versionName, [
  SignEntropy? entropy,
]) => _signRequest('/reading/bookapi/search/tab/v', pairs, nowMillis, deviceId, versionName, null, entropy);

/// Signs a POST JSON request body.
SignedRequest signPost(
  String path,
  List<(String, String)> pairs,
  int nowMillis,
  String deviceId,
  String versionName,
  List<int> body, [
  SignEntropy? entropy,
]) => _signRequest(path, pairs, nowMillis, deviceId, versionName, body, entropy);
