import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:just_audio/just_audio.dart';

import '../diagnostics/lyrics_diagnostics.dart';
import '../logging/app_logger.dart';

/// 全局音频处理器：统一管理播放器、系统媒体通知与后台播放状态。
class MeloAudioHandler extends BaseAudioHandler {
  MeloAudioHandler() {
    _attachPlayer(_player);
  }

  AudioPlayer _player = AudioPlayer();

  StreamSubscription<PlaybackEvent>? _playbackSubscription;
  StreamSubscription<Duration>? _positionForward;
  StreamSubscription<Duration?>? _durationForward;
  StreamSubscription<double>? _cacheProgressSubscription;

  /// seek 后到平台确认新位置之前，对外报告冻结在目标位置。
  ///
  /// just_audio 在 seek 事件后会立刻按目标位置插值，但音频可能还在
  /// buffering；平台的确认事件晚到时会把位置拉回，逐字歌词会先扫一段
  /// 再回退。这里在确认前冻结，避免这段回退。
  Duration? _frozenPosition;
  DateTime? _seekEventAt;
  Timer? _seekFreezeTimer;

  /// 对上层暴露稳定的播放进度流；切换音源时会转发新播放器的数据。
  final _positionController = StreamController<Duration>.broadcast();
  final _durationController = StreamController<Duration?>.broadcast();

  /// 由设置页控制：播放与暂停时是否淡入淡出音量。
  bool fadeInOutEnabled = false;

  /// 是否在系统通知栏展示播放控制按钮。
  bool _notificationControlsEnabled = true;

  /// 切换通知栏播放控件；关闭后保留后台播放，只隐藏控制按钮。
  void setNotificationControlsEnabled(bool value) {
    if (_notificationControlsEnabled == value) {
      return;
    }
    _notificationControlsEnabled = value;
    _broadcastPlaybackState();
  }

  /// 音量渐变的序号，新的渐变会让旧的渐变立即失效。
  int _fadeGeneration = 0;

  /// 切换淡入淡出；关闭时立即恢复满音量，避免停在渐变中间。
  void setFadeInOutEnabled(bool value) {
    if (fadeInOutEnabled == value) {
      return;
    }
    fadeInOutEnabled = value;
    if (!value) {
      _fadeGeneration++;
      unawaited(_player.setVolume(1));
    }
  }

  static const _fadeDuration = Duration(milliseconds: 320);
  static const _fadeStep = Duration(milliseconds: 24);

  /// 切换音源时的安全上限，避免网络异常时一直停在加载状态。
  static const _switchLoadTimeout = Duration(seconds: 20);
  static const _switchSeekTimeout = Duration(seconds: 5);

  /// 播放队列的上一首/下一首由 PlayerController 接管。
  Future<void> Function()? onSkipNext;
  Future<void> Function()? onSkipPrevious;

  /// 通知栏点击收藏按钮时由 PlayerController 切换当前曲目的收藏状态。
  Future<void> Function()? onToggleFavorite;

  /// 当前曲目是否已收藏；决定通知栏心形按钮使用实心还是空心图标。
  bool _isFavorite = false;

  /// 同步当前曲目的收藏状态；变化后立即刷新通知栏按钮。
  void setFavorite(bool value) {
    if (_isFavorite == value) {
      return;
    }
    _isFavorite = value;
    _broadcastPlaybackState();
  }

  /// 通知栏的自定义按钮。
  ///
  /// 系统媒体控件只有 5 个槽位：前 3 个固定给上一首、播放/暂停、下一首，
  /// 自定义按钮按添加顺序占用剩下的 2 个槽位，再多出来的不会显示。
  /// 图标必须是 Android 资源名（不含 `@`），否则槽位会保留但图标为空。
  static final _favoriteControl = MediaControl.custom(
    androidIcon: 'drawable/ic_notif_favorite_border',
    label: '收藏',
    name: 'favorite',
  );
  static final _unfavoriteControl = MediaControl.custom(
    androidIcon: 'drawable/ic_notif_favorite_filled',
    label: '取消收藏',
    name: 'favorite',
  );
  static final _closeControl = MediaControl.custom(
    androidIcon: 'drawable/ic_notif_close',
    label: '关闭',
    name: 'close',
  );

  /// 当前播放位置，供迷你播放器展示进度。
  Stream<Duration> get positionStream => _positionController.stream;

