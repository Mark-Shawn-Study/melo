// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'audio_handler_provider.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// 在 [main] 中通过 ProviderScope.overrides 注入初始化后的实例。

@ProviderFor(audioHandler)
final audioHandlerProvider = AudioHandlerProvider._();

/// 在 [main] 中通过 ProviderScope.overrides 注入初始化后的实例。

final class AudioHandlerProvider
    extends
        $FunctionalProvider<
          MeloAudioHandler,
          MeloAudioHandler,
          MeloAudioHandler
        >
    with $Provider<MeloAudioHandler> {
  /// 在 [main] 中通过 ProviderScope.overrides 注入初始化后的实例。
  AudioHandlerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'audioHandlerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$audioHandlerHash();

  @$internal
  @override
  $ProviderElement<MeloAudioHandler> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  MeloAudioHandler create(Ref ref) {
    return audioHandler(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(MeloAudioHandler value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<MeloAudioHandler>(value),
    );
  }
}

String _$audioHandlerHash() => r'299ff38a08edf6acfe42fef24f3deaf1e2f49989';
