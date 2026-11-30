import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/network/dio_provider.dart';
import '../../search/data/search_platform.dart';
import 'account_http.dart';
import 'cookie_jar.dart';
import 'netease_crypto.dart';
import 'netease_device.dart';
import 'platform_account.dart';
import 'platform_auth_client.dart';

/// 网易云音乐扫码登录。
///
/// 二维码、资料与续期都走 eapi 加密并携带设备信息；
/// 明文 api 在扫码后容易被风控返回 8821。
class NeteaseAuthClient extends PlatformAuthClient {
  NeteaseAuthClient(this._dio, this._deviceStore);

  final Dio _dio;
  final NeteaseDeviceStore _deviceStore;

  static const _baseUrl = 'https://interface.music.163.com';
  static const _referer = 'https://music.163.com/';
  static const _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Mobile/15E148';

  String? _deviceId;

  @override
  SearchPlatform get platform => SearchPlatform.netease;

  Future<String> _resolveDeviceId() async {
    return _deviceId ??= await _deviceStore.deviceId();
  }

  /// eapi 通用请求入口；在线歌单等扩展能力复用同一套设备信息与加密。
  Future<Response<String>> eapiPost(
    String path,
    Map<String, Object?> data,
    CookieJar cookies,
  ) async {
    final deviceId = await _resolveDeviceId();
    final now = DateTime.now();
    final header = <String, Object?>{
      'osver': '16',
      'deviceId': deviceId,
      'os': 'android',
      'appver': '9.1.65',
      'versioncode': '140',
      'mobilename': '',
      'buildver': '${now.millisecondsSinceEpoch ~/ 1000}',
      'resolution': '1920x1080',
      '__csrf': cookies['__csrf'] ?? '',
      'channel': '',
      'requestId': '${now.millisecondsSinceEpoch}_${Random().nextInt(10000)}',
      if (cookies['MUSIC_U'] != null) 'MUSIC_U': cookies['MUSIC_U'],
      if (cookies['MUSIC_A'] != null) 'MUSIC_A': cookies['MUSIC_A'],
    };
    final params = NeteaseCrypto.eapiParams(path, {...data, 'header': header});

    return _dio.post<String>(
      '$_baseUrl/eapi$path',
      data: {'params': params},
      options: Options(
        contentType: Headers.formUrlEncodedContentType,
        headers: {
          'Referer': _referer,
          'User-Agent': _userAgent,
          if (cookies.isNotEmpty) 'Cookie': serializeCookie(cookies),
        },
        responseType: ResponseType.plain,
      ),
    );
  }

  @override
  Future<PlatformQrLogin> createQrLogin() async {
    try {
      final response = await eapiPost('/api/login/qrcode/unikey', const {
        'type': 3,
      }, const {});
      final key = decodeJsonMap(response)['unikey'] as String?;
      if (key == null || key.isEmpty) {
        throw const PlatformAuthException('网易云二维码获取失败');
      }
      return PlatformQrLogin(
        platform: platform,
        qrContent: 'https://music.163.com/login?codekey=$key',
        payload: {'key': key},
        cookies: mergeSetCookieHeaders({}, setCookieLines(response)),
        expiresAt: DateTime.now().add(const Duration(minutes: 5)),
      );
    } on PlatformAuthException {
      rethrow;
    } catch (error) {
      throw PlatformAuthException('网易云二维码获取失败：$error');
    }
  }

  @override
  Future<PlatformQrPoll> pollQrLogin(PlatformQrLogin session) async {
    final key = session.payload['key'] ?? '';
    if (key.isEmpty) {
      throw const PlatformAuthException('网易云登录会话已失效');
    }

    final response = await eapiPost('/api/login/qrcode/client/login', {
      'key': key,
      'type': 3,
    }, session.cookies);
    final body = decodeJsonMap(response);
    final cookies = mergeSetCookieHeaders({
      ...session.cookies,
    }, setCookieLines(response));
    final bodyCookie = body['cookie'];
    if (bodyCookie is String) {
      mergeCookieJar(cookies, parseCookieString(bodyCookie));
    }
    final next = session.copyWith(cookies: cookies);
    final code = (body['code'] as num?)?.toInt();
    appLogger.d('网易云扫码状态：$code');

    switch (code) {
      case 800:
        return PlatformQrPoll(PlatformQrStatus.expired, session: next);
      case 801:
        return PlatformQrPoll(PlatformQrStatus.pending, session: next);
      case 802:
        return PlatformQrPoll(PlatformQrStatus.scanned, session: next);
      case 803:
        final account = PlatformAccount(
          platform: platform,
          uid: '',
          displayName: '',
          cookies: cookies,
          updatedAt: DateTime.now(),
        );
        PlatformProfile? profile;
        try {
          profile = await fetchProfile(account);
        } catch (error, stackTrace) {
          // 扫码已经成功，资料获取失败不应丢掉这次登录；
          // 下一次保活校验会补全资料。
          appLogger.e('网易云登录成功但资料获取失败', error: error, stackTrace: stackTrace);
        }
        return PlatformQrPoll(
          PlatformQrStatus.success,
          session: next,
          account: account.copyWith(
            uid: profile?.uid ?? '',
            displayName: profile?.displayName ?? '网易云音乐账号',
            avatarUrl: profile?.avatarUrl,
            vipLabel: profile?.vipLabel ?? '',
            lastCheckedAt: DateTime.now(),
          ),
        );
      case 8821:
        appLogger.w('网易云二维码登录被风控限制（8821）');
        return PlatformQrPoll(PlatformQrStatus.expired, session: next);
      default:
        return PlatformQrPoll(PlatformQrStatus.pending, session: next);
    }
  }

  @override
  Future<PlatformProfile> fetchProfile(PlatformAccount account) async {
    final response = await eapiPost(
      '/api/nuser/account/get',
      const {},
      account.cookies,
    );
    final body = decodeJsonMap(response);
    final profile = body['profile'];
    if (profile is! Map<String, dynamic> || profile['userId'] == null) {
      throw const PlatformAuthException('网易云账号未登录或登录已失效', sessionExpired: true);
    }

    final userId = profile['userId'];
    final vipType = (profile['vipType'] as num?)?.toInt() ?? 0;
    return PlatformProfile(
      uid: '$userId',
      displayName: profile['nickname'] as String? ?? '网易云用户 $userId',
      avatarUrl: profile['avatarUrl'] as String?,
      vipLabel: switch (vipType) {
        11 => '黑胶 VIP',
        10 => '音乐包',
        _ => null,
      },
    );
  }

  @override
  Future<PlatformAccount> refreshSession(PlatformAccount account) async {
    var cookies = {...account.cookies};
    try {
      final response = await eapiPost(
        '/api/login/token/refresh',
        const {},
        cookies,
      );
      cookies = mergeSetCookieHeaders(cookies, setCookieLines(response));
    } catch (_) {
      // 续期失败时继续用现有 Cookie 校验，失效与否由资料接口判断。
    }
    return super.refreshSession(account.copyWith(cookies: cookies));
  }
}

final neteaseAuthClientProvider = Provider<NeteaseAuthClient>(
  (ref) => NeteaseAuthClient(
    ref.watch(dioProvider),
    ref.watch(neteaseDeviceStoreProvider),
  ),
);
