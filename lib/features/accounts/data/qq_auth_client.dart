import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/network/dio_provider.dart';
import '../../search/data/search_platform.dart';
import 'account_http.dart';
import 'cookie_jar.dart';
import 'platform_account.dart';
import 'platform_auth_client.dart';

class _QqRaw {
  const _QqRaw({
    required this.status,
    required this.data,
    required this.headers,
    required this.cookies,
  });

  final int status;
  final dynamic data;
  final Map<String, List<String>> headers;
  final CookieJar cookies;

  String? header(String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) {
        return entry.value.isEmpty ? null : entry.value.first;
      }
    }
    return null;
  }

  Map<String, dynamic> get json {
    final body = data;
    if (body is Map<String, dynamic>) {
      return body;
    }
    if (body is! String || body.isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : const {};
    } on FormatException {
      return const {};
    }
  }
}

/// QQ 音乐扫码登录。
///
/// 完整链路：ptqrshow → ptqrlogin → check_sig → OAuth authorize →
/// QQConnectLogin.LoginServer。最终只保留 uin / qm_keyst 等播放所需 Cookie。
class QqAuthClient extends PlatformAuthClient {
  QqAuthClient(this._dio);

  final Dio _dio;

  DateTime? _lastRefreshAt;

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';
  static const _qqMusicUa = 'QQMusic 14090008(android 15)';
  static const _qrReferer = 'https://xui.ptlogin2.qq.com/';
  static const _musicu = 'https://u.y.qq.com/cgi-bin/musicu.fcg';

  @override
  SearchPlatform get platform => SearchPlatform.qqMusic;

  Future<_QqRaw> _raw(
    String url, {
    String method = 'GET',
    Map<String, String>? query,
    Object? body,
    String? contentType,
    Map<String, String> headers = const {},
    CookieJar cookies = const {},
    ResponseType responseType = ResponseType.plain,
    bool followRedirects = false,
    int maxRedirects = 5,
  }) async {
    final jar = <String, String>{...cookies};
    var currentUrl = url;
    var currentMethod = method;
    Object? currentBody = body;
    String? currentContentType = contentType;
    Map<String, String>? currentQuery = query;

    for (var hop = 0; hop <= maxRedirects; hop++) {
      final response = await _dio.request<dynamic>(
        currentUrl,
        data: currentBody,
        queryParameters: currentQuery,
        options: Options(
          method: currentMethod,
          headers: {
            'User-Agent': _desktopUa,
            'Referer': _qrReferer,
            ...headers,
            if (jar.isNotEmpty) 'Cookie': serializeCookie(jar),
          },
          contentType: currentContentType,
          responseType: responseType,
          followRedirects: false,
          validateStatus: (_) => true,
        ),
      );
      mergeSetCookieHeaders(jar, setCookieLines(response));
      final status = response.statusCode ?? 0;
      final location = responseHeader(response, 'location');
      final isRedirect = status >= 300 && status < 400;
      if (!followRedirects ||
          !isRedirect ||
          location == null ||
          hop == maxRedirects) {
        return _QqRaw(
          status: status,
          data: response.data,
          headers: response.headers.map,
          cookies: jar,
        );
      }
      currentUrl = Uri.parse(currentUrl).resolve(location).toString();
      currentQuery = null;
      if (status == 302 || status == 303) {
        currentMethod = 'GET';
        currentBody = null;
        currentContentType = null;
      }
    }
    throw const PlatformAuthException('QQ 登录请求重定向过多');
  }

  /// 通用 musicu 请求。
  ///
  /// 在线歌单等扩展能力复用与账号校验相同的 Web 端 comm 与 Cookie；
  /// 平台模块名与参数参考工作区的 QQMusicApi（musicu 链路）。
  Future<Map<String, dynamic>> requestMusicu(
    PlatformAccount account,
    String module,
    String method,
    Map<String, Object?> param,
  ) async {
    final uin = _normalizeUin(
      account.cookies['uin'] ??
          account.cookies['qqmusic_uin'] ??
          account.credential['str_musicid'] ??
          account.credential['musicid'] ??
          account.uid,
    );
    final musicKey = _musicKey(account);
    final musicId = _numericUin(uin);
    if (musicId <= 0 || musicKey.isEmpty) {
      throw const PlatformAuthException(
        'QQ 音乐账号缺少 uin / qm_keyst，请重新扫码登录',
        sessionExpired: true,
      );
    }

    final gTk = _hash33(musicKey, 5381);
    final response = await _dio.post<String>(
      _musicu,
      data: jsonEncode({
        'comm': {
          'ct': 24,
          'cv': 4747474,
          'platform': 'yqq.json',
          'chid': '0',
          'uin': musicId,
          'g_tk': gTk,
          'g_tk_new_20200303': gTk,
          'format': 'json',
          'inCharset': 'utf-8',
          'outCharset': 'utf-8',
          'notice': 0,
          'need_new_code': 1,
        },
        'req_0': {'module': module, 'method': method, 'param': param},
      }),
      options: Options(
        contentType: Headers.jsonContentType,
        headers: {
          'User-Agent': _desktopUa,
          'Referer': 'https://y.qq.com/',
          'Cookie':
              'uin=$uin; qqmusic_uin=$uin; '
              'qm_keyst=$musicKey; qqmusic_key=$musicKey',
        },
        responseType: ResponseType.plain,
      ),
    );

    final body = decodeJsonMap(response);
    final req = body['req_0'];
    if (req is! Map<String, dynamic>) {
      throw const PlatformAuthException('QQ 音乐响应数据异常');
    }
    final code = (req['code'] as num?)?.toInt() ?? -1;
    if (code == 1000 || code == 104401 || code == 104400) {
      throw const PlatformAuthException('QQ 音乐登录凭证已失效', sessionExpired: true);
    }
    if (code != 0) {
      throw PlatformAuthException(
        req['message']?.toString() ?? 'QQ 音乐接口失败（$code）',
      );
    }
    final data = req['data'];
    return data is Map<String, dynamic> ? data : const {};
  }