  /// 当前播放器的实时位置。
  ///
  /// 位置流约 5Hz，逐字歌词需要帧级时间；歌词页每帧直接读取这个 getter，
  /// 与 applemusic-like-lyrics 要求的「逐帧推送 currentTime」保持一致。
  /// seek 后到平台确认前返回冻结的目标位置，避免 just_audio 的乐观插值
  /// 让歌词先冲出去再被平台事件拉回。
  Duration get position {
    final frozen = _frozenPosition;
    if (frozen != null) {
      return frozen;
    }
    return _player.position;
  }

  /// 当前音源时长。
  Stream<Duration?> get durationStream => _durationController.stream;

  /// 加载远端直链并开始播放。
  ///
  /// 传入 [cacheFile] 时使用 just_audio 的边播边存音源，播完即完成缓存；
  /// 文件已存在时直接本地播放，不再请求网络。[onCacheReady] 会在音频
  /// 完整落盘后触发，由上层写入缓存索引。
  Future<void> playRemote({
    required Uri uri,
    required Map<String, String> headers,
    required MediaItem item,
    File? cacheFile,
    void Function()? onCacheReady,
    bool preferDirect = false,
  }) async {
    await _cancelCacheProgress();
    mediaItem.add(item);

    final directSource = AudioSource.uri(
      uri,
      headers: headers.isEmpty ? null : headers,
    );
    if (preferDirect || cacheFile == null) {
      await _player.setAudioSource(directSource, preload: true);
      await _beginPlayback();
      return;
    }

    // just_audio 目前仍将该音源标记为实验 API，但它是实现边播边存的最小方案。
    // ignore: experimental_member_use
    final cachingSource = LockCachingAudioSource(
      uri,
      headers: headers.isEmpty ? null : headers,
      cacheFile: cacheFile,
    );
    if (onCacheReady != null) {
      var notified = false;
      _cacheProgressSubscription = cachingSource.downloadProgressStream.listen(
        (progress) {
          if (!notified && progress >= 1) {
            notified = true;
            onCacheReady();
          }
        },
        onError: (Object error, StackTrace stackTrace) {
          appLogger.e('音频缓存进度异常', error: error, stackTrace: stackTrace);
        },
      );
    }

    final source = await cachingSource.resolve();
    try {
      await _player.setAudioSource(source, preload: true);
    } catch (error, stackTrace) {
      // 部分 CDN 的响应头/分段行为会让本地缓存代理无法起播；此时回退到
      // 直链播放，已下载的缓存文件仍可继续由后台完成登记。
      appLogger.w('缓存音源加载失败，回退到直链播放', error: error, stackTrace: stackTrace);
      await _player.setAudioSource(directSource, preload: true);
    }
    await _beginPlayback();
  }

  /// 直接播放已缓存的本地音频文件，不访问网络。
  Future<void> playLocal({required File file, required MediaItem item}) async {
    await _cancelCacheProgress();
    mediaItem.add(item);
    await _player.setAudioSource(
      AudioSource.uri(Uri.file(file.path)),
      preload: true,
    );
    await _beginPlayback();
  }

  /// 立即切换在线音源，并从原进度继续。
  ///
  /// 新音源会先在后台准备好，准备期间旧音源继续播放；只有真正替换时
  /// 才停止旧音源，因此切换失败不会打断当前播放。[resume] 在替换前读取，
  /// 以用户此刻的播放/暂停状态为准。[shouldApply] 在替换前调用，返回 false
  /// 时丢弃本次切换（例如用户已经切歌或再次切换音质）。
  Future<bool> switchRemote({
    required Uri uri,
    required Map<String, String> headers,
    required bool Function() resume,
    bool Function()? shouldApply,
  }) async {
    final previous = _player;
    final next = AudioPlayer();
    try {
      await next
          .setAudioSource(
            AudioSource.uri(uri, headers: headers.isEmpty ? null : headers),
            preload: true,
          )
          .timeout(_switchLoadTimeout);
      if (shouldApply != null && !shouldApply()) {
        _disposeSilently(next);
        return false;
      }
      return await _activatePrepared(
        previous: previous,
        next: next,
        resume: resume,
        shouldApply: shouldApply,
      );
    } catch (error) {
      if (!identical(_player, next)) {
        _disposeSilently(next);
      }
      rethrow;
    }
  }

  /// 立即切换到已缓存的本地音源，行为与 [switchRemote] 一致。
  Future<bool> switchLocal({
    required File file,
    required bool Function() resume,
    bool Function()? shouldApply,
  }) async {
    final previous = _player;
    final next = AudioPlayer();
    try {
      await next
          .setAudioSource(AudioSource.uri(Uri.file(file.path)), preload: true)
          .timeout(_switchLoadTimeout);
      if (shouldApply != null && !shouldApply()) {
        _disposeSilently(next);
        return false;
      }
      return await _activatePrepared(
        previous: previous,
        next: next,
        resume: resume,
        shouldApply: shouldApply,
      );
    } catch (error) {
      if (!identical(_player, next)) {
        _disposeSilently(next);
      }
      rethrow;
    }
  }

