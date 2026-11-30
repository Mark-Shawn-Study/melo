import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/settings_controller.dart';
import 'data/lyrics/lyrics_repository.dart';
import 'data/lyrics_models.dart';
import 'player_controller.dart';

/// 当前歌曲的歌词；切歌后自动重新获取。
final currentLyricsProvider = FutureProvider.autoDispose<Lyrics?>((ref) {
  final track = ref.watch(
    playerControllerProvider.select((state) => state.track),
  );
  final platform = ref.watch(
    playerControllerProvider.select((state) => state.platform),
  );
  if (track == null || platform == null) {
    return null;
  }
  return ref
      .watch(lyricsRepositoryProvider)
      .fetch(platform: platform, song: track);
});

/// 歌词显示偏好：译文、罗马音与同步偏移。
///
/// 实际取值存储在全局设置中，歌词页与设置页共享同一份偏好，
/// 切歌、往返页面以及重启应用后都会保持。
class LyricsDisplaySettings {
  const LyricsDisplaySettings({
    this.showTranslation = true,
    this.showRomanization = true,
    this.syncOffset = Duration.zero,
  });

  final bool showTranslation;
  final bool showRomanization;

  /// 歌词时间轴的额外偏移：正值让歌词提前出现，负值延后。
  final Duration syncOffset;

  LyricsDisplaySettings copyWith({
    bool? showTranslation,
    bool? showRomanization,
    Duration? syncOffset,
  }) {
    return LyricsDisplaySettings(
      showTranslation: showTranslation ?? this.showTranslation,
      showRomanization: showRomanization ?? this.showRomanization,
      syncOffset: syncOffset ?? this.syncOffset,
    );
  }
}

class LyricsDisplaySettingsController extends Notifier<LyricsDisplaySettings> {
  @override
  LyricsDisplaySettings build() {
    final settings = ref.watch(settingsControllerProvider);
    return LyricsDisplaySettings(
      showTranslation: settings.lyricsShowTranslation,
      showRomanization: settings.lyricsShowRomanization,
      syncOffset: settings.lyricsSyncOffset,
    );
  }

  void setShowTranslation(bool value) {
    ref
        .read(settingsControllerProvider.notifier)
        .setLyricsShowTranslation(value);
  }

  void setShowRomanization(bool value) {
    ref
        .read(settingsControllerProvider.notifier)
        .setLyricsShowRomanization(value);
  }

  void setSyncOffset(Duration value) {
    ref.read(settingsControllerProvider.notifier).setLyricsSyncOffset(value);
  }
}

final lyricsDisplaySettingsProvider =
    NotifierProvider<LyricsDisplaySettingsController, LyricsDisplaySettings>(
      LyricsDisplaySettingsController.new,
    );