  @override
  Future<PlatformQrLogin> createQrLogin() async {
    final loginPage = await _raw(
      'https://xui.ptlogin2.qq.com/cgi-bin/xlogin',
      query: const {
        'appid': '716027609',
        'daid': '383',
        'style': '33',
        'login_text': '授权并登录',
        'hide_title_bar': '1',
        'hide_border': '1',
        'target': 'self',
        's_url': 'https://graph.qq.com/oauth2.0/login_jump',
        'pt_3rd_aid': '100497308',
        'pt_feedback_link':
            'https://support.qq.com/products/77942?customInfo=.appid100497308',
      },
      headers: const {'Referer': 'https://y.qq.com/'},
      followRedirects: true,
    );

    final response = await _raw(
      'https://ssl.ptlogin2.qq.com/ptqrshow',
      query: {
        'appid': '716027609',
        'e': '2',
        'l': 'M',
        's': '3',
        'd': '72',
        'v': '4',
        't': '${DateTime.now().millisecondsSinceEpoch}',
        'daid': '383',
        'pt_3rd_aid': '100497308',
        'u1': 'https://graph.qq.com/oauth2.0/login_jump',
      },
      headers: const {'Referer': _qrReferer},
      cookies: loginPage.cookies,
      responseType: ResponseType.bytes,
      followRedirects: true,
    );

    final qrsig = response.cookies['qrsig'] ?? '';
    final bytes = response.data;
    if (qrsig.isEmpty || bytes is! List<int> || bytes.isEmpty) {
      throw const PlatformAuthException('QQ 二维码获取失败');
    }

    return PlatformQrLogin(
      platform: platform,
      qrContent: '',
      qrImage: 'data:image/png;base64,${base64Encode(bytes)}',
      payload: {
        'qrsig': qrsig,
        'loginSig':
            response.cookies['pt_login_sig'] ??
            loginPage.cookies['pt_login_sig'] ??
            '',
      },
      cookies: response.cookies,
      expiresAt: DateTime.now().add(const Duration(minutes: 5)),
    );
  }

  @override
  Future<PlatformQrPoll> pollQrLogin(PlatformQrLogin session) async {
    final qrsig = session.payload['qrsig'] ?? session.cookies['qrsig'] ?? '';
    if (qrsig.isEmpty) {
      throw const PlatformAuthException('QQ 登录会话已失效');
    }
    final loginSig =
        session.payload['loginSig'] ?? session.cookies['pt_login_sig'] ?? '';

    final response = await _raw(
      'https://ssl.ptlogin2.qq.com/ptqrlogin',
      query: {
        'u1': 'https://graph.qq.com/oauth2.0/login_jump',
        'ptqrtoken': '${_hash33(qrsig)}',
        'login_sig': loginSig,
        'ptredirect': '0',
        'h': '1',
        't': '1',
        'g': '1',
        'from_ui': '1',
        'ptlang': '2052',
        'action': '0-0-${DateTime.now().millisecondsSinceEpoch}',
        'js_ver': '23111510',
        'js_type': '1',
        'pt_uistyle': '40',
        'aid': '716027609',
        'daid': '383',
        'pt_3rd_aid': '100497308',
        'has_onekey': '1',
        'pt_js_version': 'v1.48.1',
      },
      headers: const {'User-Agent': _qqMusicUa, 'Referer': _qrReferer},
      cookies: session.cookies,
      followRedirects: true,
    );

    final nextSig = response.cookies['pt_login_sig'];
    final updated = session.copyWith(
      cookies: response.cookies,
      payload: {
        ...session.payload,
        if (nextSig != null && nextSig.isNotEmpty) 'loginSig': nextSig,
      },
    );

    final text = response.data is String ? response.data as String : '';
    final match = RegExp(r'ptuiCB\((.*?)\)', dotAll: true).firstMatch(text);
    if (match == null) {
      throw const PlatformAuthException('QQ 扫码状态解析失败');
    }
    final args = RegExp(r"'((?:\\.|[^'])*)'")
        .allMatches(match.group(1)!)
        .map((item) => item.group(1) ?? '')
        .toList();
    final code = args.isNotEmpty ? int.tryParse(args.first) ?? -1 : -1;
    final callbackUrl = args.length > 2 ? args[2] : '';

    if (code == 66 || code == 408) {
      return PlatformQrPoll(PlatformQrStatus.pending, session: updated);
    }
    if (code == 67 || code == 404) {
      return PlatformQrPoll(PlatformQrStatus.confirmed, session: updated);
    }
    if (code == 65 || code == 402) {
      return PlatformQrPoll(PlatformQrStatus.expired, session: updated);
    }
    if (code == 68 || code == 403) {
      return PlatformQrPoll(PlatformQrStatus.refused, session: updated);
    }
    if (code != 0 && code != 405) {
      return PlatformQrPoll(PlatformQrStatus.pending, session: updated);
    }

    return _completeLogin(
      session: updated,
      ptqrCookies: response.cookies,
      callbackUrl: callbackUrl,
    );
  }

