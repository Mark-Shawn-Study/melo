import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'eqrc_tables.dart';

/// QQ 音乐 EQRC（加密 QRC 文件）的解码器。
///
/// `lyric_download.fcg?lrctype=4` 返回的不是标准 QRC，而是用 QQ 私有的
/// 类 DES 算法加密后再 zlib 压缩的数据。这里的实现与 qrc-decoder /
/// AppleMusic-like-lyrics 的 EQRC 解码保持一致。
abstract final class EqrcCodec {
  /// 解密十六进制密文；失败返回 null。
  static String? decryptHex(String hex) {
    final encrypted = _hexToBytes(hex);
    if (encrypted == null || encrypted.isEmpty || encrypted.length % 8 != 0) {
      return null;
    }

    try {
      final decrypted = Uint8List(encrypted.length);
      final input = Uint8List(8);
      final output = Uint8List(8);

      for (var offset = 0; offset < encrypted.length; offset += 8) {
        input.setRange(0, 8, encrypted, offset);
        _QqDes.instance.decryptBlock(input, output);
        decrypted.setRange(offset, offset + 8, output);
      }

      var inflated = Uint8List.fromList(ZLibDecoder().convert(decrypted));
      if (inflated.length >= 3 &&
          inflated[0] == 0xEF &&
          inflated[1] == 0xBB &&
          inflated[2] == 0xBF) {
        inflated = Uint8List.sublistView(inflated, 3);
      }
      return utf8.decode(inflated);
    } catch (_) {
      return null;
    }
  }

  static Uint8List? _hexToBytes(String hex) {
    final text = hex.trim();
    if (text.isEmpty || text.length.isOdd) {
      return null;
    }
    if (!RegExp(r'^[0-9A-Fa-f]+$').hasMatch(text)) {
      return null;
    }
    final bytes = Uint8List(text.length ~/ 2);
    for (var index = 0; index < bytes.length; index++) {
      bytes[index] = int.parse(
        text.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
    }
    return bytes;
  }
}

/// QQ 私有的类 DES 分组密码。
class _QqDes {
  _QqDes._() {
    _buildPermutationTables();
    _buildSpTable();
    _buildEBoxTables();
    _decryptSchedule = [
      _keySchedule(_key3, decrypt: true),
      _keySchedule(_key2, decrypt: false),
      _keySchedule(_key1, decrypt: true),
    ];
  }

  static final instance = _QqDes._();

  static final _key1 = Uint8List.fromList(ascii.encode('!@#)(*\$%'));
  static final _key2 = Uint8List.fromList(ascii.encode('123ZXC!@'));
  static final _key3 = Uint8List.fromList(ascii.encode('!@#)(NHL'));

  final _ipLeft = Uint32List(2048);
  final _ipRight = Uint32List(2048);
  final _inverseIpLeft = Uint32List(2048);
  final _inverseIpRight = Uint32List(2048);
  final _spTable = Uint32List(512);
  final _eboxHigh = Uint32List(1024);
  final _eboxLow = Uint32List(1024);

  late final List<List<int>> _decryptSchedule;

  void decryptBlock(Uint8List input, Uint8List output) {
    final temp1 = Uint8List(8);
    final temp2 = Uint8List(8);
    _desCrypt(input, temp1, _decryptSchedule[0]);
    _desCrypt(temp1, temp2, _decryptSchedule[1]);
    _desCrypt(temp2, output, _decryptSchedule[2]);
  }