  /// 释放不再使用的播放器；不能 await，避免卡住的加载拖住切换流程。
  void _disposeSilently(AudioPlayer player) {
    unawaited(
      player.dispose().catchError((Object error, StackTrace stackTrace) {
        appLogger.e('释放播放器失败', error: error, stackTrace: stackTrace);
      }),
    );
  }

  /// 把已经准备好的 [next] 切到前台，并停在旧音源当前进度。
  Future<bool> _activatePrepared({
    required AudioPlayer previous,
    required AudioPlayer next,
    required bool Function() resume,
    required bool Function()? shouldApply,
  }) async {
    final position = previous.position;
    await next.seek(position).timeout(_switchSeekTimeout);
    if (resume()) {
      // 先静音起播，替换瞬间再恢复音量，避免出现可感知的停顿。
      await next.setVolume(0);
      _startPlayback(next);
    }
    if (shouldApply != null && !shouldApply()) {
      _disposeSilently(next);
      return false;
    }
    // 准备期间用户可能暂停或继续播放，以替换前的最新状态为准。
    final shouldResume = resume();
    if (shouldResume) {
      // 旧音源仍在前进，替换前再对齐一次进度。
      await next.seek(previous.position).timeout(_switchSeekTimeout);
      if (!next.playing) {
        await next.setVolume(0);
        _startPlayback(next);
      }
    } else if (next.playing) {
      await next.pause();
    }

    await _cancelCacheProgress();
    await _detachPlayer();
    _player = next;
    _attachPlayer(next);
    // 取消可能仍在进行的淡入淡出。
    _fadeGeneration++;
    try {
      await next.setVolume(1);
    } catch (error, stackTrace) {
      appLogger.e('恢复切换后的音量失败', error: error, stackTrace: stackTrace);
    }
    _broadcastPlaybackState();
    _positionController.add(next.position);
    _durationController.add(next.duration);
    unawaited(
      previous.dispose().catchError((Object error, StackTrace stackTrace) {
        appLogger.e('释放旧播放器失败', error: error, stackTrace: stackTrace);
      }),
    );
    return true;
  }

  @override
  Future<void> play() async {
    if (_player.audioSource == null) {
      return;
    }
    await _beginPlayback();
  }

  @override
  Future<void> pause() async {
    if (!fadeInOutEnabled) {
      _fadeGeneration++;
      await _player.pause();
      return;
    }

    await _fadeTo(0);
    await _player.pause();
    // 恢复默认音量，避免下次播放从静音开始。
    await _player.setVolume(1);
  }

  @override
  Future<void> seek(Duration position) async {
    _frozenPosition = position;
    _seekEventAt = DateTime.now();
    _seekFreezeTimer?.cancel();
    _seekFreezeTimer = Timer(const Duration(seconds: 2), _clearSeekFreeze);
    LyricsDiagnostics.key('audio.seekFreeze', {
      'targetMs': position.inMilliseconds,
    });
    await _player.seek(position);
  }

  void _clearSeekFreeze() {
    _frozenPosition = null;
    _seekEventAt = null;
    _seekFreezeTimer?.cancel();
    _seekFreezeTimer = null;
  }

  @override
  Future<void> skipToNext() async {
    await onSkipNext?.call();
  }

  @override
  Future<void> skipToPrevious() async {
    await onSkipPrevious?.call();
  }

  @override
  Future<void> stop() async {
    _fadeGeneration++;
    _clearSeekFreeze();
    await _cancelCacheProgress();
    await _player.stop();
    await _player.setVolume(1);
    await super.stop();
  }

  /// 分发通知栏自定义按钮的点击。
  @override
  Future<dynamic> customAction(
    String name, [
    Map<String, dynamic>? extras,
  ]) async {
    if (name == 'favorite') {
      await onToggleFavorite?.call();
      return null;
    }
    if (name == 'close') {
      // 停止播放并回到 idle，audio_service 会随之退出前台并移除通知。
      await stop();
    }
    return null;
  }

