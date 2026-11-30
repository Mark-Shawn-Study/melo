import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../search/data/search_platform.dart';
import 'platform_account.dart';

/// 平台账号的本机持久化接口。
abstract interface class PlatformAccountStore {
  Future<Map<SearchPlatform, PlatformAccount>> loadAll();

  Future<void> saveAll(Map<SearchPlatform, PlatformAccount> accounts);
}

/// 使用系统安全存储保存账号与 Cookie。
class SecurePlatformAccountStore implements PlatformAccountStore {
  SecurePlatformAccountStore(this._storage);

  static const storageKey = 'melo_platform_accounts_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<Map<SearchPlatform, PlatformAccount>> loadAll() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.isEmpty) {
      return const {};
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const {};
      }
      final accounts = <SearchPlatform, PlatformAccount>{};
      for (final entry in decoded.entries) {
        final platform = platformByName(entry.key);
        final value = entry.value;
        if (platform == null || value is! Map<String, dynamic>) {
          continue;
        }
        try {
          accounts[platform] = PlatformAccount.fromJson(value);
        } catch (_) {
          // 单条记录损坏不应影响其他平台账号。
          continue;
        }
      }
      return accounts;
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<void> saveAll(Map<SearchPlatform, PlatformAccount> accounts) {
    final encoded = {
      for (final entry in accounts.entries)
        entry.key.name: entry.value.toJson(),
    };
    return _storage.write(key: storageKey, value: jsonEncode(encoded));
  }
}

final secureStorageProvider = Provider<FlutterSecureStorage>(
  (ref) => const FlutterSecureStorage(),
);

final platformAccountStoreProvider = Provider<PlatformAccountStore>(
  (ref) => SecurePlatformAccountStore(ref.watch(secureStorageProvider)),
);
