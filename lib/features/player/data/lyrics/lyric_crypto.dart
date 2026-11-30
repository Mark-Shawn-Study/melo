import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// 酷狗 KRC 歌词解密。
///
/// QQ 的 QRC/EQRC 使用私有 DES 变体，见 `eqrc_codec.dart`。
abstract final class LyricCrypto {
  /// 酷狗 KRC 使用的 16 字节循环 XOR 密钥。
  static const _krcKey = <int>[
    64,
    71,
    97,
    119,
    94,
    50,
    116,
    71,
    81,
    54,
    49,
    45,
    206,
    210,
    110,
    105,
  ];

  /// 解密酷狗 KRC（Base64 → 跳过 4 字节文件头 → XOR → zlib）。
  static String? decryptKrc(String content) {
    try {
      final raw = base64Decode(content.replaceAll(RegExp(r'\s'), ''));
      if (raw.length <= 4) {
        return null;
      }
      final payload = Uint8List.fromList(raw.sublist(4));
      for (var index = 0; index < payload.length; index++) {
        payload[index] = payload[index] ^ _krcKey[index % _krcKey.length];
      }
      return _inflate(payload);
    } catch (_) {
      return null;
    }
  }

  static String? _inflate(List<int> bytes) {
    try {
      return utf8.decode(ZLibDecoder().convert(bytes));
    } catch (_) {
      // 部分平台会在 zlib 流后补零，去掉尾部填充再试。
      var end = bytes.length;
      while (end > 2 && bytes[end - 1] == 0) {
        end--;
      }
      if (end != bytes.length) {
        try {
          return utf8.decode(ZLibDecoder().convert(bytes.sublist(0, end)));
        } catch (_) {
          // 继续尝试原始 deflate。
        }
      }
    }

    try {
      final offset = bytes.length > 2 ? 2 : 0;
      return utf8.decode(ZLibDecoder(raw: true).convert(bytes.sublist(offset)));
    } catch (_) {
      return null;
    }
  }
}
