import 'package:audio_session/audio_session.dart';

/// 应用音频会话配置。
///
/// 默认使用音乐播放器配置：独占音频焦点。
/// 开启「与其它应用同时播放」后，iOS 允许混音，Android 请求可降低其它
/// 应用音量的焦点，让两个应用的声音可以同时存在。
Future<void> applyAudioSession({required bool allowPlayWithOthers}) async {
  final session = await AudioSession.instance;
  if (allowPlayWithOthers) {
    await session.configure(
      const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions:
            AVAudioSessionCategoryOptions.mixWithOthers,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType:
            AndroidAudioFocusGainType.gainTransientMayDuck,
        androidWillPauseWhenDucked: false,
      ),
    );
    return;
  }

  await session.configure(const AudioSessionConfiguration.music());
}
