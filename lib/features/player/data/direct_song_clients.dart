import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/melo_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../accounts/data/account_http.dart';
import '../../accounts/data/kugou_auth_client.dart';
import '../../accounts/data/kugou_crypto.dart';
import '../../accounts/data/netease_auth_client.dart';
import '../../accounts/data/platform_account.dart';
import '../../search/data/search_platform.dart';
import 'playback_source.dart';

/// 播放直链来源：客户端携带本机登录的平台账号直连官方接口。
abstract interface class DirectSongClient {
  Future<PlaybackSource> resolve({
    PlatformAccount? account,
    required String id,
    required SongQualityParam quality,
    required Map<String, dynamic> extras,
  });
}

/// 网易云：`/api/song/enhance/player/url/v1`，复用扫码登录的设备信息与 Cookie。
class NeteaseDirectSongClient implements DirectSongClient {
  NeteaseDirectSongClient(this._auth);

  final NeteaseAuthClient _auth;

  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

  @override
  Future<PlaybackSource> resolve({
    PlatformAccount? account,
    required String id,
    required SongQualityParam quality,
    required Map<String, dynamic> extras,
  }) async {
    if (account == null) {
      throw const MeloException(
        'PLATFORM_ACCOUNT_REQUIRED',
        '请先在账号页登录网易云账号',
      );
    }

    final response = await _auth.eapiPost(
      '/api/song/enhance/player/url/v1',
      {
        'ids': '[$id]',
        'level': quality.param,
        'encodeType': 'flac',
      },
      account.cookies,
    );
    final body = decodeJsonMap(response);
    final code = (body['code'] as num?)?.toInt();
    if (code == 301 || code == 401) {
      throw const MeloException(
        'PLATFORM_SESSION_EXPIRED',
        '网易云登录状态已失效，请重新登录',
      );
    }

    final data = body['data'];
    if (data is List && data.isNotEmpty && data.first is Map) {
      final item = Map<String, dynamic>.from(data.first as Map);
      final rawUrl = item['url']?.toString() ?? '';
      if (rawUrl.isEmpty) {
        throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
      }
      // 非会员账号可能只拿到试听片段，不把试听地址当作完整音频。
      if (item['freeTrialInfo'] is Map) {
        throw const MeloException(
          'NO_PLAYABLE_URL',
          '该歌曲需要平台会员，当前账号无法获取完整音频',
        );
      }

      final url = rawUrl.replaceFirst('http://', 'https://');
      final type = item['type']?.toString() ?? '';
      return PlaybackSource(
        url: url,
        quality: quality.param,
        format: type.isEmpty ? _inferFormat(url, quality.format) : type,
        bitrate: (item['br'] as num?)?.toInt(),
        size: (item['size'] as num?)?.toInt(),
        headers: const {
          'User-Agent': _userAgent,
          'Referer': 'https://music.163.com/',
        },
      );
    }

    throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
  }

  static String _inferFormat(String rawUrl, String fallback) {
    final path = Uri.tryParse(rawUrl)?.path ?? '';
    final extension = path.split('.').last.toLowerCase();
    return const {'mp3', 'flac', 'm4a', 'aac', 'ogg', 'wav'}.contains(extension)
        ? extension
        : fallback;
  }
}

/// QQ 音乐：`musics.fcg` 的 vkey 接口，需要 uin / qm_keyst 与 zzc sign。
class QqDirectSongClient implements DirectSongClient {
  QqDirectSongClient(this._dio);

  final Dio _dio;

  static const _musicsUrl = 'https://u.y.qq.com/cgi-bin/musics.fcg';
  static const _streamDomain = 'https://isure.stream.qqmusic.qq.com/';
  static const _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36 Edg/131.0.0.0';

