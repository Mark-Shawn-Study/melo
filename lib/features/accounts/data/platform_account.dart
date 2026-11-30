import '../../search/data/search_platform.dart';
import 'cookie_jar.dart';

enum PlatformAccountStatus {
  active('已连接'),
  expired('已失效');

  const PlatformAccountStatus(this.label);

  final String label;
}

/// 平台返回的账号资料。
class PlatformProfile {
  const PlatformProfile({
    required this.uid,
    required this.displayName,
    this.avatarUrl,
    this.vipLabel,
  });

  final String uid;
  final String displayName;
  final String? avatarUrl;
  final String? vipLabel;
}

/// 保存在本机安全存储中的平台账号。
class PlatformAccount {
  const PlatformAccount({
    required this.platform,
    required this.uid,
    required this.displayName,
    this.avatarUrl,
    this.vipLabel,
    required this.cookies,
    this.credential = const {},
    required this.updatedAt,
    this.lastCheckedAt,
    this.status = PlatformAccountStatus.active,
  });

  final SearchPlatform platform;
  final String uid;
  final String displayName;
  final String? avatarUrl;
  final String? vipLabel;

  /// 平台登录 Cookie；请求官方接口时按平台规则注入。
  final Map<String, String> cookies;

  /// 平台特有的附加凭据：QQ 的刷新凭证、酷狗的设备信息等。
  final Map<String, String> credential;

  final DateTime updatedAt;
  final DateTime? lastCheckedAt;
  final PlatformAccountStatus status;

  bool get isActive => status == PlatformAccountStatus.active;

  String get cookieHeader => serializeCookie(cookies);

  PlatformAccount copyWith({
    String? uid,
    String? displayName,
    String? avatarUrl,
    String? vipLabel,
    Map<String, String>? cookies,
    Map<String, String>? credential,
    DateTime? updatedAt,
    DateTime? lastCheckedAt,
    PlatformAccountStatus? status,
  }) {
    return PlatformAccount(
      platform: platform,
      uid: uid ?? this.uid,
      displayName: displayName ?? this.displayName,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      vipLabel: vipLabel ?? this.vipLabel,
      cookies: cookies ?? this.cookies,
      credential: credential ?? this.credential,
      updatedAt: updatedAt ?? this.updatedAt,
      lastCheckedAt: lastCheckedAt ?? this.lastCheckedAt,
      status: status ?? this.status,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'platform': platform.name,
      'uid': uid,
      'displayName': displayName,
      'avatarUrl': avatarUrl,
      'vipLabel': vipLabel,
      'cookies': cookies,
      'credential': credential,
      'updatedAt': updatedAt.millisecondsSinceEpoch,
      'lastCheckedAt': lastCheckedAt?.millisecondsSinceEpoch,
      'status': status.name,
    };
  }

  factory PlatformAccount.fromJson(Map<String, Object?> json) {
    final platform = platformByName(json['platform'] as String?);
    if (platform == null) {
      throw const FormatException('未知的平台账号');
    }
    return PlatformAccount(
      platform: platform,
      uid: json['uid'] as String? ?? '',
      displayName: json['displayName'] as String? ?? '',
      avatarUrl: json['avatarUrl'] as String?,
      vipLabel: json['vipLabel'] as String?,
      cookies: _stringMap(json['cookies']),
      credential: _stringMap(json['credential']),
      updatedAt: _dateTime(json['updatedAt']) ?? DateTime.now(),
      lastCheckedAt: _dateTime(json['lastCheckedAt']),
      status: _statusByName(json['status'] as String?),
    );
  }
}

SearchPlatform? platformByName(String? name) {
  for (final platform in SearchPlatform.values) {
    if (platform.name == name) {
      return platform;
    }
  }
  return null;
}

PlatformAccountStatus _statusByName(String? name) {
  for (final status in PlatformAccountStatus.values) {
    if (status.name == name) {
      return status;
    }
  }
  return PlatformAccountStatus.active;
}

Map<String, String> _stringMap(Object? value) {
  if (value is! Map) {
    return const {};
  }
  return {
    for (final entry in value.entries)
      if ('${entry.key}'.isNotEmpty && entry.value != null)
        '${entry.key}': '${entry.value}',
  };
}

DateTime? _dateTime(Object? value) {
  if (value is int) {
    return DateTime.fromMillisecondsSinceEpoch(value);
  }
  if (value is num) {
    return DateTime.fromMillisecondsSinceEpoch(value.toInt());
  }
  return null;
}
