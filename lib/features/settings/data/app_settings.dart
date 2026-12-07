import 'package:flutter/material.dart';

import '../../../core/theme/theme_presets.dart';
import '../../player/data/playback_quality.dart';
import '../../player/queue_models.dart';
import '../../search/data/search_platform.dart';

/// 重新进入 APP 时使用的播放模式。
enum DefaultPlayMode {
  followLast('跟随上一次'),
  shuffle('随机播放'),
  listLoop('列表循环'),
  singleLoop('单曲循环');

  const DefaultPlayMode(this.label);

  final String label;

  /// 固定模式对应的播放模式；跟随上一次时返回 null。
  PlayMode? get fixedMode => switch (this) {
    DefaultPlayMode.followLast => null,
    DefaultPlayMode.shuffle => PlayMode.shuffle,
    DefaultPlayMode.listLoop => PlayMode.listLoop,
    DefaultPlayMode.singleLoop => PlayMode.singleLoop,
  };
}

/// 全局用户设置，整体以 JSON 形式持久化。
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.coverThemeEnabled = true,
    this.themeSeedColor = defaultThemeSeedColorValue,
    this.playMode = PlayMode.listLoop,
    this.defaultPlayMode = DefaultPlayMode.followLast,
    this.fadeInOutEnabled = false,
    this.allowPlayWithOthers = false,
    this.notificationControlsEnabled = true,
    this.autoOpenPlayerPage = true,
    this.prefetchNextTrack = true,
    this.miniPlayerCoverRotation = false,
    this.miniPlayerFavoriteEnabled = false,
    this.lyricsCoverRotation = true,
    this.wifiQuality = PlaybackQuality.standard,
    this.mobileQuality = PlaybackQuality.standard,
    this.lyricsShowTranslation = true,
    this.lyricsShowRomanization = true,
    this.lyricsSyncOffset = Duration.zero,
    this.desktopLyricsEnabled = false,
    this.desktopLyricsTranslation = true,
    this.desktopLyricsDraggable = false,
    this.defaultSearchPlatform = SearchPlatform.netease,
    this.defaultOnlinePlatform = SearchPlatform.netease,
    this.hapticsEnabled = true,
    this.predictiveBackEnabled = false,
    this.cacheLimitMb = 0,
  });

  /// 跟随系统 / 浅色 / 深色。
  final ThemeMode themeMode;

  /// 是否用当前歌曲封面生成全局主题色；关闭时使用 [themeSeedColor]。
  final bool coverThemeEnabled;

  /// 用户选定的固定主题色；封面取色不可用时也回落到它。
  final int themeSeedColor;

  /// 最近一次使用的播放模式，配合「跟随上一次」使用。
  final PlayMode playMode;

  /// 重新进入 APP 时使用的播放模式。
  final DefaultPlayMode defaultPlayMode;

  /// 播放与暂停时是否淡入淡出音量。
  final bool fadeInOutEnabled;

  /// 是否允许与其它应用同时播放声音。
  final bool allowPlayWithOthers;

  /// 是否在系统通知栏展示播放控制按钮；首次启动时由通知权限结果决定。
  final bool notificationControlsEnabled;

  /// 用户点击歌曲开始播放后，是否自动打开播放页。
  final bool autoOpenPlayerPage;

  /// 是否在 Wi-Fi 下提前换取下一首的直链与歌词；移动网络始终不预取。
  final bool prefetchNextTrack;

  /// 迷你播放器封面是否随播放旋转。
  final bool miniPlayerCoverRotation;

  /// 迷你播放器是否在播放按钮左侧显示收藏按钮。
  final bool miniPlayerFavoriteEnabled;

  /// 歌词页顶部封面是否随播放旋转。
  final bool lyricsCoverRotation;

  final PlaybackQuality wifiQuality;
  final PlaybackQuality mobileQuality;

  final bool lyricsShowTranslation;
  final bool lyricsShowRomanization;

  /// 歌词时间轴偏移；正值让歌词提前出现。
  final Duration lyricsSyncOffset;

  /// 是否在其他应用上显示桌面歌词浮窗。
  final bool desktopLyricsEnabled;

  /// 桌面歌词是否显示译文。
  final bool desktopLyricsTranslation;

  /// 桌面歌词浮窗是否允许上下拖动。
  final bool desktopLyricsDraggable;

  /// 搜索页默认使用的平台。
  final SearchPlatform defaultSearchPlatform;

  /// 在线歌单默认使用的平台。
  final SearchPlatform defaultOnlinePlatform;

  /// 是否在播放控件等交互中提供振动反馈。
  final bool hapticsEnabled;

  /// 是否使用 Android 14+ 的预测返回动画。
  final bool predictiveBackEnabled;

  /// 音频缓存上限（MB）；0 表示不限制。
  final int cacheLimitMb;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? coverThemeEnabled,
    int? themeSeedColor,
    PlayMode? playMode,
    DefaultPlayMode? defaultPlayMode,
    bool? fadeInOutEnabled,
    bool? allowPlayWithOthers,
    bool? notificationControlsEnabled,
    bool? autoOpenPlayerPage,
    bool? prefetchNextTrack,
    bool? miniPlayerCoverRotation,
    bool? miniPlayerFavoriteEnabled,
    bool? lyricsCoverRotation,
    PlaybackQuality? wifiQuality,
    PlaybackQuality? mobileQuality,
    bool? lyricsShowTranslation,
    bool? lyricsShowRomanization,
    Duration? lyricsSyncOffset,
    bool? desktopLyricsEnabled,
    bool? desktopLyricsTranslation,
    bool? desktopLyricsDraggable,
    SearchPlatform? defaultSearchPlatform,
    SearchPlatform? defaultOnlinePlatform,
    bool? hapticsEnabled,
    bool? predictiveBackEnabled,
    int? cacheLimitMb,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      coverThemeEnabled: coverThemeEnabled ?? this.coverThemeEnabled,
      themeSeedColor: themeSeedColor ?? this.themeSeedColor,
      playMode: playMode ?? this.playMode,
      defaultPlayMode: defaultPlayMode ?? this.defaultPlayMode,
      fadeInOutEnabled: fadeInOutEnabled ?? this.fadeInOutEnabled,
      allowPlayWithOthers: allowPlayWithOthers ?? this.allowPlayWithOthers,
      notificationControlsEnabled:
          notificationControlsEnabled ?? this.notificationControlsEnabled,
      autoOpenPlayerPage: autoOpenPlayerPage ?? this.autoOpenPlayerPage,
      prefetchNextTrack: prefetchNextTrack ?? this.prefetchNextTrack,
      miniPlayerCoverRotation:
          miniPlayerCoverRotation ?? this.miniPlayerCoverRotation,
      miniPlayerFavoriteEnabled:
          miniPlayerFavoriteEnabled ?? this.miniPlayerFavoriteEnabled,
      lyricsCoverRotation: lyricsCoverRotation ?? this.lyricsCoverRotation,
      wifiQuality: wifiQuality ?? this.wifiQuality,
      mobileQuality: mobileQuality ?? this.mobileQuality,
      lyricsShowTranslation:
          lyricsShowTranslation ?? this.lyricsShowTranslation,
      lyricsShowRomanization:
          lyricsShowRomanization ?? this.lyricsShowRomanization,
      lyricsSyncOffset: lyricsSyncOffset ?? this.lyricsSyncOffset,
      desktopLyricsEnabled: desktopLyricsEnabled ?? this.desktopLyricsEnabled,
      desktopLyricsTranslation:
          desktopLyricsTranslation ?? this.desktopLyricsTranslation,
      desktopLyricsDraggable:
          desktopLyricsDraggable ?? this.desktopLyricsDraggable,
      defaultSearchPlatform:
          defaultSearchPlatform ?? this.defaultSearchPlatform,
      defaultOnlinePlatform:
          defaultOnlinePlatform ?? this.defaultOnlinePlatform,
      hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
      predictiveBackEnabled:
          predictiveBackEnabled ?? this.predictiveBackEnabled,
      cacheLimitMb: cacheLimitMb ?? this.cacheLimitMb,
    );
  }

  Map<String, Object?> toJson() {
    return {
      'themeMode': themeMode.name,
      'coverThemeEnabled': coverThemeEnabled,
      'themeSeedColor': themeSeedColor,
      'playMode': playMode.name,
      'defaultPlayMode': defaultPlayMode.name,
      'fadeInOutEnabled': fadeInOutEnabled,
      'allowPlayWithOthers': allowPlayWithOthers,
      'notificationControlsEnabled': notificationControlsEnabled,
      'autoOpenPlayerPage': autoOpenPlayerPage,
      'prefetchNextTrack': prefetchNextTrack,
      'miniPlayerCoverRotation': miniPlayerCoverRotation,
      'miniPlayerFavoriteEnabled': miniPlayerFavoriteEnabled,
      'lyricsCoverRotation': lyricsCoverRotation,
      'wifiQuality': wifiQuality.name,
      'mobileQuality': mobileQuality.name,
      'lyricsShowTranslation': lyricsShowTranslation,
      'lyricsShowRomanization': lyricsShowRomanization,
      'lyricsSyncOffsetMs': lyricsSyncOffset.inMilliseconds,
      'desktopLyricsEnabled': desktopLyricsEnabled,
      'desktopLyricsTranslation': desktopLyricsTranslation,
      'desktopLyricsDraggable': desktopLyricsDraggable,
      'defaultSearchPlatform': defaultSearchPlatform.name,
      'defaultOnlinePlatform': defaultOnlinePlatform.name,
      'hapticsEnabled': hapticsEnabled,
      'predictiveBackEnabled': predictiveBackEnabled,
      'cacheLimitMb': cacheLimitMb,
    };
  }

  /// 容错读取：字段缺失或取值非法时回落到默认值。
  factory AppSettings.fromJson(Map<String, Object?> json) {
    final offsetMs = json['lyricsSyncOffsetMs'];
    // 旧版本只有一个播放音质，升级后同时作为两种网络的默认值。
    final legacyQuality = _enumByName(
      PlaybackQuality.values,
      json['playbackQuality'],
      PlaybackQuality.standard,
    );
    final cacheLimit = json['cacheLimitMb'];
    final seedColor = json['themeSeedColor'];
    // 旧版本只有一个默认平台，升级后同时作为搜索与在线歌单的默认值。
    final legacyDefaultPlatform = _enumByName(
      SearchPlatform.streamingPlatforms,
      json['defaultPlatform'],
      SearchPlatform.netease,
    );
    return AppSettings(
      themeMode: _enumByName(
        ThemeMode.values,
        json['themeMode'],
        ThemeMode.system,
      ),
      coverThemeEnabled: _boolOr(json['coverThemeEnabled'], fallback: true),
      themeSeedColor: seedColor is int
          ? _migrateSeedColor(seedColor)
          : defaultThemeSeedColorValue,
      playMode: _enumByName(
        PlayMode.values,
        json['playMode'],
        PlayMode.listLoop,
      ),
      defaultPlayMode: _enumByName(
        DefaultPlayMode.values,
        json['defaultPlayMode'],
        DefaultPlayMode.followLast,
      ),
      fadeInOutEnabled: _boolOr(json['fadeInOutEnabled'], fallback: false),
      allowPlayWithOthers: _boolOr(
        json['allowPlayWithOthers'],
        fallback: false,
      ),
      notificationControlsEnabled: _boolOr(
        json['notificationControlsEnabled'],
        fallback: true,
      ),
      autoOpenPlayerPage: _boolOr(json['autoOpenPlayerPage'], fallback: true),
      prefetchNextTrack: _boolOr(json['prefetchNextTrack'], fallback: true),
      miniPlayerCoverRotation: _boolOr(
        json['miniPlayerCoverRotation'],
        fallback: false,
      ),
      miniPlayerFavoriteEnabled: _boolOr(
        json['miniPlayerFavoriteEnabled'],
        fallback: false,
      ),
      lyricsCoverRotation: _boolOr(json['lyricsCoverRotation'], fallback: true),
      wifiQuality: _enumByName(
        PlaybackQuality.values,
        json['wifiQuality'],
        legacyQuality,
      ),
      mobileQuality: _enumByName(
        PlaybackQuality.values,
        json['mobileQuality'],
        legacyQuality,
      ),
      lyricsShowTranslation: _boolOr(
        json['lyricsShowTranslation'],
        fallback: true,
      ),
      lyricsShowRomanization: _boolOr(
        json['lyricsShowRomanization'],
        fallback: true,
      ),
      lyricsSyncOffset: Duration(milliseconds: offsetMs is int ? offsetMs : 0),
      desktopLyricsEnabled: _boolOr(
        json['desktopLyricsEnabled'],
        fallback: false,
      ),
      desktopLyricsTranslation: _boolOr(
        json['desktopLyricsTranslation'],
        fallback: true,
      ),
      desktopLyricsDraggable: _boolOr(
        json['desktopLyricsDraggable'],
        fallback: false,
      ),
      defaultSearchPlatform: _enumByName(
        SearchPlatform.streamingPlatforms,
        json['defaultSearchPlatform'],
        legacyDefaultPlatform,
      ),
      defaultOnlinePlatform: _enumByName(
        SearchPlatform.streamingPlatforms,
        json['defaultOnlinePlatform'],
        legacyDefaultPlatform,
      ),
      hapticsEnabled: _boolOr(json['hapticsEnabled'], fallback: true),
      predictiveBackEnabled: _boolOr(
        json['predictiveBackEnabled'],
        fallback: false,
      ),
      cacheLimitMb: cacheLimit is int && cacheLimit > 0 ? cacheLimit : 0,
    );
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    Object? name,
    T fallback,
  ) {
    for (final value in values) {
      if (value.name == name) {
        return value;
      }
    }
    return fallback;
  }

  /// 旧版本的默认紫色不在可选色板中，升级后统一迁移为默认橙色。
  static int _migrateSeedColor(int value) {
    return value == 0xFF7C5CFF ? defaultThemeSeedColorValue : value;
  }

  static bool _boolOr(Object? value, {required bool fallback}) {
    return value is bool ? value : fallback;
  }
}
