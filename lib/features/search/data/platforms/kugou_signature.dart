import 'dart:convert';

import 'package:crypto/crypto.dart';

/// 酷狗 Android 客户端的公共参数与签名。
///
/// 搜索、歌词等接口共用同一套签名算法：
/// `md5(salt + key=value 按 key 排序拼接 + salt)`。
abstract final class KugouSignature {
  static const appId = '1005';
  static const clientVersion = '20489';

  static const userAgent =
      'Android15-1070-11083-46-0-DiscoveryDRADProtocol-wifi';

  static const _salt = 'OIlwieks28dk2k092lksi2UIkp';
  static const _deviceGuid = '6f1d2c3a-9b8e-4d5a-8f71-2c3d4e5f6a7b';

  /// 与 KuGouMusicApi 的 calculateMid 一致：MD5(guid) 的十六进制转十进制。
  static final String mid = BigInt.parse(
    md5Hex(_deviceGuid),
    radix: 16,
  ).toString();

  static int clientTime() => DateTime.now().millisecondsSinceEpoch ~/ 1000;

  static Map<String, String> defaultParams(int clientTime) => {
    'dfid': '-',
    'mid': mid,
    'uuid': '-',
    'appid': appId,
    'clientver': clientVersion,
    'clienttime': '$clientTime',
  };

  static Map<String, String> headers(int clientTime) => {
    'User-Agent': userAgent,
    'dfid': '-',
    'mid': mid,
    'clienttime': '$clientTime',
  };

  static String sign(Map<String, String> params) {
    final keys = params.keys.toList()..sort();
    final joined = keys.map((key) => '$key=${params[key]}').join();
    return md5Hex('$_salt$joined$_salt');
  }

  static String md5Hex(String value) =>
      md5.convert(utf8.encode(value)).toString();
}