  void _desCrypt(Uint8List input, Uint8List output, List<int> schedule) {
    var left = 0;
    var right = 0;

    for (var index = 0; index < 8; index++) {
      final tableIndex = (index << 8) | input[index];
      left |= _ipLeft[tableIndex];
      right |= _ipRight[tableIndex];
    }
    left &= 0xFFFFFFFF;
    right &= 0xFFFFFFFF;

    for (var round = 0; round < 15; round++) {
      final temp = right;
      right =
          (left ^
              _fFunction(right, schedule[round * 2], schedule[round * 2 + 1])) &
          0xFFFFFFFF;
      left = temp;
    }
    left = (left ^ _fFunction(right, schedule[30], schedule[31])) & 0xFFFFFFFF;

    var outLeft = 0;
    var outRight = 0;
    for (var index = 0; index < 4; index++) {
      final leftIndex = (index << 8) | ((left >> (24 - index * 8)) & 0xFF);
      outLeft |= _inverseIpLeft[leftIndex];
      outRight |= _inverseIpRight[leftIndex];

      final rightIndex =
          ((index + 4) << 8) | ((right >> (24 - index * 8)) & 0xFF);
      outLeft |= _inverseIpLeft[rightIndex];
      outRight |= _inverseIpRight[rightIndex];
    }
    outLeft &= 0xFFFFFFFF;
    outRight &= 0xFFFFFFFF;

    output[0] = (outLeft >> 24) & 0xFF;
    output[1] = (outLeft >> 16) & 0xFF;
    output[2] = (outLeft >> 8) & 0xFF;
    output[3] = outLeft & 0xFF;
    output[4] = (outRight >> 24) & 0xFF;
    output[5] = (outRight >> 16) & 0xFF;
    output[6] = (outRight >> 8) & 0xFF;
    output[7] = outRight & 0xFF;
  }

  int _fFunction(int state, int keyHigh24, int keyLow24) {
    final b0 = (state >> 24) & 0xFF;
    final b1 = (state >> 16) & 0xFF;
    final b2 = (state >> 8) & 0xFF;
    final b3 = state & 0xFF;

    final eboxHigh =
        _eboxHigh[b0] |
        _eboxHigh[256 | b1] |
        _eboxHigh[512 | b2] |
        _eboxHigh[768 | b3];
    final eboxLow =
        _eboxLow[b0] |
        _eboxLow[256 | b1] |
        _eboxLow[512 | b2] |
        _eboxLow[768 | b3];

    final xorHigh = eboxHigh ^ keyHigh24;
    final xorLow = eboxLow ^ keyLow24;

    return (_spTable[(xorHigh >> 18) & 63] |
            _spTable[64 | ((xorHigh >> 12) & 63)] |
            _spTable[128 | ((xorHigh >> 6) & 63)] |
            _spTable[192 | (xorHigh & 63)] |
            _spTable[256 | ((xorLow >> 18) & 63)] |
            _spTable[320 | ((xorLow >> 12) & 63)] |
            _spTable[384 | ((xorLow >> 6) & 63)] |
            _spTable[448 | (xorLow & 63)]) &
        0xFFFFFFFF;
  }

  void _buildPermutationTables() {
    for (var bytePos = 0; bytePos < 8; bytePos++) {
      for (var byteVal = 0; byteVal < 256; byteVal++) {
        final permuted = _applyPermutation(
          BigInt.from(byteVal) << (56 - bytePos * 8),
          eqrcIpRule,
        );
        final index = (bytePos << 8) | byteVal;
        _ipLeft[index] = _low32(permuted >> 32);
        _ipRight[index] = _low32(permuted);

        final inverse = _applyPermutation(
          BigInt.from(byteVal) << (56 - bytePos * 8),
          eqrcInverseIpRule,
        );
        _inverseIpLeft[index] = _low32(inverse >> 32);
        _inverseIpRight[index] = _low32(inverse);
      }
    }
  }

  void _buildSpTable() {
    for (var sBoxIndex = 0; sBoxIndex < 8; sBoxIndex++) {
      for (var input = 0; input < 64; input++) {
        final value =
            eqrcSBoxes[sBoxIndex][_sboxIndex(input)] << (28 - sBoxIndex * 4);
        _spTable[(sBoxIndex << 6) | input] = _pbox(value);
      }
    }
  }

