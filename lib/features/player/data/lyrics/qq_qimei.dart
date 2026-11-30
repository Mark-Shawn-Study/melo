import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:pointycastle/export.dart' as pc;

/// QIMEI 是 QQ 音乐 App 端接口要求的设备标识。
class QqQimei {
  const QqQimei({required this.q16, required this.q36});

  final String q16;
  final String q36;
}

/// 与 QQMusicApi 默认设备保持一致的设备指纹；每次启动重新生成即可。
class QqDeviceProfile {
  QqDeviceProfile.random()
    : androidId = _randomHex(16),
      imei = _randomImei(),
      openUdid = _randomHex(32),
      procVersion =
          'Linux 5.4.0-54-generic-${_randomAlphaNum(8)} '
          '(android-build@google.com)',
      rom =
          'xiaomi/iarim/sagit:10/eomam.200122.001/'
          '${_random.nextInt(9000000) + 1000000}:user/release-keys';

  static final _random = Random.secure();

  final String androidId;
  final String imei;
  final String openUdid;
  final String procVersion;
  final String rom;

  String get brand => 'Xiaomi';
  String get device => 'sagit';
  String get model => 'MI 6';
  String get osRelease => '10';
  int get osSdk => 29;
}

/// 申请 QIMEI，并缓存 24 小时。
class QqQimeiClient {
  QqQimeiClient(this._dio, this._device);

  final Dio _dio;
  final QqDeviceProfile _device;

  QqQimei? _cached;
  DateTime? _cachedAt;

  static const _url = 'https://api.tencentmusic.com/tme/trpc/proxy';
  static const _appKey = '0AND0HD6FE4HY80F';
  static const _secret = 'ZdJqM15EeO2zWc08';
  static const _channelId = '10003505';
  static const _packageId = 'com.tencent.qqmusic';
  static const _appVersion = '14.9.0.8';
  static const _sdkVersion = '1.2.13.6';