  void _attachPlayer(AudioPlayer player) {
    _playbackSubscription = player.playbackEventStream.listen(
      (event) {
        if (identical(player, _player)) {
          final seekAt = _seekEventAt;
          final frozen = _frozenPosition;
          if (frozen != null &&
              seekAt != null &&
              event.updateTime.isAfter(
                seekAt.add(const Duration(milliseconds: 30)),
              )) {
            LyricsDiagnostics.key('audio.seekSettled', {
              'frozenMs': frozen.inMilliseconds,
              'eventPosMs': event.updatePosition.inMilliseconds,
              'eventTime': event.updateTime.toIso8601String(),
            });
            _clearSeekFreeze();
          }
          _broadcastPlaybackState(event);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        appLogger.e('播放状态流异常', error: error, stackTrace: stackTrace);
      },
    );
    _positionForward = player.positionStream.listen((position) {
      if (identical(player, _player)) {
        final frozen = _frozenPosition;
        final reported = frozen ?? position;
        _positionController.add(reported);
        LyricsDiagnostics.trace('audio.posStream', {
          'posMs': reported.inMilliseconds,
          'frozen': frozen != null,
        });
      }
    });
    _durationForward = player.durationStream.listen((duration) {
      if (identical(player, _player)) {
        _durationController.add(duration);
      }
    });
  }

  Future<void> _detachPlayer() async {
    _clearSeekFreeze();
    await _playbackSubscription?.cancel();
    await _positionForward?.cancel();
    await _durationForward?.cancel();
    _playbackSubscription = null;
    _positionForward = null;
    _durationForward = null;
  }

  Future<void> _cancelCacheProgress() async {
    await _cacheProgressSubscription?.cancel();
    _cacheProgressSubscription = null;
  }

  /// 起播：开启淡入淡出时从静音渐入，否则保持满音量。
  Future<void> _beginPlayback() async {
    if (!fadeInOutEnabled) {
      _fadeGeneration++;
      await _player.setVolume(1);
      _startPlayback(_player);
      return;
    }

    // 取消可能在进行的淡出，再从 0 开始渐入。
    _fadeGeneration++;
    await _player.setVolume(0);
    _startPlayback(_player);
    unawaited(_fadeTo(1));
  }

  /// 发起播放，但不能等待 `play()` 完成。
  ///
  /// just_audio 的 `play()` 会在暂停、停止或整首播放结束时才返回；
  /// 若 await，起播流程与音质切换都会被整首歌曲阻塞。
  void _startPlayback(AudioPlayer player) {
    unawaited(
      player.play().catchError((Object error, StackTrace stackTrace) {
        appLogger.e('开始播放失败', error: error, stackTrace: stackTrace);
      }),
    );
  }

  /// 把音量平滑过渡到 [target]；被更新的渐变打断时立即停止。
  Future<void> _fadeTo(double target) async {
    final generation = ++_fadeGeneration;
    final start = _player.volume;
    if ((start - target).abs() < 0.01) {
      await _player.setVolume(target);
      return;
    }

    final steps = _fadeDuration.inMilliseconds ~/ _fadeStep.inMilliseconds;
    for (var index = 1; index <= steps; index++) {
      if (generation != _fadeGeneration) {
        return;
      }
      final progress = index / steps;
      await _player.setVolume(start + (target - start) * progress);
    }
    if (generation == _fadeGeneration) {
      await _player.setVolume(target);
    }
  }

  void _broadcastPlaybackState([PlaybackEvent? event]) {
    LyricsDiagnostics.log('audio.state', {
      'playing': _player.playing,
      'state': _player.processingState.name,
      'posMs': position.inMilliseconds,
      'eventPosMs': event?.updatePosition.inMilliseconds,
      'eventTime': event?.updateTime.toIso8601String(),
      'durationMs': _player.duration?.inMilliseconds,
      'speed': _player.speed,
      'index': event?.currentIndex,
    });
    final showControls = _notificationControlsEnabled;
    playbackState.add(
      PlaybackState(
        controls: showControls
            ? [
                MediaControl.skipToPrevious,
                if (_player.playing) MediaControl.pause else MediaControl.play,
                MediaControl.skipToNext,
                _isFavorite ? _unfavoriteControl : _favoriteControl,
                _closeControl,
              ]
            : const <MediaControl>[],
        systemActions: showControls
            ? const {MediaAction.seek}
            : const <MediaAction>{},
        androidCompactActionIndices: showControls ? const [0, 1, 2] : null,
        processingState: switch (_player.processingState) {
          ProcessingState.idle => AudioProcessingState.idle,
          ProcessingState.loading => AudioProcessingState.loading,
          ProcessingState.buffering => AudioProcessingState.buffering,
          ProcessingState.ready => AudioProcessingState.ready,
          ProcessingState.completed => AudioProcessingState.completed,
        },
        playing: _player.playing,
        updatePosition: position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
        queueIndex: event?.currentIndex,
      ),
    );
  }
}
