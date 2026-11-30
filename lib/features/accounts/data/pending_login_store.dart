import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../search/data/search_platform.dart';
import 'platform_account_store.dart' show secureStorageProvider;
import 'platform_auth_client.dart';

/// 待确认二维码登录会话的本机持久化。
///
/// 用户切到平台 App 扫码时进程可能被系统回收；持久化后可以在下次启动时
/// 继续轮询，避免平台已确认但 Melo 丢失结果。
abstract interface class PendingLoginStore {
  Future<Map<SearchPlatform, PlatformQrLogin>> loadAll();

  Future<void> saveAll(Map<SearchPlatform, PlatformQrLogin> sessions);
}

class SecurePendingLoginStore implements PendingLoginStore {
  SecurePendingLoginStore(this._storage);

  static const storageKey = 'melo_pending_logins_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<Map<SearchPlatform, PlatformQrLogin>> loadAll() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const {};
      }
      final sessions = <SearchPlatform, PlatformQrLogin>{};
      for (final entry in decoded.entries) {
        final value = entry.value;
        if (value is! Map<String, dynamic>) {
          continue;
        }
        try {
          final session = PlatformQrLogin.fromJson(value);
          sessions[session.platform] = session;
        } catch (_) {
          continue;
        }
      }
      return sessions;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> saveAll(Map<SearchPlatform, PlatformQrLogin> sessions) {
    if (sessions.isEmpty) {
      return _storage.delete(key: storageKey);
    }
    final encoded = {
      for (final entry in sessions.entries)
        entry.key.name: entry.value.toJson(),
    };
    return _storage.write(key: storageKey, value: jsonEncode(encoded));
  }
}

final pendingLoginStoreProvider = Provider<PendingLoginStore>(
  (ref) => SecurePendingLoginStore(ref.watch(secureStorageProvider)),
);
