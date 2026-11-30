import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'platform_account_store.dart';

/// 酷狗设备标识；播放与账号接口都复用同一套 guid / mid / dfid。
class KugouDevice {
  const KugouDevice({
    required this.guid,
    required this.mid,
    required this.dfid,
  });

  final String guid;
  final String mid;
  final String dfid;

  bool get hasDfid => dfid.isNotEmpty && dfid != '-';

  KugouDevice copyWith({String? dfid}) {
    return KugouDevice(guid: guid, mid: mid, dfid: dfid ?? this.dfid);
  }

  Map<String, String> toCookies() {
    return {
      'guid': guid,
      'KUGOU_API_GUID': guid,
      'mid': mid,
      'KUGOU_API_MID': mid,
      if (hasDfid) 'dfid': dfid,
    };
  }

  Map<String, Object?> toJson() => {'guid': guid, 'mid': mid, 'dfid': dfid};

  factory KugouDevice.fromJson(Map<String, Object?> json) {
    return KugouDevice(
      guid: json['guid'] as String? ?? '',
      mid: json['mid'] as String? ?? '',
      dfid: json['dfid'] as String? ?? '-',
    );
  }
}

abstract interface class KugouDeviceStore {
  Future<KugouDevice?> load();

  Future<void> save(KugouDevice device);
}

class SecureKugouDeviceStore implements KugouDeviceStore {
  SecureKugouDeviceStore(this._storage);

  static const storageKey = 'melo_kugou_device_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<KugouDevice?> load() async {
    final raw = await _storage.read(key: storageKey);
    if (raw == null || raw.isEmpty) {
      return null;
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final device = KugouDevice.fromJson(decoded);
      return device.guid.isEmpty || device.mid.isEmpty ? null : device;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> save(KugouDevice device) {
    return _storage.write(key: storageKey, value: jsonEncode(device.toJson()));
  }
}

final kugouDeviceStoreProvider = Provider<KugouDeviceStore>(
  (ref) => SecureKugouDeviceStore(ref.watch(secureStorageProvider)),
);
