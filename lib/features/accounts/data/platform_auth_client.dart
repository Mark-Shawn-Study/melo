import '../../search/data/search_platform.dart';
import 'platform_account.dart';

enum PlatformQrStatus { pending, scanned, confirmed, success, expired, refused }

/// 一次二维码登录会话；轮询时会把最新 Cookie 带回。
class PlatformQrLogin {
  const PlatformQrLogin({
    required this.platform,
    required this.qrContent,
    this.qrImage,
    required this.payload,
    required this.cookies,
    required this.expiresAt,
  });

  final SearchPlatform platform;

  /// 二维码内容；[qrImage] 为空时由客户端渲染二维码。
  final String qrContent;

  /// 平台直接返回的二维码图片（data URL）。
  final String? qrImage;

  final Map<String, String> payload;
  final Map<String, String> cookies;
  final DateTime expiresAt;

  bool get isExpired => DateTime.now().isAfter(expiresAt);

  PlatformQrLogin copyWith({
    Map<String, String>? payload,
    Map<String, String>? cookies,
  }) {
    return PlatformQrLogin(
      platform: platform,
      qrContent: qrContent,
      qrImage: qrImage,
      payload: payload ?? this.payload,
      cookies: cookies ?? this.cookies,
      expiresAt: expiresAt,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'platform': platform.name,
      'qrContent': qrContent,
      'qrImage': qrImage,
      'payload': payload,
      'cookies': cookies,
      'expiresAt': expiresAt.millisecondsSinceEpoch,
    };
  }

  factory PlatformQrLogin.fromJson(Map<String, Object?> json) {
    final platform = platformByName(json['platform'] as String?);
    if (platform == null) {
      throw const FormatException('未知的登录会话平台');
    }
    final expiresAt = json['expiresAt'];
    return PlatformQrLogin(
      platform: platform,
      qrContent: json['qrContent'] as String? ?? '',
      qrImage: json['qrImage'] as String?,
      payload: _stringMap(json['payload']),
      cookies: _stringMap(json['cookies']),
      expiresAt: expiresAt is int
          ? DateTime.fromMillisecondsSinceEpoch(expiresAt)
          : DateTime.fromMillisecondsSinceEpoch(
              (expiresAt as num?)?.toInt() ?? 0,
            ),
    );
  }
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

class PlatformQrPoll {
  const PlatformQrPoll(this.status, {this.session, this.account});

  final PlatformQrStatus status;
  final PlatformQrLogin? session;

  /// 仅 [PlatformQrStatus.success] 时存在。
  final PlatformAccount? account;
}

/// 平台账号相关错误；[sessionExpired] 表示需要重新登录。
class PlatformAuthException implements Exception {
  const PlatformAuthException(this.message, {this.sessionExpired = false});

  final String message;
  final bool sessionExpired;

  @override
  String toString() => message;
}

abstract class PlatformAuthClient {
  SearchPlatform get platform;

  Future<PlatformQrLogin> createQrLogin();

  Future<PlatformQrPoll> pollQrLogin(PlatformQrLogin session);

  Future<PlatformProfile> fetchProfile(PlatformAccount account);

  /// 默认校验：拉取资料并刷新最近校验时间。
  Future<PlatformAccount> refreshSession(PlatformAccount account) async {
    final profile = await fetchProfile(account);
    return account.copyWith(
      uid: profile.uid,
      displayName: profile.displayName,
      avatarUrl: profile.avatarUrl,
      // 空字符串用于清除已经失效的 VIP 标签。
      vipLabel: profile.vipLabel ?? '',
      status: PlatformAccountStatus.active,
      lastCheckedAt: DateTime.now(),
    );
  }
}
