import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'core/audio/audio_handler_provider.dart';
import 'core/audio/audio_session_config.dart';
import 'core/audio/melo_audio_handler.dart';
import 'core/diagnostics/lyrics_diagnostics.dart';
import 'features/settings/data/settings_repository.dart';
import 'features/settings/settings_controller.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 设置读取与后台音频服务启动互不依赖，并行执行以缩短冷启动等待。
  final settingsFuture = SettingsRepository(SharedPreferencesAsync()).load();
  final audioHandlerFuture = AudioService.init(
    builder: MeloAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.markshawn.melo.channel.audio',
      androidNotificationChannelName: 'Melo 播放',
      androidNotificationIcon: 'drawable/ic_stat_melo',
      // 通知只保留上一首、播放/暂停、下一首三个按钮；
      // 关闭常驻可去掉 MediaStyle 的额外取消按钮。
      androidNotificationOngoing: false,
      androidStopForegroundOnPause: true,
    ),
  );

  // 先读取本地设置，避免首帧使用错误的主题模式或播放偏好。
  final initialSettings = await settingsFuture;
  await applyAudioSession(
    allowPlayWithOthers: initialSettings.allowPlayWithOthers,
  );
  final audioHandler = await audioHandlerFuture;
  audioHandler.setNotificationControlsEnabled(
    initialSettings.notificationControlsEnabled,
  );

  // 逐字歌词诊断日志；排查结束后关闭 LyricsDiagnostics.enabled。
  await LyricsDiagnostics.start();

  runApp(
    ProviderScope(
      overrides: [
        audioHandlerProvider.overrideWithValue(audioHandler),
        initialSettingsProvider.overrideWithValue(initialSettings),
      ],
      child: const MeloApp(),
    ),
  );
}
