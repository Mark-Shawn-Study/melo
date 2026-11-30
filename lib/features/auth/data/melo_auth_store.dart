import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'melo_auth_models.dart';

/// Melo 账号登录态的本机持久化。
class MeloAuthStore {
  MeloAuthStore(this._storage);

  static const storageKey = 'melo_auth_session_v1';

  final FlutterSecureStorage _storage;

  Future<MeloAuthSession?> read() async {
    try {
      final raw = await _storage.read(key: storageKey);
      if (raw == null || raw.isEmpty) {
        return null;
      }
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return MeloAuthSession.fromJson(decoded);
    } catch (_) {
      // 记录损坏或安全存储不可用时按未登录处理。
      return null;
    }
  }

  Future<void> write(MeloAuthSession session) async {
    try {
      await _storage.write(
        key: storageKey,
        value: jsonEncode(session.toJson()),
      );
    } catch (_) {
      // 写入失败不影响本次登录，下次启动重新登录即可。
    }
  }

  Future<void> clear() async {
    try {
      await _storage.delete(key: storageKey);
    } catch (_) {}
  }
}

final meloAuthStoreProvider = Provider<MeloAuthStore>(
  (ref) => MeloAuthStore(const FlutterSecureStorage()),
);
