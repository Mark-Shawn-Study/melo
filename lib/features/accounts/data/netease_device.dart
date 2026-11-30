import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'netease_crypto.dart';
import 'platform_account_store.dart' show secureStorageProvider;

/// 网易云 eapi 需要的设备标识；首次使用时生成并持久化。
abstract interface class NeteaseDeviceStore {
  Future<String> deviceId();
}

class SecureNeteaseDeviceStore implements NeteaseDeviceStore {
  SecureNeteaseDeviceStore(this._storage);

  static const storageKey = 'melo_netease_device_v1';

  final FlutterSecureStorage _storage;
  String? _cached;

  @override
  Future<String> deviceId() async {
    final cached = _cached;
    if (cached != null) {
      return cached;
    }
    final existing = await _storage.read(key: storageKey);
    if (existing != null && existing.isNotEmpty) {
      _cached = existing;
      return existing;
    }
    final generated = NeteaseCrypto.randomDeviceId();
    await _storage.write(key: storageKey, value: generated);
    _cached = generated;
    return generated;
  }
}

final neteaseDeviceStoreProvider = Provider<NeteaseDeviceStore>(
  (ref) => SecureNeteaseDeviceStore(ref.watch(secureStorageProvider)),
);