  Future<QqQimei?> fetch() async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < const Duration(hours: 24)) {
      return cached;
    }

    final result = await _request();
    if (result != null) {
      _cached = result;
      _cachedAt = DateTime.now();
    }
    return result;
  }

  Future<QqQimei?> _request() async {
    try {
      final timestamp =
          DateTime.now().millisecondsSinceEpoch ~/
          Duration.millisecondsPerSecond;
      final cryptKey = _randomHex(16);
      final nonce = _randomHex(16);
      final params = _aesEncrypt(cryptKey, jsonEncode(_payload()));
      final key = _rsaEncrypt(cryptKey);
      final extra = '{"appKey":"$_appKey"}';
      final requestSign = _md5Hex(
        '$key$params${timestamp * 1000}$nonce$_secret$extra',
      );

      final response = await _dio.post<String>(
        _url,
        data: {
          'app': 0,
          'os': 1,
          'qimeiParams': {
            'key': key,
            'params': params,
            'time': '$timestamp',
            'nonce': nonce,
            'sign': requestSign,
            'extra': extra,
          },
        },
        options: Options(
          headers: {
            'Host': 'api.tencentmusic.com',
            'method': 'GetQimei',
            'service': 'trpc.tme_datasvr.qimeiproxy.QimeiProxy',
            'appid': 'qimei_qq_android',
            'sign': _md5Hex(
              'qimei_qq_androidpzAuCmaFAaFaHrdakPjLIEqKrGnSOOvH$timestamp',
            ),
            'user-agent': 'QQMusic',
            'timestamp': '$timestamp',
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decodeMap(response.data);
      final data = body?['data'];
      final inner = data is String ? _decodeMap(data) : data;
      final qimei = inner is Map ? inner['data'] : null;
      if (qimei is! Map) {
        return null;
      }
      final q16 = qimei['q16'];
      final q36 = qimei['q36'];
      if (q16 is! String || q36 is! String || q16.isEmpty || q36.isEmpty) {
        return null;
      }
      return QqQimei(q16: q16, q36: q36);
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> _payload() {
    final reserved = {
      'harmony': '0',
      'clone': '0',
      'containe': '',
      'oz': 'UhYmelwouA+V2nPWbOvLTgN2/m8jwGB+yUB5v9tysQg=',
      'oo': 'Xecjt+9S1+f8Pz2VLSxgpw==',
      'kelong': '0',
      'uptimes': _formatUtc(
        DateTime.now().subtract(
          Duration(seconds: Random.secure().nextInt(14400)),
        ),
      ),
      'multiUser': '0',
      'bod': _device.brand,
      'dv': _device.device,
      'firstLevel': '',
      'manufact': _device.brand,
      'name': _device.model,
      'host': 'se.infra',
      'kernel': _device.procVersion,
    };

    return {
      'androidId': _device.androidId,
      'platformId': 1,
      'appKey': _appKey,
      'appVersion': _appVersion,
      'beaconIdSrc': _randomBeaconId(),
      'brand': _device.brand,
      'channelId': _channelId,
      'cid': '',
      'imei': _device.imei,
      'imsi': '',
      'mac': '',
      'model': _device.model,
      'networkType': 'unknown',
      'oaid': '',
      'osVersion': 'Android ${_device.osRelease},level ${_device.osSdk}',
      'qimei': '',
      'qimei36': '',
      'sdkVersion': _sdkVersion,
      'targetSdkVersion': '33',
      'audit': '',
      'userId': '{}',
      'packageId': _packageId,
      'deviceType': 'Phone',
      'sdkName': '',
      'reserved': jsonEncode(reserved),
    };
  }

  /// AES-CBC，密钥和 IV 都是同一个 16 字符随机串。
  String _aesEncrypt(String key, String plain) {
    final keyBytes = utf8.encode(key);
    final cipher =
        pc.PaddedBlockCipherImpl(
          pc.PKCS7Padding(),
          pc.CBCBlockCipher(pc.AESEngine()),
        )..init(
          true,
          pc.PaddedBlockCipherParameters<
            pc.CipherParameters,
            pc.CipherParameters?
          >(
            pc.ParametersWithIV<pc.KeyParameter>(
              pc.KeyParameter(Uint8List.fromList(keyBytes)),
              Uint8List.fromList(keyBytes),
            ),
            null,
          ),
        );
    final encrypted = cipher.process(Uint8List.fromList(utf8.encode(plain)));
    return base64Encode(encrypted);
  }

  String _rsaEncrypt(String content) {
    final publicKey = pc.RSAPublicKey(
      BigInt.parse(_rsaModulus, radix: 16),
      BigInt.from(65537),
    );
    final engine = pc.PKCS1Encoding(pc.RSAEngine())
      ..init(true, pc.PublicKeyParameter<pc.RSAPublicKey>(publicKey));
    final encrypted = engine.process(Uint8List.fromList(utf8.encode(content)));
    return base64Encode(encrypted);
  }

  static Map<String, dynamic>? _decodeMap(String? body) {
    if (body == null || body.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  static String _md5Hex(String value) =>
      md5.convert(utf8.encode(value)).toString();

  static String _randomBeaconId() {
    const special = {
      1,
      2,
      13,
      14,
      17,
      18,
      21,
      22,
      25,
      26,
      29,
      30,
      33,
      34,
      37,
      38,
    };
    final now = DateTime.now().toUtc();
    final month = '${now.year}-${_two(now.month)}-01';
    final rand1 = Random.secure().nextInt(900000) + 100000;
    final rand2 = Random.secure().nextInt(900000000) + 100000000;
    final buffer = StringBuffer();

    for (var index = 1; index <= 40; index++) {
      if (special.contains(index)) {
        buffer.write('k$index:$month$rand1.$rand2');
      } else if (index == 3) {
        buffer.write('k3:0000000000000000');
      } else if (index == 4) {
        buffer.write('k4:${_randomHex(16).replaceAll('0', '1')}');
      } else {
        buffer.write('k$index:${Random.secure().nextInt(10000)}');
      }
      buffer.write(';');
    }
    return buffer.toString();
  }

  static String _formatUtc(DateTime time) {
    final utc = time.toUtc();
    return '${utc.year}-${_two(utc.month)}-${_two(utc.day)} '
        '${_two(utc.hour)}:${_two(utc.minute)}:${_two(utc.second)}';
  }

  static String _two(int value) => value.toString().padLeft(2, '0');

  /// QQ 音乐 QIMEI 服务的 RSA 公钥（1024 位）模数。
  static const _rsaModulus =
      'c4231830a2eb5fc2827170641e79d80fec51bda9a22e4b4ab37d1f205a4ae44d'
      '928cda25879f66a3429051663312a127faf8a246bdaaf63918417e90d7c95b5'
      '908aa6a2d0f852e4a6770294a548ac1c2fe8f1f252fb826f4ac86ab9a00e7ce4'
      '7d002a56e7c4b51eb889acc60ca6adbc9f72e81f4d31b1dd7464805264530ab1d';
}

String _randomHex(int length) {
  const chars = '0123456789abcdef';
  return List.generate(
    length,
    (_) => chars[Random.secure().nextInt(chars.length)],
  ).join();
}

String _randomAlphaNum(int length) {
  const chars =
      'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
  return List.generate(
    length,
    (_) => chars[Random.secure().nextInt(chars.length)],
  ).join();
}

String _randomImei() {
  final digits = List.generate(14, (_) => Random.secure().nextInt(10));
  var sum = 0;
  for (var index = 0; index < digits.length; index++) {
    var digit = digits[index];
    if (index.isOdd) {
      digit *= 2;
      if (digit > 9) {
        digit -= 9;
      }
    }
    sum += digit;
  }
  final check = (10 - sum % 10) % 10;
  return '${digits.join()}$check';
}