  void _buildEBoxTables() {
    for (var chunk = 0; chunk < 4; chunk++) {
      final shift = (3 - chunk) * 8;
      for (var byteVal = 0; byteVal < 256; byteVal++) {
        var high24 = 0;
        var low24 = 0;
        final input = byteVal << shift;

        for (var index = 0; index < 24; index++) {
          if ((input >> (32 - eqrcEBox[index])) & 1 != 0) {
            high24 |= 1 << (23 - index);
          }
        }
        for (var index = 24; index < 48; index++) {
          if ((input >> (32 - eqrcEBox[index])) & 1 != 0) {
            low24 |= 1 << (47 - index);
          }
        }

        final tableIndex = (chunk << 8) | byteVal;
        _eboxHigh[tableIndex] = high24;
        _eboxLow[tableIndex] = low24;
      }
    }
  }

  List<int> _keySchedule(Uint8List key, {required bool decrypt}) {
    final schedule = List<int>.filled(32, 0);
    var c = _permuteFromKeyBytes(key, eqrcKeyPermC) << 4;
    var d = _permuteFromKeyBytes(key, eqrcKeyPermD) << 4;

    for (var round = 0; round < 16; round++) {
      c = _rotateLeft28(c, eqrcKeyShifts[round]);
      d = _rotateLeft28(d, eqrcKeyShifts[round]);

      final target = decrypt ? 15 - round : round;
      var subkey = BigInt.zero;
      for (var index = 0; index < 48; index++) {
        final pos = eqrcKeyCompression[index];
        final bit = pos < 28
            ? (c >> (31 - pos)) & BigInt.one
            : (d >> (31 - (pos - 27))) & BigInt.one;
        if (bit == BigInt.one) {
          subkey |= BigInt.one << (47 - index);
        }
      }

      final b5 = ((subkey >> 40) & BigInt.from(0xFF)).toInt();
      final b4 = ((subkey >> 32) & BigInt.from(0xFF)).toInt();
      final b3 = ((subkey >> 24) & BigInt.from(0xFF)).toInt();
      final b2 = ((subkey >> 16) & BigInt.from(0xFF)).toInt();
      final b1 = ((subkey >> 8) & BigInt.from(0xFF)).toInt();
      final b0 = (subkey & BigInt.from(0xFF)).toInt();

      schedule[target * 2] = (b5 << 16) | (b4 << 8) | b3;
      schedule[target * 2 + 1] = (b2 << 16) | (b1 << 8) | b0;
    }
    return schedule;
  }

  BigInt _permuteFromKeyBytes(Uint8List key, List<int> table) {
    var output = BigInt.zero;
    var mask = BigInt.one << (table.length - 1);

    for (final pos in table) {
      final wordIndex = pos >> 5;
      final bitInWord = pos & 31;
      final byteInWord = bitInWord >> 3;
      final bitInByte = bitInWord & 7;
      final byte = key[wordIndex * 4 + 3 - byteInWord];
      if (((byte >> (7 - bitInByte)) & 1) != 0) {
        output |= mask;
      }
      mask >>= 1;
    }
    return output;
  }

  BigInt _rotateLeft28(BigInt value, int amount) {
    final mask = BigInt.from(0xFFFFFFF0);
    final val = value & mask;
    return ((val << amount) | (val >> (28 - amount))) & mask;
  }

  BigInt _applyPermutation(BigInt input, List<int> rule) {
    var output = BigInt.zero;
    for (var index = 0; index < 64; index++) {
      final source = rule[index];
      if (((input >> (64 - source)) & BigInt.one) == BigInt.one) {
        output |= BigInt.one << (63 - index);
      }
    }
    return output;
  }

  int _sboxIndex(int value) {
    return (value & 32) | ((value & 31) >> 1) | ((value & 1) << 4);
  }

  int _pbox(int input) {
    var output = 0;
    for (var index = 0; index < 32; index++) {
      final destMask = 1 << (31 - index);
      if ((input & (1 << (32 - eqrcPBox[index]))) != 0) {
        output |= destMask;
      }
    }
    return output & 0xFFFFFFFF;
  }

  int _low32(BigInt value) => (value & BigInt.from(0xFFFFFFFF)).toInt();
}
