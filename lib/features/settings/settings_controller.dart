import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../../core/network/network_status.dart';
import '../../shared/haptics/app_haptics.dart';
import '../player/data/playback_quality.dart';
import '../player/queue_models.dart';
import '../search/data/search_platform.dart';
import 'data/app_settings.dart';
import 'data/settings_repository.dart';

/// 启动时由 `main` 预读并覆盖，保证首帧就使用用户选择的主题。
final initialSettingsProvider = Provider<AppSettings>(
  (ref) => const AppSettings(),
);

/// 全局设置的唯一读写入口；每次修改都会异步落盘。
class SettingsController extends Notifier<AppSettings> {
  /// 串行写入队列，避免连续修改时旧值后写入覆盖新值。
  var _writeQueue = Future<void>.value();

  @override
  AppSettings build() {
    final settings = ref.watch(initialSettingsProvider);
    AppHaptics.enabled = settings.hapticsEnabled;
    return settings;
  }

  void setThemeMode(ThemeMode value) {
    if (state.themeMode == value) {
      return;
    }
    _update(state.copyWith(themeMode: value));
  }

  void setCoverThemeEnabled(bool value) {
    if (state.coverThemeEnabled == value) {
      return;
    }
    _update(state.copyWith(coverThemeEnabled: value));
  }

  /// 选择固定主题色，同时关闭封面取色。
  void setThemeSeedColor(int value) {
    if (state.themeSeedColor == value && !state.coverThemeEnabled) {
      return;
    }
    _update(state.copyWith(themeSeedColor: value, coverThemeEnabled: false));
  }

  void setPlayMode(PlayMode value) {
    if (state.playMode == value) {
      return;
    }
    _update(state.copyWith(playMode: value));
  }

  /// 选择默认播放模式；固定模式会同时立即生效。
  void setDefaultPlayMode(DefaultPlayMode value) {
    if (state.defaultPlayMode == value) {
      return;
    }
    _update(
      state.copyWith(
        defaultPlayMode: value,
        playMode: value.fixedMode ?? state.playMode,
      ),
    );
  }

  void setFadeInOutEnabled(bool value) {
    if (state.fadeInOutEnabled == value) {
      return;
    }
    _update(state.copyWith(fadeInOutEnabled: value));
  }

  void setAllowPlayWithOthers(bool value) {
    if (state.allowPlayWithOthers == value) {
      return;
    }
    _update(state.copyWith(allowPlayWithOthers: value));
  }

  void setNotificationControlsEnabled(bool value) {
    if (state.notificationControlsEnabled == value) {
      return;
    }
    _update(state.copyWith(notificationControlsEnabled: value));
  }

  void setAutoOpenPlayerPage(bool value) {
    if (state.autoOpenPlayerPage == value) {
      return;
    }
    _update(state.copyWith(autoOpenPlayerPage: value));
  }

  void setPrefetchNextTrack(bool value) {
    if (state.prefetchNextTrack == value) {
      return;
    }
    _update(state.copyWith(prefetchNextTrack: value));
  }

  void setMiniPlayerCoverRotation(bool value) {
    if (state.miniPlayerCoverRotation == value) {
      return;
    }
    _update(state.copyWith(miniPlayerCoverRotation: value));
  }

  void setMiniPlayerFavoriteEnabled(bool value) {
    if (state.miniPlayerFavoriteEnabled == value) {
      return;
    }
    _update(state.copyWith(miniPlayerFavoriteEnabled: value));
  }

  void setLyricsCoverRotation(bool value) {
    if (state.lyricsCoverRotation == value) {
      return;
    }
    _update(state.copyWith(lyricsCoverRotation: value));
  }

  void setWifiQuality(PlaybackQuality value) {
    if (state.wifiQuality == value) {
      return;
    }
    _update(state.copyWith(wifiQuality: value));
  }

  void setMobileQuality(PlaybackQuality value) {
    if (state.mobileQuality == value) {
      return;
    }
    _update(state.copyWith(mobileQuality: value));
  }

  /// 当前网络下的音质；播放页音质抽屉选择时写入对应网络的默认值。
  void setPlaybackQuality(PlaybackQuality value) {
    switch (ref.read(currentNetworkTypeProvider)) {
      case NetworkType.mobile:
        setMobileQuality(value);
      case NetworkType.wifi:
        setWifiQuality(value);
      case NetworkType.offline:
        // 离线时无法播放网络音源，不覆盖两种网络的默认值。
        break;
    }
  }

  void setHapticsEnabled(bool value) {
    if (state.hapticsEnabled == value) {
      return;
    }
    _update(state.copyWith(hapticsEnabled: value));
  }

  void setPredictiveBackEnabled(bool value) {
    if (state.predictiveBackEnabled == value) {
      return;
    }
    _update(state.copyWith(predictiveBackEnabled: value));
  }

  void setCacheLimitMb(int value) {
    if (state.cacheLimitMb == value) {
      return;
    }
    _update(state.copyWith(cacheLimitMb: value));
  }

  void setLyricsShowTranslation(bool value) {
    if (state.lyricsShowTranslation == value) {
      return;
    }
    _update(state.copyWith(lyricsShowTranslation: value));
  }

  void setLyricsShowRomanization(bool value) {
    if (state.lyricsShowRomanization == value) {
      return;
    }
    _update(state.copyWith(lyricsShowRomanization: value));
  }

  void setLyricsSyncOffset(Duration value) {
    if (state.lyricsSyncOffset == value) {
      return;
    }
    _update(state.copyWith(lyricsSyncOffset: value));
  }

  void setDesktopLyricsEnabled(bool value) {
    if (state.desktopLyricsEnabled == value) {
      return;
    }
    _update(state.copyWith(desktopLyricsEnabled: value));
  }

  void setDesktopLyricsTranslation(bool value) {
    if (state.desktopLyricsTranslation == value) {
      return;
    }
    _update(state.copyWith(desktopLyricsTranslation: value));
  }

  void setDesktopLyricsDraggable(bool value) {
    if (state.desktopLyricsDraggable == value) {
      return;
    }
    _update(state.copyWith(desktopLyricsDraggable: value));
  }

  void setDefaultSearchPlatform(SearchPlatform value) {
    if (state.defaultSearchPlatform == value) {
      return;
    }
    _update(state.copyWith(defaultSearchPlatform: value));
  }

  void setDefaultOnlinePlatform(SearchPlatform value) {
    if (state.defaultOnlinePlatform == value) {
      return;
    }
    _update(state.copyWith(defaultOnlinePlatform: value));
  }

  void _update(AppSettings next) {
    AppHaptics.enabled = next.hapticsEnabled;
    state = next;
    _writeQueue = _writeQueue.then((_) => _persist(next));
  }

  Future<void> _persist(AppSettings value) async {
    try {
      await ref.read(settingsRepositoryProvider).save(value);
    } catch (error, stackTrace) {
      appLogger.e('保存设置失败', error: error, stackTrace: stackTrace);
    }
  }
}

final settingsControllerProvider =
    NotifierProvider<SettingsController, AppSettings>(SettingsController.new);

/// 当前网络下的默认播放音质；播放页切换音质时会立即应用到当前歌曲。
final playbackQualityProvider = Provider<PlaybackQuality>((ref) {
  final settings = ref.watch(settingsControllerProvider);
  return ref.watch(currentNetworkTypeProvider) == NetworkType.mobile
      ? settings.mobileQuality
      : settings.wifiQuality;
});
