import 'dart:convert';

import 'package:dio/dio.dart';

import 'qq_qimei.dart';

/// 匿名会话的 uid/sid。
class QqSession {
  const QqSession({required this.uid, required this.sid});

  final String uid;
  final String sid;
}

class QqSessionData {
  const QqSessionData({required this.qimei, required this.session});

  final QqQimei qimei;
  final QqSession session;
}

/// 维护 QIMEI + 匿名会话，供 `musicu.fcg` 使用。
class QqSessionClient {
  QqSessionClient(this._dio) : _device = QqDeviceProfile.random() {
    _qimeiClient = QqQimeiClient(_dio, _device);
  }

  final Dio _dio;
  final QqDeviceProfile _device;
  late final QqQimeiClient _qimeiClient;

  QqSessionData? _cached;
  DateTime? _cachedAt;

  static const _url = 'https://u.y.qq.com/cgi-bin/musicu.fcg';
  static const _userAgent = 'QQMusic 14090008(android 10)';
  static const _sessionTtl = Duration(minutes: 20);

  String get userAgent => _userAgent;

  /// 会话失效时丢弃缓存，下次请求重新 GetSession。
  void invalidate() {
    _cached = null;
    _cachedAt = null;
  }

  Future<QqSessionData?> ensure() async {
    final cached = _cached;
    final cachedAt = _cachedAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _sessionTtl) {
      return cached;
    }

    final qimei = await _qimeiClient.fetch();
    if (qimei == null) {
      return null;
    }

    try {
      final response = await _dio.post<String>(
        _url,
        data: {
          'comm': buildComm(qimei),
          'req_0': {
            'module': 'music.getSession.session',
            'method': 'GetSession',
            'param': {'uid': '', 'vkey': 0, 'caller': 0},
          },
        },
        options: Options(
          headers: {
            'User-Agent': _userAgent,
            'Content-Type': Headers.jsonContentType,
          },
          responseType: ResponseType.plain,
          receiveTimeout: const Duration(seconds: 8),
          sendTimeout: const Duration(seconds: 8),
        ),
      );

      final body = _decode(response.data);
      final request = body['req_0'];
      final data = request is Map ? request['data'] : null;
      final session = data is Map ? data['session'] : null;
      if (session is! Map) {
        return null;
      }
      final uid = '${session['uid'] ?? ''}';
      final sid = '${session['sid'] ?? ''}';
      if (uid.isEmpty || sid.isEmpty) {
        return null;
      }

      final result = QqSessionData(
        qimei: qimei,
        session: QqSession(uid: uid, sid: sid),
      );
      _cached = result;
      _cachedAt = DateTime.now();
      return result;
    } catch (_) {
      return null;
    }
  }

  Map<String, dynamic> buildComm(QqQimei qimei, {QqSession? session}) {
    return {
      'ct': 11,
      'cv': 14090008,
      'v': 14090008,
      'tmeAppID': 'qqmusic',
      'chid': '10003505',
      'QIMEI': qimei.q16,
      'QIMEI36': qimei.q36,
      'OpenUDID': _device.openUdid,
      'OpenUDID2': _device.openUdid,
      'udid': _device.openUdid,
      'aid': _device.androidId,
      'os_ver': _device.osRelease,
      'phonetype': _device.model,
      'devicelevel': '${_device.osSdk}',
      'newdevicelevel': '${_device.osSdk}',
      'rom': _device.rom,
      if (session != null) 'uid': session.uid,
      if (session != null) 'sid': session.sid,
    };
  }

  Map<String, dynamic> _decode(String? body) {
    if (body == null || body.isEmpty) {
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