  Future<PlatformQrPoll> _completeLogin({
    required PlatformQrLogin session,
    required CookieJar ptqrCookies,
    required String callbackUrl,
  }) async {
    final checkSigUrl = callbackUrl.replaceAll('&amp;', '&');
    if (!checkSigUrl.startsWith('http')) {
      throw const PlatformAuthException('QQ 扫码回调地址缺失');
    }

    var checkSig = await _raw(
      checkSigUrl,
      headers: const {
        'User-Agent': _qqMusicUa,
        'Referer': _qrReferer,
        'Accept': '*/*',
      },
      // 参考 qq-music-api：携带扫码阶段的 Cookie 才能稳定拿到 p_skey。
      cookies: ptqrCookies,
      followRedirects: false,
    );
    var pSkey = checkSig.cookies['p_skey'] ?? '';
    appLogger.d(
      'QQ check_sig：status=${checkSig.status}，'
      'pSkey=${pSkey.isNotEmpty}，'
      'location=${(checkSig.header('location') ?? '').isNotEmpty}',
    );
    var currentCheckUrl = checkSigUrl;
    for (var hop = 0; pSkey.isEmpty && hop < 2; hop++) {
      final location = checkSig.header('location');
      if (location == null || location.isEmpty) {
        break;
      }
      final nextUrl = Uri.parse(currentCheckUrl).resolve(location).toString();
      checkSig = await _raw(
        nextUrl,
        headers: const {
          'User-Agent': _qqMusicUa,
          'Referer': _qrReferer,
          'Accept': '*/*',
        },
        cookies: checkSig.cookies,
        followRedirects: false,
      );
      currentCheckUrl = nextUrl;
      pSkey = checkSig.cookies['p_skey'] ?? '';
    }

    if (pSkey.isEmpty) {
      final uri = Uri.tryParse(checkSigUrl);
      final uin = uri?.queryParameters['uin'];
      final sigx = uri?.queryParameters['ptsigx'];
      if (uin != null && sigx != null) {
        final fallback = await _raw(
          'https://ssl.ptlogin2.graph.qq.com/check_sig',
          query: {
            'uin': uin,
            'pttype': '1',
            'service': 'ptqrlogin',
            'nodirect': '0',
            'ptsigx': sigx,
            's_url': 'https://graph.qq.com/oauth2.0/login_jump',
            'ptlang': '2052',
            'ptredirect': '100',
            'aid': '716027609',
            'daid': '383',
            'j_later': '0',
            'low_login_hour': '0',
            'regmaster': '0',
            'pt_login_type': '3',
            'pt_aid': '0',
            'pt_aaid': '16',
            'pt_light': '0',
            'pt_3rd_aid': '100497308',
          },
          headers: const {
            'User-Agent': _qqMusicUa,
            'Referer': _qrReferer,
            'Accept': '*/*',
          },
          cookies: const {},
          followRedirects: false,
        );
        final fallbackKey = fallback.cookies['p_skey'] ?? '';
        if (fallbackKey.isNotEmpty) {
          checkSig = fallback;
          pSkey = fallbackKey;
        }
      }
    }
    appLogger.d('QQ check_sig 最终 pSkey=${pSkey.isNotEmpty}');

    final sessionCookies = <String, String>{
      ...ptqrCookies,
      ...checkSig.cookies,
    };
    var oauthCode = '';

    if (pSkey.isEmpty) {
      try {
        final jump = await _raw(
          'https://graph.qq.com/oauth2.0/login_jump',
          headers: const {
            'User-Agent': _qqMusicUa,
            'Referer': 'https://graph.qq.com/',
          },
          cookies: sessionCookies,
          followRedirects: false,
        );
        mergeCookieJar(sessionCookies, jump.cookies);
        oauthCode = _codeFromLocation(jump.header('location') ?? '') ?? '';
      } catch (_) {
        // 继续尝试用 superkey / skey 走授权。
      }
      if (pSkey.isEmpty) {
        pSkey =
            sessionCookies['superkey'] ??
            sessionCookies['supertoken'] ??
            sessionCookies['skey'] ??
            '';
      }
    }

    if (pSkey.isEmpty && oauthCode.isEmpty) {
      throw const PlatformAuthException('QQ 登录 p_skey 获取失败');
    }

    if (oauthCode.isEmpty) {
      final candidates = <String>{
        pSkey,
        sessionCookies['superkey'] ?? '',
        sessionCookies['supertoken'] ?? '',
        sessionCookies['skey'] ?? '',
        sessionCookies['p_skey'] ?? '',
      }.where((value) => value.isNotEmpty).toList();

      for (var index = 0; index < candidates.length; index++) {
        final candidate = candidates[index];
        final fields = <String, String>{
          'response_type': 'code',
          'client_id': '100497308',
          'redirect_uri': 'https://y.qq.com/portal/wx_redirect.html?login_type=1&surl=https://y.qq.com/',
          'scope': 'get_user_info,get_app_friends',
          'state': 'state',
          'switch': '',
          'from_ptlogin': '1',
          'src': '1',
          'update_auth': '1',
          'openapi': '1010_1030',
          'g_tk': '${_hash33(candidate, 5381)}',
          'auth_time': '${DateTime.now().millisecondsSinceEpoch}',
          'ui': _randomUuid(),
        };
        final requestCookies = {...sessionCookies, 'p_skey': candidate};

        Future<String?> attemptAuthorize(
          Object body,
          String? contentType,
        ) async {
          final authorize = await _raw(
            'https://graph.qq.com/oauth2.0/authorize',
            method: 'POST',
            body: body,
            contentType: contentType,
            headers: const {
              'User-Agent': _qqMusicUa,
              'Referer': 'https://graph.qq.com/',
              'Accept': '*/*',
            },
            cookies: requestCookies,
            followRedirects: false,
          );
          appLogger.d(
            'QQ authorize #$index：status=${authorize.status}，'
            'location=${(authorize.header('location') ?? '').isNotEmpty}',
          );
          mergeCookieJar(sessionCookies, authorize.cookies);
          var location = authorize.header('location') ?? '';
          var code = _codeFromLocation(location);
          if (code == null && location.isNotEmpty) {
            final follow = await _raw(
              Uri.parse('https://graph.qq.com').resolve(location).toString(),
              headers: const {
                'User-Agent': _qqMusicUa,
                'Referer': 'https://graph.qq.com/',
                'Accept': '*/*',
              },
              cookies: sessionCookies,
              followRedirects: false,
            );
            mergeCookieJar(sessionCookies, follow.cookies);
            location = follow.header('location') ?? '';
            code = _codeFromLocation(location);
          }
          return code;
        }

        // 参考 qq-music-api 使用 multipart；失败再退回表单编码。
        var code = await attemptAuthorize(FormData.fromMap(fields), null);
        code ??= await attemptAuthorize(
          Uri(queryParameters: fields).query,
          Headers.formUrlEncodedContentType,
        );

        if (code != null) {
          oauthCode = code;
          pSkey = candidate;
          break;
        }
      }
    }

    if (oauthCode.isEmpty) {
      throw const PlatformAuthException('QQ 授权失败：未获取到 OAuth code');
    }

    final gTk = _hash33(
      pSkey.isNotEmpty
          ? pSkey
          : (sessionCookies['superkey'] ?? sessionCookies['supertoken'] ?? ''),
      5381,
    );
    final loginResponse = await _raw(
      _musicu,
      method: 'POST',
      body: jsonEncode({
        'comm': {'g_tk': gTk, 'platform': 'yqq', 'ct': 24, 'cv': 0},
        'req': {
          'module': 'QQConnectLogin.LoginServer',
          'method': 'QQLogin',
          'param': {'code': oauthCode},
        },
      }),
      contentType: Headers.jsonContentType,
      headers: const {
        'User-Agent': _qqMusicUa,
        'Referer': 'https://y.qq.com/',
        'Accept': 'application/json',
      },
      cookies: sessionCookies,
      followRedirects: false,
    );

    final loginBody = loginResponse.json;
    final req = loginBody['req'] ?? loginBody['req_0'];
    if (req is! Map<String, dynamic>) {
      throw const PlatformAuthException('QQ 登录响应解析失败');
    }
    final loginCode = (req['code'] as num?)?.toInt() ?? -1;
    if (loginCode != 0) {
      throw PlatformAuthException('QQ 登录失败（$loginCode）');
    }
    final rawLogin = req['data'] is Map<String, dynamic>
        ? req['data'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final loginCookies = mergeCookieJar({
      ...sessionCookies,
    }, loginResponse.cookies);
    final bodyUin =
        rawLogin['str_musicid']?.toString() ??
        rawLogin['musicid']?.toString() ??
        '';
    final uin = _normalizeUin(
      bodyUin.isNotEmpty
          ? bodyUin
          : (loginCookies['uin'] ?? loginCookies['qqmusic_uin']),
    );
    final musicKey =
        loginCookies['qm_keyst'] ??
        loginCookies['qqmusic_key'] ??
        rawLogin['musickey']?.toString() ??
        '';
    if (uin.isEmpty || musicKey.isEmpty) {
      throw const PlatformAuthException('QQ 登录成功但未返回 uin / qm_keyst');
    }

    final cookies = <String, String>{
      ...loginCookies,
      'uin': uin,
      'qqmusic_uin': uin,
      'qm_keyst': musicKey,
      'qqmusic_key': musicKey,
    };
    final account = PlatformAccount(
      platform: platform,
      uid: uin,
      displayName: '',
      cookies: cookies,
      credential: _credentialFrom(rawLogin),
      updatedAt: DateTime.now(),
    );

    PlatformProfile profile;
    try {
      profile = await fetchProfile(account);
    } catch (error, stackTrace) {
      appLogger.e('QQ 登录后获取用户资料失败', error: error, stackTrace: stackTrace);
      profile = PlatformProfile(
        uid: uin,
        displayName:
            rawLogin['nick']?.toString() ??
            rawLogin['nickname']?.toString() ??
            'QQ音乐用户 $uin',
        avatarUrl:
            rawLogin['logo']?.toString() ??
            rawLogin['headpic']?.toString() ??
            rawLogin['avatar']?.toString(),
      );
    }

    return PlatformQrPoll(
      PlatformQrStatus.success,
      session: session.copyWith(cookies: loginCookies),
      account: account.copyWith(
        uid: profile.uid,
        displayName: profile.displayName,
        avatarUrl: profile.avatarUrl,
        vipLabel: profile.vipLabel,
        lastCheckedAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<PlatformProfile> fetchProfile(PlatformAccount account) async {
    final uin = _normalizeUin(
      account.cookies['uin'] ??
          account.cookies['qqmusic_uin'] ??
          account.credential['str_musicid'] ??
          account.credential['musicid'],
    );
    final musicKey = _musicKey(account);
    if (uin.isEmpty || musicKey.isEmpty) {
      throw const PlatformAuthException(
        'QQ 音乐账号缺少 uin / qm_keyst，请重新扫码登录',
        sessionExpired: true,
      );
    }
    final musicId = _numericUin(uin);

    PlatformProfile? primary;
    Object? primaryError;
    try {
      primary = await _fetchMusicuProfile(account, uin, musicKey, musicId);
      if (!_isFallbackName(primary.displayName)) {
        return primary;
      }
    } catch (error, stackTrace) {
      primaryError = error;
      appLogger.w('QQ 用户信息接口失败，尝试网页资料', error: error, stackTrace: stackTrace);
    }

    final webProfile = await _fetchWebProfile(account, uin, musicId);
    if (webProfile != null) {
      return webProfile;
    }
    if (primary != null) {
      return primary;
    }
    if (primaryError != null) {
      throw primaryError;
    }
    throw const PlatformAuthException('QQ 音乐用户信息获取失败');
  }

  Future<PlatformProfile> _fetchMusicuProfile(
    PlatformAccount account,
    String uin,
    String musicKey,
    int musicId,
  ) async {
    final payload = jsonEncode({
      'comm': {'uin': musicId, 'format': 'json', 'ct': 24, 'cv': 0},
      'req_0': {
        'module': 'music.UserInfo.userInfoServer',
        'method': 'GetLoginUserInfo',
        'param': <String, Object?>{},
      },
    });
    final response = await _dio.post<String>(
      _musicu,
      data: payload,
      options: Options(
        contentType: Headers.jsonContentType,
        headers: {
          'User-Agent': _desktopUa,
          'Referer': 'https://y.qq.com/',
          'Cookie':
              'uin=$uin; qqmusic_uin=$uin; '
              'qm_keyst=$musicKey; qqmusic_key=$musicKey',
        },
        responseType: ResponseType.plain,
      ),
    );
    final body = decodeJsonMap(response);
    final req = body['req_0'];
    if (req is! Map<String, dynamic>) {
      throw const PlatformAuthException('QQ 音乐用户信息响应异常');
    }
    final code = (req['code'] as num?)?.toInt() ?? -1;
    appLogger.d('QQ GetLoginUserInfo：code=$code');
    if (code == 1000 || code == 104401 || code == 104400) {
      throw const PlatformAuthException('QQ 音乐登录凭证已失效', sessionExpired: true);
    }
    if (code != 0) {
      throw PlatformAuthException(
        req['message']?.toString() ?? 'QQ 音乐用户信息失败（$code）',
      );
    }

    final data = req['data'] is Map<String, dynamic>
        ? req['data'] as Map<String, dynamic>
        : const <String, dynamic>{};
    final vipRaw = data['vip'] ?? data['VipFlag'] ?? data['vip_flag'];
    final vip = vipRaw is num ? vipRaw.toInt() : int.tryParse('$vipRaw') ?? 0;
    return PlatformProfile(
      uid: uin,
      displayName:
          data['nick']?.toString() ??
          data['nickname']?.toString() ??
          data['NickName']?.toString() ??
          'QQ音乐用户 $uin',
      avatarUrl:
          data['logo']?.toString() ??
          data['headpic']?.toString() ??
          data['avatar']?.toString() ??
          data['AvatarUrl']?.toString() ??
          data['HeadUrl']?.toString(),
      vipLabel: vip > 0 ? 'QQ音乐 VIP' : null,
    );
  }

  Future<PlatformProfile?> _fetchWebProfile(
    PlatformAccount account,
    String uin,
    int musicId,
  ) async {
    final cookie = serializeCookie({
      ...account.cookies,
      'uin': uin,
      'qqmusic_uin': uin,
    });
    for (final host in const ['https://c.y.qq.com', 'https://c6.y.qq.com']) {
      try {
        final response = await _dio.get<String>(
          '$host/rsc/fcgi-bin/fcg_get_profile_homepage.fcg',
          queryParameters: {
            '_': '${DateTime.now().millisecondsSinceEpoch}',
            'cv': 4747474,
            'ct': 24,
            'format': 'json',
            'inCharset': 'utf-8',
            'outCharset': 'utf-8',
            'notice': 0,
            'platform': 'yqq.json',
            'needNewCode': 0,
            'uin': musicId,
            'g_tk_new_20200303': 0,
            'g_tk': 0,
            'cid': 205360838,
            'userid': musicId,
            'reqfrom': 1,
          },
          options: Options(
            headers: {
              'User-Agent': _desktopUa,
              'Referer': 'https://y.qq.com/portal/profile.html?uin=$uin',
              'Cookie': cookie,
            },
            responseType: ResponseType.plain,
          ),
        );
        final body = decodeJsonMap(response);
        final data = body['data'];
        if (data is! Map<String, dynamic>) {
          continue;
        }
        final creator = data['creator'];
        if (creator is! Map<String, dynamic>) {
          continue;
        }
        final nick =
            creator['nick']?.toString() ?? creator['name']?.toString() ?? '';
        if (nick.isEmpty) {
          continue;
        }
        final vipRaw =
            creator['vip'] ?? creator['vipType'] ?? creator['vip_type'];
        final vip = vipRaw is num
            ? vipRaw.toInt()
            : int.tryParse('$vipRaw') ?? 0;
        appLogger.d('QQ 网页资料获取成功：$host');
        return PlatformProfile(
          uid: uin,
          displayName: nick,
          avatarUrl:
              creator['headurl']?.toString() ??
              creator['headpic']?.toString() ??
              creator['avatar']?.toString(),
          vipLabel: vip > 0 ? 'QQ音乐 VIP' : null,
        );
      } catch (error, stackTrace) {
        appLogger.w('QQ 网页资料获取失败（$host）', error: error, stackTrace: stackTrace);
      }
    }
    return null;
  }

  static bool _isFallbackName(String name) {
    return name.startsWith('QQ音乐用户 ');
  }

  static String _normalizeUin(String? value) {
    final uin = value?.trim() ?? '';
    if (uin.isEmpty) {
      return '';
    }
    return uin.startsWith('o') || uin.startsWith('O') ? uin.substring(1) : uin;
  }

  /// musickey 临近过期时自动续期；校验失败时再强制尝试一次。
  @override
  Future<PlatformAccount> refreshSession(PlatformAccount account) async {
    var current = account;
    if (_needsRefresh(current)) {
      final refreshed = await _refreshToken(current);
      if (refreshed != null) {
        current = refreshed;
      }
    }
    try {
      return await super.refreshSession(current);
    } on PlatformAuthException catch (error) {
      if (!error.sessionExpired) {
        rethrow;
      }
      final refreshed = await _refreshToken(current, force: true);
      if (refreshed == null) {
        rethrow;
      }
      return super.refreshSession(refreshed);
    }
  }

  bool _needsRefresh(PlatformAccount account) {
    if (!_canRefresh(account)) {
      return false;
    }
    final created = int.tryParse(
      _cookieOrCredential(
        account,
        'psrf_musickey_createtime',
        'musickey_create_time',
      ),
    );
    final expiresIn = int.tryParse(
      _cookieOrCredential(account, 'psrf_musickey_expiresIn', 'key_expires_in'),
    );
    if (created == null || expiresIn == null || expiresIn <= 0) {
      return false;
    }
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= created + expiresIn - 3600;
  }

  bool _canRefresh(PlatformAccount account) {
    return _musicId(account) > 0 &&
        _musicKey(account).isNotEmpty &&
        _cookieOrCredential(account, 'psrf_qqopenid', 'openid').isNotEmpty &&
        _cookieOrCredential(
          account,
          'psrf_qqaccess_token',
          'access_token',
        ).isNotEmpty &&
        _cookieOrCredential(
          account,
          'psrf_qqrefresh_token',
          'refresh_token',
        ).isNotEmpty;
  }

  Future<PlatformAccount?> _refreshToken(
    PlatformAccount account, {
    bool force = false,
  }) async {
    if (!_canRefresh(account)) {
      return null;
    }
    final now = DateTime.now();
    final last = _lastRefreshAt;
    if (!force &&
        last != null &&
        now.difference(last) < const Duration(hours: 1)) {
      return null;
    }

    final musicId = _musicId(account);
    final openid = _cookieOrCredential(account, 'psrf_qqopenid', 'openid');
    final accessToken = _cookieOrCredential(
      account,
      'psrf_qqaccess_token',
      'access_token',
    );
    final refreshToken = _cookieOrCredential(
      account,
      'psrf_qqrefresh_token',
      'refresh_token',
    );
    final musicKey = _musicKey(account);
    final refreshKey = _cookieOrCredential(
      account,
      'psrf_qqrefresh_key',
      'refresh_key',
    );
    final expiredAt =
        int.tryParse(
          _cookieOrCredential(
            account,
            'psrf_access_token_expiresAt',
            'expired_at',
          ),
        ) ??
        0;
    final loginType = int.tryParse(account.credential['login_type'] ?? '') ?? 0;
    // Web 扫码登录默认使用 tmeLoginType=2 续期。
    final refreshLoginType = loginType == 0 ? 2 : loginType;
    final strMusicId = account.credential['str_musicid'] ?? '$musicId';
    final unionId = _cookieOrCredential(account, 'psrf_qqunionid', 'unionid');

    final params = <String, Object?>{
      'openid': openid,
      'refresh_token': refreshToken,
      'loginMode': 2,
    };
    if (loginType == 1) {
      params.addAll({
        'str_musicid': strMusicId,
        'musickey': musicKey,
        'unionid': unionId,
        'refresh_key': refreshKey,
      });
    } else if (loginType == 2) {
      params.addAll({
        'access_token': accessToken,
        'expired_in': expiredAt,
        'musicid': musicId,
        'musickey': musicKey,
        'refresh_key': refreshKey,
      });
    } else {
      params.addAll({
        'access_token': accessToken,
        'expired_in': expiredAt,
        'str_musicid': strMusicId,
        'musicid': musicId,
        'musickey': musicKey,
        'unionid': unionId,
        'refresh_key': refreshKey,
      });
    }

    final gTk = _hash33(musicKey, 5381);
    final payload = jsonEncode({
      'comm': {
        'ct': 24,
        'cv': 4747474,
        'platform': 'yqq.json',
        'chid': '0',
        'uin': musicId,
        'g_tk': gTk,
        'g_tk_new_20200303': gTk,
        'format': 'json',
        'inCharset': 'utf-8',
        'outCharset': 'utf-8',
        'notice': 0,
        'need_new_code': 1,
        'tmeLoginType': refreshLoginType,
      },
      'req_0': {
        'module': 'music.login.LoginServer',
        'method': 'Login',
        'param': params,
      },
    });

    try {
      final response = await _dio.post<String>(
        _musicu,
        data: payload,
        options: Options(
          contentType: Headers.jsonContentType,
          headers: {
            'User-Agent': _desktopUa,
            'Referer': 'https://y.qq.com/',
            'Cookie': 'uin=$musicId; qm_keyst=$musicKey',
          },
          responseType: ResponseType.plain,
        ),
      );
      final body = decodeJsonMap(response);
      final req = body['req_0'];
      if (req is! Map<String, dynamic> || (req['code'] as num?)?.toInt() != 0) {
        return null;
      }
      final data = req['data'] is Map<String, dynamic>
          ? req['data'] as Map<String, dynamic>
          : const <String, dynamic>{};

      final newMusicKey =
          _pickString(data, ['musickey', 'musicKey', 'MusicKey']) ?? musicKey;
      final newMusicId =
          _pickPositiveInt(data, ['musicid', 'musicId', 'MusicId']) ?? musicId;
      final newOpenid = _pickString(data, ['openid', 'openId']) ?? openid;
      final newAccess =
          _pickString(data, ['access_token', 'accessToken']) ?? accessToken;
      final newRefresh =
          _pickString(data, ['refresh_token', 'refreshToken']) ?? refreshToken;
      final newUnionId = _pickString(data, ['unionid']) ?? unionId;
      final newRefreshKey =
          _pickString(data, ['refresh_key', 'refreshKey']) ?? refreshKey;
      final newExpiredAt =
          _pickPositiveInt(data, ['expired_at', 'expiredAt']) ?? expiredAt;
      final newCreatedAt =
          _pickPositiveInt(data, [
            'musickey_create_time',
            'musickeyCreateTime',
          ]) ??
          now.millisecondsSinceEpoch ~/ 1000;
      final newExpiresIn =
          _pickPositiveInt(data, ['key_expires_in', 'keyExpiresIn']) ?? 0;
      final newLoginType =
          _pickInt(data, ['login_type', 'loginType', 'tmeLoginType']) ??
          loginType;
      final newStrMusicId =
          _pickString(data, ['str_musicid', 'strMusicid', 'strMusicId']) ??
          '$newMusicId';

      final cookies = <String, String>{
        ...account.cookies,
        'uin': '$newMusicId',
        'qqmusic_uin': '$newMusicId',
        'qm_keyst': newMusicKey,
        'qqmusic_key': newMusicKey,
        if (newOpenid.isNotEmpty) 'psrf_qqopenid': newOpenid,
        if (newAccess.isNotEmpty) 'psrf_qqaccess_token': newAccess,
        if (newRefresh.isNotEmpty) 'psrf_qqrefresh_token': newRefresh,
        if (newUnionId.isNotEmpty) 'psrf_qqunionid': newUnionId,
        if (newRefreshKey.isNotEmpty) 'psrf_qqrefresh_key': newRefreshKey,
        if (newExpiredAt > 0) 'psrf_access_token_expiresAt': '$newExpiredAt',
        'psrf_musickey_createtime': '$newCreatedAt',
        if (newExpiresIn > 0) 'psrf_musickey_expiresIn': '$newExpiresIn',
      };
      final credential = <String, String>{
        ...account.credential,
        'musicid': '$newMusicId',
        'str_musicid': newStrMusicId,
        'musickey': newMusicKey,
        'openid': newOpenid,
        'access_token': newAccess,
        'refresh_token': newRefresh,
        'unionid': newUnionId,
        'refresh_key': newRefreshKey,
        'expired_at': '$newExpiredAt',
        'musickey_create_time': '$newCreatedAt',
        if (newExpiresIn > 0) 'key_expires_in': '$newExpiresIn',
        'login_type': '$newLoginType',
      };

      _lastRefreshAt = now;
      return account.copyWith(cookies: cookies, credential: credential);
    } catch (error, stackTrace) {
      appLogger.e('QQ 音乐 token 自动续期失败', error: error, stackTrace: stackTrace);
      return null;
    }
  }

  int _musicId(PlatformAccount account) {
    final raw =
        account.cookies['uin'] ??
        account.credential['str_musicid'] ??
        account.credential['musicid'] ??
        '';
    return _numericUin(raw);
  }

  String _musicKey(PlatformAccount account) {
    return account.cookies['qm_keyst'] ??
        account.cookies['qqmusic_key'] ??
        account.credential['musickey'] ??
        '';
  }

  String _cookieOrCredential(
    PlatformAccount account,
    String cookieKey,
    String credentialKey,
  ) {
    final value = account.cookies[cookieKey];
    if (value != null && value.isNotEmpty) {
      return value;
    }
    return account.credential[credentialKey] ?? '';
  }

  static String? _pickString(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value != null && '$value'.isNotEmpty) {
        return '$value';
      }
    }
    return null;
  }

  static int? _pickInt(Map<String, dynamic> data, List<String> keys) {
    for (final key in keys) {
      final value = data[key];
      if (value == null) {
        continue;
      }
      final parsed = value is num ? value.toInt() : int.tryParse('$value');
      if (parsed != null) {
        return parsed;
      }
    }
    return null;
  }

  static int? _pickPositiveInt(Map<String, dynamic> data, List<String> keys) {
    final value = _pickInt(data, keys);
    return value != null && value > 0 ? value : null;
  }

  static int _numericUin(String uin) {
    return int.tryParse(uin.replaceFirst(RegExp('^o'), '')) ?? 0;
  }

  static String? _codeFromLocation(String location) {
    if (location.isEmpty) {
      return null;
    }
    try {
      return Uri.parse(location).queryParameters['code'];
    } on FormatException {
      return null;
    }
  }

  static int _hash33(String value, [int initial = 0]) {
    var hash = initial;
    for (final code in value.codeUnits) {
      hash = (hash << 5) + hash + code;
      hash &= 0xffffffff;
      if (hash >= 0x80000000) {
        hash -= 0x100000000;
      }
    }
    return hash & 0x7fffffff;
  }

  static String _randomUuid() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-'
        '${hex.substring(20)}';
  }

  Map<String, String> _credentialFrom(Map<String, dynamic> raw) {
    String? pick(List<String> keys) {
      for (final key in keys) {
        final value = raw[key];
        if (value != null) {
          return '$value';
        }
      }
      return null;
    }

    final credential = <String, String>{};
    void put(String key, String? value) {
      if (value != null && value.isNotEmpty) {
        credential[key] = value;
      }
    }

    put('musicid', pick(['musicid', 'musicId', 'MusicId']));
    put('musickey', pick(['musickey', 'musicKey', 'MusicKey']));
    put('openid', pick(['openid', 'openId']));
    put('refresh_token', pick(['refresh_token', 'refreshToken']));
    put('access_token', pick(['access_token', 'accessToken']));
    put('expired_at', pick(['expired_at', 'expiredAt']));
    put('unionid', pick(['unionid']));
    put('str_musicid', pick(['str_musicid', 'strMusicid', 'strMusicId']));
    put('refresh_key', pick(['refresh_key', 'refreshKey']));
    put(
      'musickey_create_time',
      pick(['musickey_create_time', 'musickeyCreateTime']),
    );
    put('key_expires_in', pick(['key_expires_in', 'keyExpiresIn']));
    put('login_type', pick(['login_type', 'loginType', 'tmeLoginType']));
    put('encrypt_uin', pick(['encrypt_uin', 'encryptUin']));
    return credential;
  }
}

final qqAuthClientProvider = Provider<QqAuthClient>(
  (ref) => QqAuthClient(ref.watch(dioProvider)),
);
