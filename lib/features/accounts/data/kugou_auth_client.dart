import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/network/dio_provider.dart';
import '../../search/data/search_platform.dart';
import 'account_http.dart';
import 'cookie_jar.dart';
import 'kugou_crypto.dart';
import 'kugou_device.dart';
import 'platform_account.dart';
import 'platform_auth_client.dart';

/// 酷狗网关的通用响应；在线歌单等扩展能力复用同一套签名与设备信息。
class KugouResponse {
  const KugouResponse({required this.body, required this.cookies, this.bytes});

  final Map<String, dynamic> body;
  final CookieJar cookies;
  final Uint8List? bytes;
}

/// 酷狗音乐普通版（非概念版）扫码登录。
class KugouAuthClient extends PlatformAuthClient {
  KugouAuthClient(this._dio, this._deviceStore);

  final Dio _dio;
  final KugouDeviceStore _deviceStore;

  static const _loginBase = 'https://login-user.kugou.com';
  static const _gatewayBase = 'https://gateway.kugou.com';
  static const _userServiceBase = 'https://userservice.kugou.com';

  @override
  SearchPlatform get platform => SearchPlatform.kugou;

  Future<KugouDevice> _ensureDevice() async {
    final existing = await _deviceStore.load();
    if (existing != null) {
      return existing;
    }
    final guid = KugouCrypto.createGuid();
    final device = KugouDevice(
      guid: guid,
      mid: KugouCrypto.calculateMid(guid),
      dfid: '-',
    );
    await _deviceStore.save(device);
    return device;
  }

  /// 供播放链路复用同一套本机设备标识。
  Future<KugouDevice> ensureDevice() => _ensureDevice();

  Future<KugouResponse> request({
    required String baseUrl,
    required String path,
    String method = 'GET',
    Map<String, String> extraParams = const {},
    CookieJar cookies = const {},
    String? data,
    String encryptType = 'android',
    Map<String, String> headers = const {},
    bool bytes = false,
    KugouDevice? device,
  }) async {
    final resolvedDevice = device ?? await _ensureDevice();
    final clientTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final params = <String, String>{
      'dfid': resolvedDevice.hasDfid ? resolvedDevice.dfid : '-',
      'mid': resolvedDevice.mid,
      'uuid': '-',
      'appid': KugouCrypto.appId,
      'clientver': KugouCrypto.clientVersion,
      'clienttime': '$clientTime',
      ...extraParams,
    };
    final token = cookies['token'];
    if (token != null && token.isNotEmpty) {
      params['token'] = token;
    }
    final userId = cookies['userid'];
    if (userId != null && userId.isNotEmpty) {
      params['userid'] = userId;
    }

    switch (encryptType) {
      case 'web':
        params['signature'] = KugouCrypto.webSignature(params);
      case 'register':
        params['signature'] = KugouCrypto.registerSignature(params);
      default:
        params['signature'] = KugouCrypto.androidSignature(params, data ?? '');
    }

    final response = await _dio.request<dynamic>(
      '$baseUrl$path',
      data: data,
      queryParameters: params,
      options: Options(
        method: method,
        headers: {
          'User-Agent': KugouCrypto.userAgent,
          'dfid': params['dfid']!,
          'mid': resolvedDevice.mid,
          'clienttime': '$clientTime',
          'kg-rc': '1',
          'kg-thash': '5d816a0',
          'kg-rec': '1',
          'kg-rf': 'B9EDA08A64250DEFFBCADDEE00F8F25F',
          if (cookies.isNotEmpty) 'Cookie': serializeCookie(cookies),
          ...headers,
        },
        contentType: data == null
            ? null
            : (encryptType == 'register'
                  ? Headers.formUrlEncodedContentType
                  : Headers.jsonContentType),
        responseType: bytes ? ResponseType.bytes : ResponseType.plain,
        validateStatus: (_) => true,
      ),
    );

    final responseCookies = mergeSetCookieHeaders({
      ...cookies,
    }, setCookieLines(response));
    if (bytes) {
      final raw = response.data;
      return KugouResponse(
        body: const {},
        cookies: responseCookies,
        bytes: raw is List<int> ? Uint8List.fromList(raw) : null,
      );
    }
    return KugouResponse(
      body: decodeJsonMap(response),
      cookies: responseCookies,
    );
  }

