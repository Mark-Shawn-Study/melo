import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' as pc;

/// 网易云 eapi 请求加密。
///
/// 二维码登录与账号资料都走 eapi；明文 api 在扫码后经常被风控返回 8821。
abstract final class NeteaseCrypto {
  static const eapiKey = 'e82ckenh8dichen8';

  static String md5Hex(String value) {
    return md5.convert(utf8.encode(value)).toString();
  }

  /// AES-128-ECB + PKCS7，输出大写十六进制。
  static String aesEcbHex(String text, String key) {
    final cipher =
        pc.PaddedBlockCipherImpl(
          pc.PKCS7Padding(),
          pc.ECBBlockCipher(pc.AESEngine()),
        )..init(
          true,
          pc.PaddedBlockCipherParameters<
            pc.CipherParameters,
            pc.CipherParameters?
          >(pc.KeyParameter(Uint8List.fromList(utf8.encode(key))), null),
        );
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(text)));
    return encrypted
        .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();
  }

  static String eapiParams(String path, Map<String, Object?> payload) {
    final text = jsonEncode(payload);
    final digest = md5Hex('nobody${path}use${text}md5forencrypt');
    final raw = '$path-36cd479b6b5-$text-36cd479b6b5-$digest';
    return aesEcbHex(raw, eapiKey);
  }

  /// 持久化到本机的设备 ID，模拟真实客户端。
  static String randomDeviceId() {
    final random = Random.secure();
    return List.generate(
      20,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join().toUpperCase();
  }
}
