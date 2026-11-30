import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/storage/preferences_provider.dart';
import 'app_settings.dart';

/// 设置的本地持久化：整份设置存为一个 JSON 字符串。
class SettingsRepository {
  SettingsRepository(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const storageKey = 'settings_v1';

  /// 读取失败时返回默认设置，保证启动流程不被本地数据阻断。
  Future<AppSettings> load() async {
    try {
      final raw = await _prefs.getString(storageKey);
      if (raw == null || raw.isEmpty) {
        return const AppSettings();
      }
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return AppSettings.fromJson(decoded);
      }
      appLogger.w('设置数据格式不正确，已使用默认设置');
    } catch (error, stackTrace) {
      appLogger.e('读取设置失败', error: error, stackTrace: stackTrace);
    }
    return const AppSettings();
  }

  Future<void> save(AppSettings settings) {
    return _prefs.setString(storageKey, jsonEncode(settings.toJson()));
  }
}

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(preferencesProvider)),
);