  @override
  Future<PlatformQrLogin> createQrLogin() async {
    final device = await _ensureDevice();
    final response = await request(
      baseUrl: _loginBase,
      path: '/v2/qrcode',
      extraParams: const {
        'appid': '1001',
        'type': '1',
        'plat': '4',
        'qrcode_txt':
            'https://h5.kugou.com/apps/loginQRCode/html/index.html?appid=1005&',
        'srcappid': KugouCrypto.srcAppId,
      },
      encryptType: 'web',
      device: device,
    );

    final data = response.body['data'];
    final key = data is Map ? data['qrcode']?.toString() : null;
    if (key == null || key.isEmpty) {
      throw const PlatformAuthException('酷狗二维码获取失败');
    }
    final qrImage = data is Map ? data['qrcode_img']?.toString() : null;

    return PlatformQrLogin(
      platform: platform,
      qrContent:
          'https://h5.kugou.com/apps/loginQRCode/html/index.html?qrcode=$key',
      qrImage: qrImage,
      payload: {'key': key},
      cookies: response.cookies,
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
  }

  @override
  Future<PlatformQrPoll> pollQrLogin(PlatformQrLogin session) async {
    final key = session.payload['key'] ?? '';
    if (key.isEmpty) {
      throw const PlatformAuthException('酷狗登录会话已失效');
    }

    final response = await request(
      baseUrl: _loginBase,
      path: '/v2/get_userinfo_qrcode',
      extraParams: {
        'plat': '4',
        'appid': KugouCrypto.appId,
        'srcappid': KugouCrypto.srcAppId,
        'qrcode': key,
      },
      cookies: session.cookies,
      encryptType: 'web',
    );
    final next = session.copyWith(cookies: response.cookies);
    final data = response.body['data'];
    final status = data is Map ? _asInt(data['status']) : 0;

    switch (status) {
      case 0:
        return PlatformQrPoll(PlatformQrStatus.expired, session: next);
      case 1:
        return PlatformQrPoll(PlatformQrStatus.pending, session: next);
      case 2:
        return PlatformQrPoll(PlatformQrStatus.confirmed, session: next);
      case 4:
        final token = data is Map ? data['token']?.toString() ?? '' : '';
        final userId = data is Map ? data['userid']?.toString() ?? '' : '';
        if (token.isEmpty || userId.isEmpty) {
          return PlatformQrPoll(PlatformQrStatus.refused, session: next);
        }
        final vipType = data is Map ? _asInt(data['vip_type']) : 0;
        final vipToken = data is Map ? data['vip_token']?.toString() : null;
        return _completeLogin(
          session: next,
          token: token,
          userId: userId,
          vipType: vipType,
          vipToken: vipToken,
        );
      default:
        return PlatformQrPoll(PlatformQrStatus.pending, session: next);
    }
  }

  Future<PlatformQrPoll> _completeLogin({
    required PlatformQrLogin session,
    required String token,
    required String userId,
    required int vipType,
    String? vipToken,
  }) async {
    var device = await _ensureDevice();
    try {
      device = await _registerDevice(device, token: token, userId: userId);
    } catch (error, stackTrace) {
      // 设备注册失败不阻止保存账号，播放时可能受限，可稍后重新注册。
      appLogger.e('酷狗设备注册失败', error: error, stackTrace: stackTrace);
    }

    final cookies = <String, String>{
      ...device.toCookies(),
      'token': token,
      'userid': userId,
      if (vipType > 0) 'vip_type': '$vipType',
      if (vipToken != null && vipToken.isNotEmpty) 'vip_token': vipToken,
    };
    final account = PlatformAccount(
      platform: platform,
      uid: userId,
      displayName: '酷狗用户 $userId',
      cookies: cookies,
      credential: {'guid': device.guid, 'mid': device.mid, 'dfid': device.dfid},
      updatedAt: DateTime.now(),
    );

    try {
      final profile = await fetchProfile(account);
      return PlatformQrPoll(
        PlatformQrStatus.success,
        session: session,
        account: account.copyWith(
          uid: profile.uid,
          displayName: profile.displayName,
          avatarUrl: profile.avatarUrl,
          vipLabel: profile.vipLabel,
          lastCheckedAt: DateTime.now(),
        ),
      );
    } catch (error, stackTrace) {
      appLogger.e('酷狗账号资料获取失败', error: error, stackTrace: stackTrace);
      return PlatformQrPoll(
        PlatformQrStatus.success,
        session: session,
        account: account.copyWith(
          vipLabel: vipType > 0 ? '酷狗 VIP' : null,
          lastCheckedAt: DateTime.now(),
        ),
      );
    }
  }

  Future<KugouDevice> _registerDevice(
    KugouDevice device, {
    required String token,
    required String userId,
  }) async {
    final key = KugouCrypto.randomKey();
    final md5Key = KugouCrypto.md5Hex(key);
    final aesKey = Uint8List.fromList(utf8.encode(md5Key.substring(0, 16)));
    final iv = Uint8List.fromList(utf8.encode(md5Key.substring(16, 32)));

    final encrypted = KugouCrypto.aesCbcEncrypt(
      data: Uint8List.fromList(utf8.encode(jsonEncode(_devicePayload(device)))),
      key: aesKey,
      iv: iv,
    );
    final p = KugouCrypto.rsaPkcs1Hex(
      jsonEncode({
        'aes': key,
        'uid': int.tryParse(userId) ?? 0,
        'token': token,
      }),
    );

    final response = await request(
      baseUrl: _userServiceBase,
      path: '/risk/v2/r_register_dev',
      method: 'POST',
      extraParams: {'part': '1', 'platid': '1', 'p': p},
      cookies: {...device.toCookies(), 'token': token, 'userid': userId},
      data: base64Encode(encrypted),
      encryptType: 'register',
      bytes: true,
      device: device,
    );

    final bytes = response.bytes;
    if (bytes == null || bytes.isEmpty) {
      throw const PlatformAuthException('酷狗设备注册响应为空');
    }
    final decrypted = KugouCrypto.aesCbcDecrypt(
      data: bytes,
      key: aesKey,
      iv: iv,
    );
    final parsed = jsonDecode(utf8.decode(decrypted));
    final dfid = parsed is Map && parsed['data'] is Map
        ? (parsed['data'] as Map)['dfid']?.toString()
        : null;
    if (parsed is! Map || (parsed['status'] as num?)?.toInt() != 1) {
      throw const PlatformAuthException('酷狗设备注册失败');
    }
    if (dfid == null || dfid.isEmpty) {
      throw const PlatformAuthException('酷狗设备注册未返回 dfid');
    }
    final updated = device.copyWith(dfid: dfid);
    await _deviceStore.save(updated);
    return updated;
  }

  Map<String, Object> _devicePayload(KugouDevice device) {
    return {
      'availableRamSize': 4983533568,
      'availableRomSize': 48114719,
      'availableSDSize': 48114717,
      'basebandVer': '',
      'batteryLevel': 100,
      'batteryStatus': 3,
      'brand': 'Redmi',
      'buildSerial': 'unknown',
      'device': 'marble',
      'imei': device.guid,
      'imsi': '',
      'manufacturer': 'Xiaomi',
      'uuid': device.guid,
      'accelerometer': false,
      'accelerometerValue': '',
      'gravity': false,
      'gravityValue': '',
      'gyroscope': false,
      'gyroscopeValue': '',
      'light': false,
      'lightValue': '',
      'magnetic': false,
      'magneticValue': '',
      'orientation': false,
      'orientationValue': '',
      'pressure': false,
      'pressureValue': '',
      'step_counter': false,
      'step_counterValue': '',
      'temperature': false,
      'temperatureValue': '',
    };
  }

  @override
  Future<PlatformProfile> fetchProfile(PlatformAccount account) async {
    final token = account.cookies['token'] ?? '';
    final userId = account.cookies['userid'] ?? '';
    if (token.isEmpty || userId.isEmpty) {
      throw const PlatformAuthException('酷狗账号未登录或登录已失效', sessionExpired: true);
    }

    final clientTime = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final p = KugouCrypto.rsaRawHex(
      jsonEncode({'token': token, 'clienttime': clientTime}),
    ).toUpperCase();
    final response = await request(
      baseUrl: _gatewayBase,
      path: '/v3/get_my_info',
      method: 'POST',
      extraParams: const {'plat': '1'},
      cookies: account.cookies,
      data: jsonEncode({
        'visit_time': clientTime,
        'usertype': 1,
        'p': p,
        'userid': int.tryParse(userId) ?? 0,
      }),
      headers: const {'x-router': 'usercenter.kugou.com'},
      device: deviceForAccount(account),
    );

    final body = response.body;
    final data = body['data'];
    if (_asInt(body['status']) != 1 || data is! Map<String, dynamic>) {
      final message = body['error_msg']?.toString() ?? '酷狗账号信息获取失败';
      throw PlatformAuthException(
        message,
        // 设备校验类失败不代表登录失效，避免误标为过期。
        sessionExpired: !message.contains('验证'),
      );
    }

    final uid = data['userid']?.toString() ?? userId;
    final vipType = _asInt(data['vip_type'] ?? account.cookies['vip_type']);
    return PlatformProfile(
      uid: uid,
      displayName:
          (data['nickname'] ?? data['nick_name'])?.toString() ?? '酷狗用户 $uid',
      avatarUrl:
          (data['pic'] ?? data['avatar'] ?? data['user_pic'] ?? data['img'])
              ?.toString(),
      vipLabel: vipType > 0 ? '酷狗 VIP' : null,
    );
  }

  /// 用账号保存的设备信息发起请求，缺少时回落到本机设备。
  KugouDevice? deviceForAccount(PlatformAccount account) {
    final guid = account.credential['guid'];
    final mid = account.credential['mid'];
    if (guid == null || guid.isEmpty || mid == null || mid.isEmpty) {
      return null;
    }
    return KugouDevice(
      guid: guid,
      mid: mid,
      dfid: account.credential['dfid'] ?? '-',
    );
  }

  DateTime? _lastRefreshAttemptAt;

  /// 普通版 token 续期：`login_by_token` + 固定 AES key/iv + 无填充 RSA。
  ///
  /// 只在登录态校验失败后调用，避免频繁请求平台接口。
  @override
  Future<PlatformAccount> refreshSession(PlatformAccount account) async {
    try {
      return await super.refreshSession(account);
    } on PlatformAuthException catch (error) {
      if (!error.sessionExpired) {
        rethrow;
      }
      final refreshed = await _refreshToken(account);
      if (refreshed == null) {
        rethrow;
      }
      return super.refreshSession(refreshed);
    }
  }

  Future<PlatformAccount?> _refreshToken(PlatformAccount account) async {
    final token = account.cookies['token'] ?? '';
    final userId = account.cookies['userid'] ?? '';
    if (token.isEmpty || userId.isEmpty) {
      return null;
    }

    final now = DateTime.now();
    final lastAttempt = _lastRefreshAttemptAt;
    if (lastAttempt != null &&
        now.difference(lastAttempt) < const Duration(minutes: 30)) {
      return null;
    }
    _lastRefreshAttemptAt = now;

    final device = deviceForAccount(account) ?? await _ensureDevice();
    final nowMs = now.millisecondsSinceEpoch;
    final clientTime = nowMs ~/ 1000;

    const tokenKey = '90b8382a1bb4ccdcf063102053fd75b8';
    const tokenIv = 'f063102053fd75b8';
    final tempKey = KugouCrypto.randomKey(16);
    final derivedKey = KugouCrypto.md5Hex(tempKey);
    final derivedIv = derivedKey.substring(16);

    final data = <String, Object>{
      'dfid': device.hasDfid ? device.dfid : (account.cookies['dfid'] ?? '-'),
      'p3': KugouCrypto.aesHexEncrypt(
        jsonEncode({'clienttime': clientTime, 'token': token}),
        key: tokenKey,
        iv: tokenIv,
      ),
      'plat': 1,
      't1': 0,
      't2': 0,
      't3': 'MCwwLDAsMCwwLDAsMCwwLDA=',
      'pk': KugouCrypto.rsaRawHex(
        jsonEncode({'clienttime_ms': nowMs, 'key': tempKey}),
      ),
      'params': KugouCrypto.aesHexEncrypt('{}', key: derivedKey, iv: derivedIv),
      'userid': userId,
      'clienttime_ms': nowMs,
    };

    try {
      // 该接口仅提供 HTTP 入口，需在 Android 上允许明文流量。
      final response = await request(
        baseUrl: 'http://login.user.kugou.com',
        path: '/v5/login_by_token',
        method: 'POST',
        cookies: account.cookies,
        data: jsonEncode(data),
        encryptType: 'android',
        device: device,
      );
      if (_asInt(response.body['status']) != 1) {
        return null;
      }
      final payload = response.body['data'];
      if (payload is! Map<String, dynamic>) {
        return null;
      }

      final updated = <String, String>{};
      final secuParams = payload['secu_params']?.toString() ?? '';
      if (secuParams.isNotEmpty) {
        try {
          final decrypted = KugouCrypto.aesHexDecrypt(
            secuParams,
            key: derivedKey,
            iv: derivedIv,
          );
          final decoded = jsonDecode(decrypted);
          if (decoded is Map) {
            for (final entry in decoded.entries) {
              final value = entry.value?.toString() ?? '';
              if (value.isNotEmpty) {
                updated['${entry.key}'] = value;
              }
            }
          } else if (decrypted.isNotEmpty) {
            updated['token'] = decrypted;
          }
        } catch (error, stackTrace) {
          appLogger.e(
            '酷狗 token 续期参数解析失败',
            error: error,
            stackTrace: stackTrace,
          );
        }
      }

      for (final key in ['t1', 'token', 'userid', 'vip_type', 'vip_token']) {
        final value = payload[key]?.toString() ?? '';
        if (value.isNotEmpty && !(key == 'userid' && value == '0')) {
          updated[key] = value;
        }
      }
      if ((updated['token'] ?? '').isEmpty) {
        return null;
      }

      return account.copyWith(
        cookies: {...account.cookies, ...response.cookies, ...updated},
      );
    } catch (error, stackTrace) {
      appLogger.e('酷狗 token 自动续期失败', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  static int _asInt(Object? value) {
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('$value') ?? 0;
  }
}

final kugouAuthClientProvider = Provider<KugouAuthClient>(
  (ref) => KugouAuthClient(
    ref.watch(dioProvider),
    ref.watch(kugouDeviceStoreProvider),
  ),
);
