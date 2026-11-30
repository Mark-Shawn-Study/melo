import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart' as pc;

/// 酷狗普通版（非概念版）的公共参数、签名与加密。
abstract final class KugouCrypto {
  static const appId = '1005';
  static const srcAppId = '2919';
  static const clientVersion = '20489';
  static const userAgent =
      'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi';

  static const webSalt = 'NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt';
  static const androidSalt = 'OIlwieks28dk2k092lksi2UIkp';
  static const _registerSalt = '1014';

  /// 酷狗普通版 RSA 公钥（SPKI DER 中的 modulus）。
  static const _rsaModulus =
      'c8006ed03842d2628209bd314984ca5ed6cfe06e30c95f9d4704d9c49791d7a935'
      'ba950ecb0bc8ebf5f5994f0bac927a7eb151b3c1de343303fa539c83136eccfd'
      '7d7e511e2dbce18eaa9f784c9b50d443e75865979e0a5e216e46c684066a8d6b'
      '998580bbaa22d73f5790286bb14742e83244e44db6d707ffe162c5c7002d45';

  static String md5Hex(String value) {
    return md5.convert(utf8.encode(value)).toString();
  }

  /// Web 接口签名：参数按 key 排序后拼接。
  static String webSignature(Map<String, String> params) {
    final joined = _sortedJoin(params);
    return md5Hex('$webSalt$joined$webSalt');
  }

  /// Android 接口签名，额外拼接请求体。
  static String androidSignature(
    Map<String, String> params, [
    String data = '',
  ]) {
    final joined = _sortedJoin(params);
    return md5Hex('$androidSalt$joined$data$androidSalt');
  }

  /// 设备注册接口签名。
  static String registerSignature(Map<String, String> params) {
    final joined = _sortedJoin(params);
    return md5Hex('$_registerSalt$joined$_registerSalt');
  }

  static String _sortedJoin(Map<String, String> params) {
    final keys = params.keys.toList()..sort();
    return keys.map((key) => '$key=${params[key]}').join();
  }

  /// RSA PKCS#1 v1.5 加密，返回十六进制字符串；用于设备注册。
  static String rsaPkcs1Hex(String plain) {
    final publicKey = pc.RSAPublicKey(
      BigInt.parse(_rsaModulus, radix: 16),
      BigInt.from(65537),
    );
    final engine = pc.PKCS1Encoding(pc.RSAEngine())
      ..init(true, pc.PublicKeyParameter<pc.RSAPublicKey>(publicKey));
    final encrypted = engine.process(Uint8List.fromList(utf8.encode(plain)));
    return encrypted
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  /// 无填充 RSA（textbook RSA），返回定长十六进制；酷狗用户信息接口使用。
  static String rsaRawHex(String plain) {
    final modulus = BigInt.parse(_rsaModulus, radix: 16);
    final hex = utf8
        .encode(plain)
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final encrypted = BigInt.parse(
      hex,
      radix: 16,
    ).modPow(BigInt.from(65537), modulus);
    return encrypted.toRadixString(16).padLeft(_rsaModulus.length, '0');
  }

  static Uint8List aesCbcEncrypt({
    required Uint8List data,
    required Uint8List key,
    required Uint8List iv,
  }) {
    return _aesCipher(true, key, iv).process(data);
  }

  static Uint8List aesCbcDecrypt({
    required Uint8List data,
    required Uint8List key,
    required Uint8List iv,
  }) {
    return _aesCipher(false, key, iv).process(data);
  }

  /// 十六进制输出 / 输入的 AES-CBC，用于酷狗 token 续期接口。
  static String aesHexEncrypt(
    String plain, {
    required String key,
    required String iv,
  }) {
    final encrypted = aesCbcEncrypt(
      data: Uint8List.fromList(utf8.encode(plain)),
      key: Uint8List.fromList(utf8.encode(key)),
      iv: Uint8List.fromList(utf8.encode(iv)),
    );
    return encrypted
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  static String aesHexDecrypt(
    String hex, {
    required String key,
    required String iv,
  }) {
    final bytes = <int>[];
    for (var index = 0; index + 1 < hex.length; index += 2) {
      bytes.add(int.parse(hex.substring(index, index + 2), radix: 16));
    }
    final decrypted = aesCbcDecrypt(
      data: Uint8List.fromList(bytes),
      key: Uint8List.fromList(utf8.encode(key)),
      iv: Uint8List.fromList(utf8.encode(iv)),
    );
    return utf8.decode(decrypted);
  }

  static pc.PaddedBlockCipherImpl _aesCipher(
    bool forEncryption,
    Uint8List key,
    Uint8List iv,
  ) {
    return pc.PaddedBlockCipherImpl(
      pc.PKCS7Padding(),
      pc.CBCBlockCipher(pc.AESEngine()),
    )..init(
      forEncryption,
      pc.PaddedBlockCipherParameters<pc.CipherParameters, pc.CipherParameters?>(
        pc.ParametersWithIV<pc.KeyParameter>(pc.KeyParameter(key), iv),
        null,
      ),
    );
  }

  /// 与 KuGouMusicApi 的 calculateGuid 一致：MD5(随机 UUID)。
  static String createGuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    final uuid =
        '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
    return md5Hex(uuid);
  }

  static String calculateMid(String guid) {
    return BigInt.parse(md5Hex(guid), radix: 16).toString();
  }

  static String randomKey([int length = 6]) {
    const pool = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    return List.generate(
      length,
      (_) => pool[random.nextInt(pool.length)],
    ).join();
  }
}
