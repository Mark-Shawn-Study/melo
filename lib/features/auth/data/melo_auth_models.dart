/// Melo 自建账号的公开资料。
class MeloAccount {
  const MeloAccount({
    required this.id,
    required this.displayName,
    required this.avatarUrl,
    required this.email,
    required this.signature,
    required this.role,
    this.createdAt,
  });

  factory MeloAccount.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('账号数据缺少 id');
    }
    return MeloAccount(
      id: id,
      displayName: json['displayName'] as String? ?? 'Melo 用户',
      avatarUrl: json['avatarUrl'] as String? ?? '',
      email: json['email'] as String? ?? '',
      signature: json['signature'] as String? ?? '',
      role: json['role'] as String? ?? 'user',
      createdAt: _parseServerTime(json['createdAt']),
    );
  }

  final String id;
  final String displayName;
  final String avatarUrl;
  final String email;
  final String signature;
  final String role;
  final DateTime? createdAt;

  /// 昵称允许重名，仅 [id] 是唯一标识。
  String get nickname => displayName.trim().isEmpty ? 'Melo 用户' : displayName;

  Map<String, dynamic> toJson() => {
    'id': id,
    'displayName': displayName,
    'avatarUrl': avatarUrl,
    'email': email,
    'signature': signature,
    'role': role,
    if (createdAt != null) 'createdAt': createdAt!.toIso8601String(),
  };
}

/// 服务端签发的一对登录令牌。
class MeloAuthTokens {
  const MeloAuthTokens({
    required this.accessToken,
    required this.refreshToken,
    required this.accessExpiresAt,
    required this.refreshExpiresAt,
  });

  factory MeloAuthTokens.fromJson(Map<String, dynamic> json) {
    final accessToken = json['accessToken'];
    final refreshToken = json['refreshToken'];
    if (accessToken is! String ||
        accessToken.isEmpty ||
        refreshToken is! String ||
        refreshToken.isEmpty) {
      throw const FormatException('令牌数据不完整');
    }
    return MeloAuthTokens(
      accessToken: accessToken,
      refreshToken: refreshToken,
      accessExpiresAt:
          _parseServerTime(json['accessExpiresAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      refreshExpiresAt:
          _parseServerTime(json['refreshExpiresAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  final String accessToken;
  final String refreshToken;
  final DateTime accessExpiresAt;
  final DateTime refreshExpiresAt;

  bool get isRefreshExpired => !DateTime.now().isBefore(refreshExpiresAt);

  /// 提前一分钟刷新，避免请求发出时令牌刚好过期。
  bool get needsRefresh => DateTime.now().isAfter(
    accessExpiresAt.subtract(const Duration(minutes: 1)),
  );

  Map<String, dynamic> toJson() => {
    'accessToken': accessToken,
    'refreshToken': refreshToken,
    'accessExpiresAt': accessExpiresAt.toIso8601String(),
    'refreshExpiresAt': refreshExpiresAt.toIso8601String(),
  };
}

/// 登录成功后需要持久化的账号与令牌。
class MeloAuthSession {
  const MeloAuthSession({required this.account, required this.tokens});

  factory MeloAuthSession.fromJson(Map<String, dynamic> json) {
    final user = json['user'];
    final tokens = json['tokens'];
    if (user is! Map<String, dynamic> || tokens is! Map<String, dynamic>) {
      throw const FormatException('登录数据不完整');
    }
    return MeloAuthSession(
      account: MeloAccount.fromJson(user),
      tokens: MeloAuthTokens.fromJson(tokens),
    );
  }

  final MeloAccount account;
  final MeloAuthTokens tokens;

  MeloAuthSession copyWith({MeloAccount? account, MeloAuthTokens? tokens}) {
    return MeloAuthSession(
      account: account ?? this.account,
      tokens: tokens ?? this.tokens,
    );
  }

  Map<String, dynamic> toJson() => {
    'user': account.toJson(),
    'tokens': tokens.toJson(),
  };
}

/// 服务端发送注册验证码后的结果。
class EmailCodeSent {
  const EmailCodeSent({required this.expiresInSeconds, this.debugCode});

  final int expiresInSeconds;

  /// 仅在服务端开启 EMAIL_CODE_DEBUG 时返回，便于本地联调。
  final String? debugCode;
}

/// Go 的 RFC3339Nano 可能带 9 位小数，Dart 的 [DateTime.parse] 最多接受 6 位。
DateTime? _parseServerTime(Object? value) {
  if (value is! String || value.isEmpty) {
    return null;
  }
  final match = RegExp(r'^(.*\.)(\d+)(Z|[+-]\d{2}:\d{2})$').firstMatch(value);
  var normalized = value;
  if (match != null && match.group(2)!.length > 6) {
    normalized =
        '${match.group(1)}${match.group(2)!.substring(0, 6)}${match.group(3)}';
  }
  return DateTime.tryParse(normalized)?.toLocal();
}