  @override
  Future<PlaybackSource> resolve({
    PlatformAccount? account,
    required String id,
    required SongQualityParam quality,
    required Map<String, dynamic> extras,
  }) async {
    if (account == null) {
      throw const MeloException(
        'PLATFORM_ACCOUNT_REQUIRED',
        '请先在账号页登录QQ 音乐账号',
      );
    }
    final uin = _normalizeUin(
      account.cookies['uin'] ??
          account.cookies['qqmusic_uin'] ??
          account.credential['str_musicid'] ??
          account.credential['musicid'] ??
          account.uid,
    );
    final musicKey =
        account.cookies['qm_keyst'] ??
        account.cookies['qqmusic_key'] ??
        account.credential['musickey'] ??
        '';
    if (uin.isEmpty || musicKey.isEmpty) {
      throw const MeloException(
        'PLATFORM_SESSION_EXPIRED',
        'QQ 音乐账号缺少 uin / qm_keyst，请重新扫码登录',
      );
    }

    final mediaMid = extras['mediaMid']?.toString().trim() ?? '';
    final songType =
        (extras['songType'] as num?)?.toInt() ??
        int.tryParse('${extras['songType']}') ??
        0;
    final filename = mediaMid.isNotEmpty
        ? '${quality.param}$mediaMid.${quality.format}'
        : '${quality.param}$id$id.${quality.format}';

    final payload = jsonEncode({
      'comm': {'uin': uin, 'format': 'json', 'ct': 24, 'cv': 0},
      'req_1': {
        'module': 'vkey.GetVkeyServer',
        'method': 'CgiGetVkey',
        'param': {
          'filename': [filename],
          'guid': _randomGuid(),
          'songmid': [id],
          'songtype': [songType],
          'uin': uin,
          'loginflag': 1,
          'platform': '20',
        },
      },
      'loginUin': uin,
    });
    final sign = _zzcSign(utf8.encode(payload));

    final response = await _dio.post<String>(
      '$_musicsUrl?_=${DateTime.now().millisecondsSinceEpoch}&sign=$sign',
      data: payload,
      options: Options(
        contentType: Headers.jsonContentType,
        headers: {
          'Accept': 'application/json',
          'User-Agent': _userAgent,
          'Referer': 'https://y.qq.com/',
          'Cookie': 'uin=$uin; qm_keyst=$musicKey',
        },
        responseType: ResponseType.plain,
      ),
    );

    final body = decodeJsonMap(response);
    final req = body['req_1'];
    if (req is! Map) {
      throw const MeloException('UPSTREAM_ERROR', 'QQ 音乐直链响应异常');
    }
    final code = (req['code'] as num?)?.toInt() ?? -1;
    if (code == 1000 || code == 104401 || code == 104400) {
      throw const MeloException(
        'PLATFORM_SESSION_EXPIRED',
        'QQ 音乐登录凭证已失效，请重新登录',
      );
    }
    if (code != 0) {
      throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
    }

    final data = req['data'];
    final midurlinfo = data is Map ? data['midurlinfo'] : null;
    if (midurlinfo is! List || midurlinfo.isEmpty || midurlinfo.first is! Map) {
      throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
    }
    final purl = (midurlinfo.first as Map)['purl']?.toString() ?? '';
    if (purl.isEmpty) {
      throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
    }

    final match = RegExp(r'\.([a-z0-9]{1,5})(?:\?|$)')
        .firstMatch(purl.toLowerCase());
    return PlaybackSource(
      url: '$_streamDomain${purl.startsWith('/') ? purl.substring(1) : purl}',
      quality: quality.param,
      format: match?.group(1) ?? quality.format,
      headers: const {'User-Agent': _userAgent, 'Referer': 'https://y.qq.com/'},
    );
  }

  static String _normalizeUin(String? value) {
    final uin = value?.trim() ?? '';
    if (uin.isEmpty) {
      return '';
    }
    return uin.startsWith('o') || uin.startsWith('O') ? uin.substring(1) : uin;
  }

  static String _randomGuid() {
    final random = Random.secure();
    final buffer = StringBuffer('1');
    for (var index = 0; index < 9; index++) {
      buffer.write(random.nextInt(10));
    }
    return buffer.toString();
  }

  static const _part1Indexes = [23, 14, 6, 36, 16, 7, 19];
  static const _part2Indexes = [16, 1, 32, 12, 19, 27, 8, 5];
  static const _scramble = [
    89,
    39,
    179,
    150,
    218,
    82,
    58,
    252,
    177,
    52,
    186,
    123,
    120,
    64,
    242,
    133,
    143,
    161,
    121,
    179,
  ];

  /// 与 QQ 音乐客户端的 zzc 签名规则保持一致。
  static String _zzcSign(List<int> payload) {
    final hash = sha1.convert(payload).toString().toUpperCase();
    final part1 = [for (final index in _part1Indexes) hash[index]].join();
    final part2 = [for (final index in _part2Indexes) hash[index]].join();
    final part3 = List<int>.generate(20, (index) {
      final value = int.parse(
        hash.substring(index * 2, index * 2 + 2),
        radix: 16,
      );
      return _scramble[index] ^ value;
    });
    final encoded = base64.encode(part3).replaceAll(RegExp(r'[\\/+=]'), '');
    return 'zzc$part1$encoded$part2'.toLowerCase();
  }
}

/// 酷狗：`/v5/url`，复用账号登录时的设备标识与签名。
class KugouDirectSongClient implements DirectSongClient {
  KugouDirectSongClient(this._auth);

  final KugouAuthClient _auth;

