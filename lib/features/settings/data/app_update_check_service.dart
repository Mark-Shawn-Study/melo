import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences_provider.dart';
import 'app_update.dart';

/// 更新检查的统一入口：负责节流、记录与自动提示去重。
///
/// 自动检查在启动后静默执行，每天最多一次；手动检查同样会刷新时间，
/// 避免用户刚查过又被自动检查重复打扰。
class AppUpdateCheckService {
  AppUpdateCheckService(this._ref);

  final Ref _ref;

  static const autoCheckInterval = Duration(hours: 24);

  static const _lastCheckKey = 'app_update_last_check_v1';
  static const _promptedVersionKey = 'app_update_prompted_version_v1';

  SharedPreferencesAsync get _preferences =>
      _ref.read(preferencesProvider);

  /// 是否已到下一次自动检查时间。
  Future<bool> isAutoCheckDue() async {
    try {
      final last = await _preferences.getInt(_lastCheckKey);
      if (last == null) {
        return true;
      }
      final elapsed = DateTime.now().difference(
        DateTime.fromMillisecondsSinceEpoch(last),
      );
      return elapsed >= autoCheckInterval;
    } catch (_) {
      return true;
    }
  }

  /// 查询当前平台的最新版本，并记录本次检查时间。
  ///
  /// 失败也会记录，避免离线或服务异常时频繁重试；手动检查仍会向用户
  /// 展示失败提示。
  Future<AppRelease?> fetchLatest() async {
    try {
      return await _ref
          .read(appUpdateApiProvider)
          .fetchLatest(Platform.operatingSystem);
    } finally {
      await _markChecked();
    }
  }

  /// 自动提示是否还需要展示该版本。
  Future<bool> shouldPrompt(String version) async {
    try {
      final prompted = await _preferences.getString(_promptedVersionKey);
      return prompted != version;
    } catch (_) {
      return true;
    }
  }

  /// 记录已提示过的版本，避免同一次更新反复弹提示。
  Future<void> markPrompted(String version) async {
    try {
      await _preferences.setString(_promptedVersionKey, version);
    } catch (_) {
      // 本地记录失败只影响去重，不影响更新检查本身。
    }
  }

  Future<void> _markChecked() async {
    try {
      await _preferences.setInt(
        _lastCheckKey,
        DateTime.now().millisecondsSinceEpoch,
      );
    } catch (_) {
      // 写入失败时下一次仍会检查，可接受。
    }
  }
}

final appUpdateCheckServiceProvider = Provider<AppUpdateCheckService>(
  (ref) => AppUpdateCheckService(ref),
);
