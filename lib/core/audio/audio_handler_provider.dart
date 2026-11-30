import 'package:riverpod_annotation/riverpod_annotation.dart';

import 'melo_audio_handler.dart';

part 'audio_handler_provider.g.dart';

/// 在 [main] 中通过 ProviderScope.overrides 注入初始化后的实例。
@Riverpod(keepAlive: true)
MeloAudioHandler audioHandler(Ref ref) =>
    throw UnimplementedError('audioHandlerProvider 尚未初始化');