  @override
  Future<PlaybackSource> resolve({
    PlatformAccount? account,
    required String id,
    required SongQualityParam quality,
    required Map<String, dynamic> extras,
  }) async {
    if (account == null) {
      throw const MeloException(
        'PLATFORM_ACCOUNT_REQUIRED',
        '请先在账号页登录酷狗账号',
      );
    }
    final device =
        _auth.deviceForAccount(account) ?? await _auth.ensureDevice();
    final mid = device.mid;
    final userid = account.cookies['userid'] ?? '0';
    final hash = id.toLowerCase();
    final key = KugouCrypto.md5Hex(
      '${hash}57ae12eb6890223e355ccfcb74edf70d1005$mid$userid',
    );
    final cookies = {...device.toCookies(), ...account.cookies};

    final response = await _auth.request(
      baseUrl: 'https://gateway.kugou.com',
      path: '/v5/url',
      extraParams: {
        'album_id': extras['albumId']?.toString() ?? '0',
        'area_code': '1',
        'hash': hash,
        'ssa_flag': 'is_fromtrack',
        'version': '11430',
        'page_id': '151369488',
        'quality': quality.param,
        'album_audio_id': extras['albumAudioId']?.toString() ?? '0',
        'behavior': 'play',
        'pid': '2',
        'cmd': '26',
        'pidversion': '3001',
        'IsFreePart': '0',
        'ppage_id': '463467626,350369493,788954147',
        'cdnBackup': '1',
        'module': '',
        'clientver': '11430',
        'key': key,
      },
      cookies: cookies,
      headers: const {'x-router': 'trackercdn.kugou.com'},
      device: device,
    );
    final body = response.body;
    final data = _data(body);
    var url = _firstUrl(data['url']);
    if (url.isEmpty) {
      url = _firstUrl(data['backup_url']);
    }
    if (url.isEmpty) {
      url = _firstUrl(data['backupUrl']);
    }
    if (url.isEmpty) {
      if (_needsVip(body, data)) {
        throw const MeloException(
          'VIP_REQUIRED',
          '该歌曲需要酷狗会员或购买后才能播放',
        );
      }
      throw const MeloException('NO_PLAYABLE_URL', '该歌曲暂无可播放地址');
    }
    // 部分账号即使请求 IsFreePart=0 也可能拿到试听片段，不能当作完整歌曲。
    if (_isTrialUrl(url)) {
      throw const MeloException(
        'VIP_REQUIRED',
        '该歌曲需要酷狗会员或购买后才能播放',
      );
    }

    final extension = data['extName']?.toString() ?? '';
    return PlaybackSource(
      url: url,
      quality: quality.param,
      format: extension.startsWith('.')
          ? extension.substring(1)
          : (extension.isEmpty ? quality.format : extension),
      bitrate: _asInt(data['bitRate']),
      size: _asInt(data['fileSize']),
      headers: const {
        'User-Agent': KugouCrypto.userAgent,
        'Referer': 'https://www.kugou.com/',
      },
    );
  }

  static bool _needsVip(
    Map<String, dynamic> body,
    Map<String, dynamic> data,
  ) {
    final status = _asInt(body['status']);
    final failProcess = data['fail_process'];
    final failItems = failProcess is List
        ? failProcess.map((item) => '$item').toList()
        : const <String>[];
    final payType = _asInt(data['pay_type']);
    final hasPrivStatus = data.containsKey('priv_status');
    return status == 2 ||
        (hasPrivStatus && _asInt(data['priv_status']) == 0) ||
        payType > 0 ||
        failItems.any(
          (item) => item == 'pkg' || item == 'buy' || item == 'vip',
        );
  }

  static bool _isTrialUrl(String url) {
    final lower = url.toLowerCase();
    return lower.contains('/p_0_') && !lower.contains('/full/');
  }

  static Map<String, dynamic> _data(Map<String, dynamic> body) {
    final data = body['data'];
    return data is Map ? Map<String, dynamic>.from(data) : body;
  }

  static String _firstUrl(Object? value) {
    if (value is String) {
      return value;
    }
    if (value is List) {
      for (final item in value) {
        if (item is String && item.isNotEmpty) {
          return item;
        }
      }
    }
    return '';
  }

  static int _asInt(Object? value) {
    if (value is num) {
      return value.toInt();
    }
    return int.tryParse('$value') ?? 0;
  }
}

final directSongClientsProvider =
    Provider<Map<SearchPlatform, DirectSongClient>>((ref) {
      return {
        SearchPlatform.netease: NeteaseDirectSongClient(
          ref.watch(neteaseAuthClientProvider),
        ),
        SearchPlatform.qqMusic: QqDirectSongClient(ref.watch(dioProvider)),
        SearchPlatform.kugou: KugouDirectSongClient(
          ref.watch(kugouAuthClientProvider),
        ),
      };
    });
