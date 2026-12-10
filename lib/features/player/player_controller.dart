import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_handler_provider.dart';
import '../../core/audio/melo_audio_handler.dart';
import '../../core/cache/audio_cache_repository.dart';
import '../../core/diagnostics/lyrics_diagnostics.dart';
import '../../core/errors/melo_exception.dart';
import '../../core/logging/app_logger.dart';
import '../../core/network/http_headers.dart';
import '../../core/network/network_status.dart';
import '../history/listening_history_controller.dart';
import '../library/favorites_controller.dart';
import '../search/data/search_models.dart';
import '../search/data/search_platform.dart';
import '../settings/settings_controller.dart';
import 'data/lyrics/lyrics_repository.dart';
import 'data/playback_quality.dart';
import 'data/song_url_repository.dart';
import 'queue_models.dart';

export 'queue_models.dart' show PlayMode, QueueEntry, QueueTrack;

class PlayerState {
  const PlayerState({
    this.platform,
    this.track,
    this.playMode = PlayMode.shuffle,
    this.isLoading = false,
    this.isPlaying = false,
    this.duration,
    this.error,
    this.queue = const [],
    this.queueIndex = -1,
    this.queueSourceName = '',
    this.queueSourceId = '',
    this.isSwitchingQuality = false,
    this.isDiscovering = false,
  });

  final SearchPlatform? platform;
  final SearchSong? track;
  final PlayMode playMode;
  final bool isLoading;
  final bool isPlaying;
  final Duration? duration;
  final String? error;

  /// 当前播放队列；最后一项是队列末尾，第一项是队首。
  final List<QueueEntry> queue;

  /// 当前曲目在 [queue] 中的索引，空队列时为 -1。
  final int queueIndex;

  /// 队列来源文案，例如「最近播放」「搜索「晴天」」。
  final String queueSourceName;

  /// 队列来源标识，用于精确识别同一份歌单快照（例如「你的 REM」的日期与曲目指纹）。
  ///
  /// [queueSourceName] 只用于展示，跨天后同名队列无法区分；界面判断
  /// 「当前队列是否仍来自这份歌单」时应使用该标识。
  final String queueSourceId;

  /// 是否正在为当前歌曲切换音质。
  final bool isSwitchingQuality;

  /// 是否处于「随机推荐」的发现新歌模式。
  ///
  /// 该模式没有播放队列，只允许下一首；每次下一首都从推荐库随机挑选，
  /// 并在本次会话内避免重复。
  final bool isDiscovering;

  QueueEntry? get currentEntry {
    if (queueIndex < 0 || queueIndex >= queue.length) {
      return null;
    }
    return queue[queueIndex];
  }

  bool get hasQueue => currentEntry != null;

  bool get hasUpcoming => queueIndex >= 0 && queueIndex + 1 < queue.length;

  PlayerState copyWith({
    SearchPlatform? platform,
    SearchSong? track,
    PlayMode? playMode,
    bool? isLoading,
    bool? isPlaying,
    Duration? duration,
    String? error,
    bool clearError = false,
    List<QueueEntry>? queue,
    int? queueIndex,
    String? queueSourceName,
    String? queueSourceId,
    bool? isSwitchingQuality,
    bool? isDiscovering,
  }) {
    return PlayerState(
      platform: platform ?? this.platform,
      track: track ?? this.track,
      playMode: playMode ?? this.playMode,
      isLoading: isLoading ?? this.isLoading,
      isPlaying: isPlaying ?? this.isPlaying,
      duration: duration ?? this.duration,
      error: clearError ? null : (error ?? this.error),
      queue: queue ?? this.queue,
      queueIndex: queueIndex ?? this.queueIndex,
      queueSourceName: queueSourceName ?? this.queueSourceName,
      queueSourceId: queueSourceId ?? this.queueSourceId,
      isSwitchingQuality: isSwitchingQuality ?? this.isSwitchingQuality,
      isDiscovering: isDiscovering ?? this.isDiscovering,
    );
  }
}

class PlayerController extends Notifier<PlayerState> {
  /// 上一首：播放超过该位置时先回到开头。
  static const _previousRestartThreshold = Duration(seconds: 3);

  /// 随机历史栈上限，避免长时间随机播放后无限增长。
  static const _maxShuffleHistory = 50;

  /// 连续跳过不可播放歌曲的上限，避免整张歌单失效时反复请求。
  static const _maxSkipAttempts = 5;

  late final MeloAudioHandler _handler;
  StreamSubscription<PlaybackState>? _playbackSubscription;
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration?>? _durationSubscription;

  /// 高频播放位置。它不进入 [PlayerState]，避免每 200ms 复制状态触发全局重建。
  late ValueNotifier<Duration> _position;
  Duration _lastPosition = Duration.zero;

  /// 用户 seek 的目标位置。
  ///
  /// just_audio 在 seek 完成前后仍可能从位置流吐出旧位置；在这段时间内
  /// 忽略目标反方向上的采样，避免进度条先跳到目标又弹回旧位置。
  Duration? _seekTarget;
  bool _seekForward = true;
  Timer? _seekTargetTimer;

  final _random = Random();
  final _shuffleHistory = <int>[];

  /// 「随机推荐」本次会话已播放的歌曲，以及向歌曲池取下一首的回调。
  Future<QueueTrack?> Function(Set<String> exclude)? _fetchNextDiscoveryTrack;
  final Set<String> _discoveryPlayed = <String>{};

  var _disposed = false;
  var _nextQueueUid = 0;
  var _playToken = 0;
  var _completionHandled = false;

  /// 当前音源实际使用的音质；为空表示还没有加载成功的音源。
  PlaybackQuality? _activeQuality;

  /// 下一首预取窗口：剩余时长小于该值时开始换取直链与歌词。
  static const _prefetchWindow = Duration(seconds: 60);

  /// 已预取过的目标队列项 uid，避免位置流每次推进都重复请求。
  int? _prefetchedUid;

  /// 音质切换的序号，新的切歌或切换会让旧的切换失效。
  var _qualityToken = 0;

  /// 当前正在播放的这一轮，用于统计实际收听时长与完播/跳过。
  _PlaybackSession? _activeSession;
  Duration _lastSessionPosition = Duration.zero;

  /// 播放位置单次推进超过该值时视为拖动跳转，不计入收听时长。
  static const _maxPositionStep = Duration(seconds: 2);

  @override
  PlayerState build() {
    _handler = ref.watch(audioHandlerProvider);
    _position = ref.watch(playerPositionProvider);
    _lastPosition = _position.value;
    _handler.onSkipNext = () async {
      await next();
    };
    _handler.onSkipPrevious = () async {
      await previous();
    };
    _handler.onToggleFavorite = () async {
      final platform = state.platform;
      final track = state.track;
      if (platform == null || track == null) {
        return;
      }
      await ref
          .read(favoritesControllerProvider.notifier)
          .toggle((platform: platform, song: track));
    };

    _playbackSubscription = _handler.playbackState.listen((playback) {
      if (_disposed) {
        return;
      }

      final completed =
          playback.processingState == AudioProcessingState.completed;
      if (completed && !_completionHandled) {
        _completionHandled = true;
        _settleSession(completedNaturally: true);
        unawaited(next(fromCompletion: true));
      } else if (!completed) {
        _completionHandled = false;
      }

      final loading =
          playback.processingState == AudioProcessingState.loading ||
          playback.processingState == AudioProcessingState.buffering;
      final settled =
          playback.processingState == AudioProcessingState.ready ||
          playback.processingState == AudioProcessingState.completed ||
          playback.processingState == AudioProcessingState.idle;
      state = state.copyWith(
        isPlaying: playback.playing,
        isLoading: loading ? true : (settled ? false : state.isLoading),
      );
    });

    _positionSubscription = _handler.positionStream.listen((position) {
      if (_disposed || state.track == null) {
        return;
      }
      final target = _seekTarget;
      if (target != null) {
        // seek 完成前的位置流可能仍是旧进度；只忽略目标反方向上的采样。
        const tolerance = Duration(milliseconds: 100);
        final stale = _seekForward
            ? position < target - tolerance
            : position > target + tolerance;
        if (stale) {
          LyricsDiagnostics.log('pos.stream.ignore', {
            'posMs': position.inMilliseconds,
            'targetMs': target.inMilliseconds,
            'forward': _seekForward,
          });
          return;
        }
        _clearSeekTarget();
      }
      LyricsDiagnostics.trace('pos.stream', {
        'posMs': position.inMilliseconds,
      });
      _accumulateListening(position);
      _setPosition(position);
      _maybePrefetchNext(position);
    });

    _durationSubscription = _handler.durationStream.listen((duration) {
      if (_disposed || duration == null || duration.inMilliseconds <= 0) {
        return;
      }
      state = state.copyWith(duration: duration);
    });

    ref.onDispose(() {
      _disposed = true;
      _seekTargetTimer?.cancel();
      _handler.onSkipNext = null;
      _handler.onSkipPrevious = null;
      _handler.onToggleFavorite = null;
      _playbackSubscription?.cancel();
      _positionSubscription?.cancel();
      _durationSubscription?.cancel();
    });

    // 设置页切换播放模式时同步到播放器，且不清空队列。
    ref.listen(
      settingsControllerProvider.select((settings) => settings.playMode),
      (previous, next) {
        if (state.playMode == next) {
          return;
        }
        _shuffleHistory.clear();
        state = state.copyWith(playMode: next);
      },
    );

    // 淡入淡出开关实时同步给音频处理器。
    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.fadeInOutEnabled,
      ),
      (previous, next) => _handler.setFadeInOutEnabled(next),
    );

    // 收藏状态变化时刷新通知栏的心形按钮。
    ref.listen(favoritesControllerProvider, (previous, next) {
      _syncFavoriteState();
    });

    final settings = ref.read(settingsControllerProvider);
    _handler.setFadeInOutEnabled(settings.fadeInOutEnabled);

    // 「跟随上一次」沿用上次退出时的模式，固定模式则直接覆盖。
    return PlayerState(
      playMode: settings.defaultPlayMode.fixedMode ?? settings.playMode,
    );
  }

  /// 把当前曲目的收藏状态同步给音频处理器，用于刷新通知栏心形按钮。
  void _syncFavoriteState() {
    final platform = state.platform;
    final track = state.track;
    _handler.setFavorite(
      platform != null &&
          track != null &&
          ref.read(favoritesControllerProvider).contains(platform, track.id),
    );
  }

  /// 以单曲队列开始播放；保留给旧调用方。
  Future<bool> play({
    required SearchPlatform platform,
    required SearchSong song,
  }) {
    if (state.track?.id == song.id &&
        state.platform == platform &&
        state.isPlaying) {
      return Future.value(true);
    }
    return playQueue(
      tracks: [(platform: platform, song: song)],
      sourceName: '单曲播放',
    );
  }

  /// 用给定列表替换当前队列，并从 [startIndex] 开始播放。
  Future<bool> playQueue({
    required List<QueueTrack> tracks,
    int startIndex = 0,
    required String sourceName,
    String sourceId = '',
  }) async {
    if (tracks.isEmpty) {
      return false;
    }

    final index = startIndex < 0
        ? 0
        : (startIndex >= tracks.length ? tracks.length - 1 : startIndex);
    final entries = <QueueEntry>[
      for (final track in tracks)
        QueueEntry(uid: _nextQueueUid++, track: track),
    ];
    final entry = entries[index];

    final started = await _startEntry(
      entry,
      commit: () {
        _shuffleHistory.clear();
        _fetchNextDiscoveryTrack = null;
        _discoveryPlayed.clear();
        state = state.copyWith(
          queue: entries,
          queueIndex: index,
          queueSourceName: sourceName,
          queueSourceId: sourceId,
          platform: entry.platform,
          track: entry.song,
          duration: entry.song.duration,
          isDiscovering: false,
        );
      },
    );
    if (started) {
      ref.read(playerPageOpenRequestProvider.notifier).request();
    }
    return started;
  }

  /// 进入「随机推荐」的发现新歌模式。
  ///
  /// 不建立播放队列，只播放 [seed]；之后的下一首通过 [fetchNext] 从共享
  /// 歌曲池获取，本次会话内不重复。
  Future<bool> playDiscovery({
    required QueueTrack seed,
    required Future<QueueTrack?> Function(Set<String> exclude) fetchNext,
  }) async {
    final started = await _startDiscoveryTrack(
      seed,
      onCommit: () {
        _fetchNextDiscoveryTrack = fetchNext;
        _discoveryPlayed
          ..clear()
          ..add(_trackKey(seed));
        _shuffleHistory.clear();
      },
    );
    if (started) {
      ref.read(playerPageOpenRequestProvider.notifier).request();
    }
    return started;
  }

  /// 播放队列中的指定项，保留当前队列。
  Future<bool> playQueueIndex(int index) => _playIndex(index);

  /// 把歌曲追加到当前队列末尾，不改变正在播放的曲目。
  ///
  /// 用于「播放全部」先播已加载页、剩余歌曲在后台加载完成后继续补齐队列。
  void appendToQueue(List<QueueTrack> tracks) {
    if (tracks.isEmpty || !state.hasQueue || state.isDiscovering) {
      return;
    }
    final entries = [
      for (final track in tracks)
        QueueEntry(uid: _nextQueueUid++, track: track),
    ];
    state = state.copyWith(queue: [...state.queue, ...entries]);
  }

  /// 下一首；[fromCompletion] 为 true 时表示由自然播放结束触发。
  Future<bool> next({bool fromCompletion = false}) async {
    if (!state.hasQueue) {
      return false;
    }

    if (state.isDiscovering) {
      // 推荐的歌曲同样可能无法播放，连续尝试几首，避免播放直接停住。
      for (var attempt = 0; attempt < 3; attempt++) {
        final track = await _nextDiscoveryTrack();
        if (track == null) {
          return false;
        }
        if (await _startDiscoveryTrack(track)) {
          return true;
        }
      }
      return false;
    }

    if (state.playMode == PlayMode.singleLoop && fromCompletion) {
      return _restartCurrent();
    }

    // 目标歌曲可能因 VIP 权限等原因无法播放：继续尝试后续歌曲，
    // 而不是把无法播放的封面留在播放器里并阻塞整个队列。
    final queue = state.queue;
    final currentIndex = state.queueIndex;
    final attempted = <int>{};
    var fromIndex = currentIndex;
    var draws = 0;

    while (true) {
      final target = nextQueueIndex(
        currentIndex: fromIndex,
        length: queue.length,
        mode: state.playMode,
        fromCompletion: fromCompletion,
        random: _random,
      );
      if (target == null) {
        return false;
      }
      // 顺序播放绕回原曲说明其余歌曲都不可播放；随机模式只是抽到了原曲，
      // 继续重抽其它候选。
      if (target == currentIndex) {
        if (state.playMode != PlayMode.shuffle) {
          return attempted.isEmpty ? _restartCurrent() : false;
        }
        if (++draws > queue.length * 4) {
          return false;
        }
        fromIndex = target;
        continue;
      }
      if (attempted.contains(target)) {
        // 随机模式可能重复抽到已试过的歌曲，限制重抽次数。
        if (++draws > queue.length * 4) {
          return false;
        }
        fromIndex = target;
        continue;
      }
      draws = 0;
      attempted.add(target);

      final started = await _playIndex(target);
      if (started) {
        return true;
      }
      fromIndex = target;
      if (attempted.length >= queue.length - 1 ||
          attempted.length >= _maxSkipAttempts) {
        return false;
      }
    }
  }

  /// 上一首；播放超过 3 秒时先回到当前曲开头。
  ///
  /// 「发现新歌」模式只允许下一首，因此直接忽略。
  Future<bool> previous() async {
    if (!state.hasQueue || state.isDiscovering) {
      return false;
    }

    if (_lastPosition > _previousRestartThreshold) {
      await _handler.seek(Duration.zero);
      _setPosition(Duration.zero);
      return true;
    }

    final historyLast = _shuffleHistory.isEmpty ? null : _shuffleHistory.last;
    final target = previousQueueIndex(
      currentIndex: state.queueIndex,
      length: state.queue.length,
      mode: state.playMode,
      shuffleHistoryLast: historyLast,
    );
    if (target == null) {
      return false;
    }
    if (target == state.queueIndex) {
      return _restartCurrent();
    }

    final usedHistory =
        state.playMode == PlayMode.shuffle &&
        historyLast != null &&
        historyLast >= 0 &&
        historyLast < state.queue.length &&
        target == historyLast;
    final started = await _playIndex(target, pushShuffleHistory: false);
    if (started && usedHistory) {
      _shuffleHistory.removeLast();
    }
    return started;
  }

  void setPlayMode(PlayMode mode) {
    if (state.playMode == mode) {
      return;
    }
    _shuffleHistory.clear();
    state = state.copyWith(playMode: mode);
    ref.read(settingsControllerProvider.notifier).setPlayMode(mode);
  }

  /// 随机 → 列表循环 → 单曲循环。
  void cyclePlayMode() => setPlayMode(state.playMode.next);

  /// 移除当前曲之后的某一项。
  void removeQueueAt(int index) {
    if (index <= state.queueIndex || index < 0 || index >= state.queue.length) {
      return;
    }
    final queue = [...state.queue]..removeAt(index);
    _shuffleHistory.clear();
    state = state.copyWith(queue: queue);
  }

  /// 重排当前曲之前或之后的项，索引语义与 `ReorderableListView.onReorderItem` 一致。
  void reorderQueue(int oldIndex, int newIndex) {
    final queue = reorderQueueSection(
      items: state.queue,
      currentIndex: state.queueIndex,
      oldIndex: oldIndex,
      newIndex: newIndex,
    );
    if (identical(queue, state.queue)) {
      return;
    }
    _shuffleHistory.clear();
    state = state.copyWith(queue: queue);
  }

  /// 清空队列，只保留当前正在播放的歌曲。
  void clearQueue() {
    if (!state.hasQueue) {
      return;
    }
    final current = state.queue[state.queueIndex];
    _shuffleHistory.clear();
    state = state.copyWith(queue: [current], queueIndex: 0);
  }

  Future<bool> togglePlay() async {
    if (state.track == null || state.isLoading) {
      return false;
    }

    if (state.isPlaying) {
      await _handler.pause();
      state = state.copyWith(isPlaying: false);
      return true;
    }

    if (_handler.playbackState.value.processingState ==
        AudioProcessingState.completed) {
      await _handler.seek(Duration.zero);
    }
    await _handler.play();
    state = state.copyWith(isPlaying: true, clearError: true);
    return true;
  }

  Future<void> seek(Duration position) async {
    if (state.track == null) {
      return;
    }
    LyricsDiagnostics.key('seek.request', {
      'targetMs': position.inMilliseconds,
      'lastMs': _lastPosition.inMilliseconds,
      'track': state.track?.title,
    });
    _armSeekTarget(position);
    try {
      await _handler.seek(position);
      LyricsDiagnostics.key('seek.done', {
        'targetMs': position.inMilliseconds,
        'playerPosMs': _handler.position.inMilliseconds,
      });
    } catch (error) {
      LyricsDiagnostics.key('seek.error', {
        'targetMs': position.inMilliseconds,
        'error': '$error',
      });
      _clearSeekTarget();
      rethrow;
    }
    if (!_disposed) {
      // 位置流可能还没有追上目标，这里先把 UI 位置推到目标，避免进度条回弹。
      _setPosition(position);
    }
  }

  /// 记录 seek 目标；超时后自动解除，避免位置流始终不追上时卡死。
  void _armSeekTarget(Duration target) {
    _seekTarget = target;
    _seekForward = target >= _lastPosition;
    LyricsDiagnostics.log('seek.arm', {
      'targetMs': target.inMilliseconds,
      'lastMs': _lastPosition.inMilliseconds,
      'forward': _seekForward,
    });
    _seekTargetTimer?.cancel();
    _seekTargetTimer = Timer(const Duration(seconds: 2), () {
      _seekTarget = null;
      _seekTargetTimer = null;
      LyricsDiagnostics.key('seek.timeout', {
        'targetMs': target.inMilliseconds,
      });
    });
  }

  void _clearSeekTarget() {
    if (_seekTarget != null) {
      LyricsDiagnostics.log('seek.clear', {
        'targetMs': _seekTarget!.inMilliseconds,
      });
    }
    _seekTarget = null;
    _seekTargetTimer?.cancel();
    _seekTargetTimer = null;
  }

  /// 更新位置广播；内部同时记录最近位置，供「上一首回开头」等逻辑使用。
  void _setPosition(Duration position) {
    LyricsDiagnostics.trace('pos.set', {
      'posMs': position.inMilliseconds,
      'lastMs': _lastPosition.inMilliseconds,
    });
    _lastPosition = position;
    _position.value = position;
  }

  /// 供歌词页逐帧采样的实时位置。
  ///
  /// 位置流约 5Hz，逐字扫光需要帧级时间；这里直接读播放器 getter，
  /// 由歌词页的 Ticker 每帧采样，和 applemusic-like-lyrics 的逐帧推送一致。
  Duration get livePosition => _handler.position;

  Future<bool> _playIndex(int index, {bool pushShuffleHistory = true}) async {
    final queue = state.queue;
    if (index < 0 || index >= queue.length) {
      return false;
    }

    final entry = queue[index];
    if (index == state.queueIndex &&
        state.track != null &&
        state.error == null) {
      if (state.isPlaying || state.isLoading) {
        return true;
      }
      return _resumeCurrent();
    }

    return _startEntry(
      entry,
      commit: () {
        if (pushShuffleHistory &&
            state.playMode == PlayMode.shuffle &&
            state.queueIndex >= 0) {
          _shuffleHistory.add(state.queueIndex);
          if (_shuffleHistory.length > _maxShuffleHistory) {
            _shuffleHistory.removeAt(0);
          }
        }
        state = state.copyWith(
          queueIndex: index,
          platform: entry.platform,
          track: entry.song,
          duration: entry.song.duration,
        );
      },
    );
  }

  /// 用单曲替换队列并播放，保持「发现新歌」模式。
  Future<bool> _startDiscoveryTrack(
    QueueTrack track, {
    VoidCallback? onCommit,
  }) {
    final entry = QueueEntry(uid: _nextQueueUid++, track: track);
    return _startEntry(
      entry,
      commit: () {
        onCommit?.call();
        state = state.copyWith(
          queue: [entry],
          queueIndex: 0,
          queueSourceName: '随机推荐',
          queueSourceId: '',
          platform: entry.platform,
          track: entry.song,
          duration: entry.song.duration,
          isDiscovering: true,
        );
      },
    );
  }

  /// 从共享歌曲池取下一首；没有更多可听的歌时返回 null。
  Future<QueueTrack?> _nextDiscoveryTrack() async {
    final fetchNext = _fetchNextDiscoveryTrack;
    if (fetchNext == null) {
      return null;
    }

    final current = state.platform != null && state.track != null
        ? '${state.platform!.serverKey}:${state.track!.id}'
        : null;
    final exclude = <String>{..._discoveryPlayed, ?current};

    try {
      final track = await fetchNext(exclude);
      if (track == null) {
        return null;
      }
      _discoveryPlayed.add(_trackKey(track));
      return track;
    } catch (_) {
      // 加载失败时结束发现新歌模式，避免播放器停在未知状态。
      return null;
    }
  }

  static String _trackKey(QueueTrack track) =>
      '${track.platform.serverKey}:${track.song.id}';

  /// 加载并起播 [entry]。
  ///
  /// 只有音源真正准备好后才执行 [commit] 更新播放器界面；换取直链失败
  /// （例如 VIP 权限不足）时保持上一首的封面与信息，不会让无法播放的
  /// 歌曲先占据播放器。
  Future<bool> _startEntry(
    QueueEntry entry, {
    required VoidCallback commit,
  }) async {
    final token = ++_playToken;
    _clearSeekTarget();
    _prefetchedUid = null;
    final previousQuality = _activeQuality;
    final previousCompletionHandled = _completionHandled;
    // 新曲起播后，之前还在准备中的音质切换自动失效。
    _qualityToken++;
    _activeQuality = null;
    _setQualitySwitching(false);
    // 在新曲真正进入 loading/ready 之前，抑制上一曲遗留的 completed 事件。
    _completionHandled = true;

    // 还没有任何歌曲时给出加载反馈；已有歌曲时保持当前界面不变，
    // 直到新音源可用后再一次性提交。
    if (state.track == null) {
      state = state.copyWith(isLoading: true, clearError: true);
    }

    // 歌词与音频并行获取，进入歌词页时可以直接命中缓存。
    ref
        .read(lyricsRepositoryProvider)
        .fetch(platform: entry.platform, song: entry.song)
        .ignore();

    final requestedQuality = entry.platform == SearchPlatform.podcast
        ? PlaybackQuality.standard
        : ref.read(playbackQualityProvider);
    final audioCache = ref.read(audioCacheRepositoryProvider);
    // 酷狗 CDN 的响应头与分段行为会让本地缓存代理无法稳定起播，先直接
    // 走 CDN；其它平台继续使用边播边存。
    final useCache = entry.platform != SearchPlatform.kugou;

    // 1. 精确命中缓存：直接读本地文件，不访问网络。
    CachedAudio? cached;
    if (useCache) {
      try {
        cached = await audioCache.find(
          platform: entry.platform.serverKey,
          songId: _cacheSongId(entry.song),
          quality: requestedQuality.name,
        );
      } catch (error, stackTrace) {
        appLogger.e('查询音频缓存失败', error: error, stackTrace: stackTrace);
      }
      if (token != _playToken) {
        return false;
      }
      if (cached != null) {
        final quality = await _playCached(entry, cached);
        if (token != _playToken) {
          return false;
        }
        if (quality != null) {
          _commitStart(entry, quality, requestedQuality, commit);
          return true;
        }
      }
    }

    try {
      final info = await ref
          .read(songUrlRepositoryProvider)
          .resolve(
            platform: entry.platform,
            song: entry.song,
            quality: requestedQuality,
          );
      if (token != _playToken) {
        return false;
      }

      final resolvedQuality =
          PlaybackQuality.fromParam(entry.platform, info.quality) ??
          requestedQuality;

      File? cacheFile;
      if (useCache) {
        try {
          cacheFile = await audioCache.fileFor(
            platform: entry.platform.serverKey,
            songId: _cacheSongId(entry.song),
            quality: resolvedQuality.name,
            format: info.format,
            url: info.url,
          );
        } catch (error, stackTrace) {
          appLogger.e('准备音频缓存失败', error: error, stackTrace: stackTrace);
        }
      }
      if (token != _playToken) {
        return false;
      }

      final cacheFileForPlayback = cacheFile;
      await _handler.playRemote(
        uri: Uri.parse(info.url),
        headers: info.headers,
        cacheFile: cacheFileForPlayback,
        preferDirect: !useCache,
        onCacheReady: cacheFileForPlayback == null
            ? null
            : () {
                unawaited(() async {
                  await audioCache.register(
                    platform: entry.platform.serverKey,
                    songId: _cacheSongId(entry.song),
                    quality: resolvedQuality.name,
                    file: cacheFileForPlayback,
                    format: info.format,
                  );
                  final limitMb = ref
                      .read(settingsControllerProvider)
                      .cacheLimitMb;
                  if (limitMb > 0) {
                    await audioCache.trimToLimit(limitMb * 1024 * 1024);
                  }
                }());
              },
        item: _mediaItemFor(entry),
      );
      if (token != _playToken) {
        return false;
      }

      _commitStart(entry, resolvedQuality, requestedQuality, commit);
      return true;
    } catch (error) {
      if (token != _playToken) {
        return false;
      }

      // 2. 在线换取直链失败（断网 / 账号不可用）时，回退到任意已缓存音质。
      CachedAudio? fallback;
      try {
        fallback = await audioCache.findAny(
          platform: entry.platform.serverKey,
          songId: _cacheSongId(entry.song),
        );
      } catch (error, stackTrace) {
        appLogger.e('查询音频缓存失败', error: error, stackTrace: stackTrace);
      }
      if (token != _playToken) {
        return false;
      }
      if (fallback != null) {
        final quality = await _playCached(entry, fallback);
        if (token != _playToken) {
          return false;
        }
        if (quality != null) {
          _commitStart(entry, quality, requestedQuality, commit);
          return true;
        }
      }

      final message = switch (error) {
        MeloException() => error.message,
        _ => '获取播放地址失败',
      };
      // 起播失败：播放器继续停留在上一首，只把失败原因交给调用方提示。
      _activeQuality = previousQuality;
      _completionHandled = previousCompletionHandled;
      final playback = _handler.playbackState.value;
      state = state.copyWith(
        isLoading: false,
        isPlaying:
            playback.playing &&
            playback.processingState != AudioProcessingState.completed,
        error: message,
      );
      return false;
    }
  }

  /// 音源已就绪：提交新的队列 / 曲目，并刷新播放状态。
  void _commitStart(
    QueueEntry entry,
    PlaybackQuality quality,
    PlaybackQuality requested,
    VoidCallback commit,
  ) {
    commit();
    _activeQuality = quality;
    state = state.copyWith(isLoading: false, isPlaying: true, clearError: true);
    _setPosition(Duration.zero);
    _syncFavoriteState();
    _recordPlay(entry);
    _applyQualityAfterStart(entry, requested);
  }

  Future<PlaybackQuality?> _playCached(
    QueueEntry entry,
    CachedAudio cached,
  ) async {
    final audioCache = ref.read(audioCacheRepositoryProvider);
    audioCache.markActive(cached);
    try {
      await _handler.playLocal(file: cached.file, item: _mediaItemFor(entry));
      return PlaybackQuality.fromName(cached.quality);
    } catch (error, stackTrace) {
      appLogger.e('播放本地缓存失败', error: error, stackTrace: stackTrace);
      await audioCache.remove(cached);
      return null;
    }
  }

  /// 起播期间用户改了音质时，加载完成后立即补一次切换。
  ///
  /// 这里比较的是「用户请求的音质」而不是实际命中音质，避免服务端回退后
  /// 反复触发切换。
  void _applyQualityAfterStart(QueueEntry entry, PlaybackQuality requested) {
    if (entry.platform == SearchPlatform.podcast) {
      return;
    }
    final latest = ref.read(playbackQualityProvider);
    if (latest == requested || state.currentEntry?.uid != entry.uid) {
      return;
    }
    unawaited(changeQuality(latest));
  }

  /// 立即切换当前歌曲的音质。
  ///
  /// 新音源先在后台准备，准备好之后才替换当前音频，并从原进度继续播放。
  /// 切换失败时保持原音源继续播放；没有可切换的音源时只更新设置，
  /// 等下一次起播生效。
  Future<bool> changeQuality(PlaybackQuality quality) async {
    ref.read(settingsControllerProvider.notifier).setPlaybackQuality(quality);

    final entry = state.currentEntry;
    if (entry == null || _activeQuality == null) {
      return true;
    }
    // 播客只有上传时的原始音频，没有可切换的音质档位。
    if (entry.platform == SearchPlatform.podcast) {
      return true;
    }

    final token = ++_qualityToken;
    // 目标就是当前音源：取消可能还在准备中的切换。
    if (_activeQuality == quality) {
      _setQualitySwitching(false);
      return true;
    }

    _setQualitySwitching(true);
    final audioCache = ref.read(audioCacheRepositoryProvider);

    var cancelled = false;
    bool isCurrent() {
      return !cancelled &&
          token == _qualityToken &&
          state.currentEntry?.uid == entry.uid;
    }

    try {
      CachedAudio? cached;
      try {
        cached = await audioCache.find(
          platform: entry.platform.serverKey,
          songId: _cacheSongId(entry.song),
          quality: quality.name,
        );
      } catch (error, stackTrace) {
        appLogger.e('查询音频缓存失败', error: error, stackTrace: stackTrace);
      }
      if (!isCurrent()) {
        return true;
      }

      if (cached != null) {
        try {
          final switched = await _handler
              .switchLocal(
                file: cached.file,
                resume: () => state.isPlaying,
                shouldApply: isCurrent,
              )
              .timeout(
                const Duration(seconds: 20),
                onTimeout: () {
                  cancelled = true;
                  appLogger.e('切换本地缓存音质超时');
                  return false;
                },
              );
          if (!switched) {
            return !cancelled;
          }
          audioCache.markActive(cached);
          _activeQuality = PlaybackQuality.fromName(cached.quality);
          state = state.copyWith(clearError: true);
          return true;
        } catch (error, stackTrace) {
          appLogger.e('切换本地缓存音质失败', error: error, stackTrace: stackTrace);
          // 本地文件损坏时移除索引，继续尝试在线换取。
          await audioCache.remove(cached);
          if (!isCurrent()) {
            return true;
          }
        }
      }

      // 立即切换不写入边播边存缓存：新音源从歌曲中间开始，交给下一次
      // 完整播放时再缓存，避免切换失败留下半成品文件。
      try {
        final info = await ref
            .read(songUrlRepositoryProvider)
            .resolve(
              platform: entry.platform,
              song: entry.song,
              quality: quality,
            );
        if (!isCurrent()) {
          return true;
        }

        final switched = await _handler
            .switchRemote(
              uri: Uri.parse(info.url),
              headers: info.headers,
              resume: () => state.isPlaying,
              shouldApply: isCurrent,
            )
            .timeout(
              const Duration(seconds: 40),
              onTimeout: () {
                cancelled = true;
                appLogger.e('切换音质超时');
                return false;
              },
            );
        if (!switched) {
          return !cancelled;
        }

        _activeQuality =
            PlaybackQuality.fromParam(entry.platform, info.quality) ?? quality;
        state = state.copyWith(clearError: true);
        return true;
      } catch (error, stackTrace) {
        appLogger.e('切换音质失败', error: error, stackTrace: stackTrace);
        return !isCurrent();
      }
    } finally {
      if (token == _qualityToken) {
        _setQualitySwitching(false);
      }
    }
  }

  void _setQualitySwitching(bool value) {
    if (state.isSwitchingQuality == value) {
      return;
    }
    state = state.copyWith(isSwitchingQuality: value);
  }

  MediaItem _mediaItemFor(QueueEntry entry) {
    final cover = entry.song.coverUrl;
    return MediaItem(
      id: '${entry.platform.serverKey}:${entry.song.id}',
      title: entry.song.title,
      artist: entry.song.artist,
      album: entry.song.album,
      duration: entry.song.duration,
      artUri: cover == null || cover.isEmpty ? null : Uri.tryParse(cover),
      // 播客封面来自对象存储，不需要网易云防盗链 Referer。
      artHeaders: entry.platform == SearchPlatform.podcast
          ? null
          : coverImageHeaders,
    );
  }

  /// 播客音频可能被后台替换，使用 URL 指纹作为缓存键，避免继续命中旧文件。
  String _cacheSongId(SearchSong song) {
    final raw = song.extras['cacheKey'];
    if (raw is String && raw.isNotEmpty) {
      return raw;
    }
    return song.id;
  }

  void _recordPlay(QueueEntry entry) {
    // 上一轮在新曲真正起播后才结算，起播失败时仍保留原来的收听会话。
    _settleSession();
    _beginSession(entry);
    unawaited(
      ref
          .read(listeningHistoryControllerProvider.notifier)
          .record(platform: entry.platform, song: entry.song),
    );
  }

  /// 开始统计新一曲的收听行为。
  void _beginSession(QueueEntry entry) {
    _activeSession = _PlaybackSession(
      platform: entry.platform,
      song: entry.song,
      duration: entry.song.duration,
      startedAt: DateTime.now(),
      source: state.queueSourceName,
    );
    _lastSessionPosition = Duration.zero;
  }

  /// 只累计播放位置的正常推进，拖动跳转造成的大跨度增量会被忽略。
  void _accumulateListening(Duration position) {
    final session = _activeSession;
    if (session == null) {
      return;
    }

    final step = position - _lastSessionPosition;
    if (step > Duration.zero && step <= _maxPositionStep) {
      session.listenedMs += step.inMilliseconds;
    }
    _lastSessionPosition = position;
  }

  /// 播放接近尾声时，在 Wi-Fi 下提前换取下一首的直链与歌词。
  ///
  /// 只处理列表循环：随机模式的下一首在点击时才确定，提前取会浪费请求。
  void _maybePrefetchNext(Duration position) {
    if (_disposed ||
        state.isDiscovering ||
        state.isLoading ||
        !state.isPlaying) {
      return;
    }
    if (state.playMode != PlayMode.listLoop) {
      return;
    }

    final duration = state.duration;
    if (duration == null || duration <= Duration.zero) {
      return;
    }
    final remaining = duration - position;
    if (remaining <= Duration.zero || remaining > _prefetchWindow) {
      return;
    }

    // 只有进入预取窗口后才读取设置与网络状态，避免整首歌反复读取。
    if (!ref.read(settingsControllerProvider).prefetchNextTrack) {
      return;
    }
    if (ref.read(currentNetworkTypeProvider) != NetworkType.wifi) {
      return;
    }

    final queue = state.queue;
    final current = state.queueIndex;
    if (current < 0 || queue.length <= 1) {
      return;
    }
    final target = queue[(current + 1) % queue.length];
    if (target.uid == _prefetchedUid) {
      return;
    }
    _prefetchedUid = target.uid;
    unawaited(_prefetch(target));
  }

  Future<void> _prefetch(QueueEntry entry) async {
    final quality = entry.platform == SearchPlatform.podcast
        ? PlaybackQuality.standard
        : ref.read(playbackQualityProvider);

    // 歌词与直链并行预取；失败都不影响当前播放。
    unawaited(
      ref
          .read(lyricsRepositoryProvider)
          .fetch(platform: entry.platform, song: entry.song)
          .then<void>((_) {}, onError: (Object _) {}),
    );

    try {
      await ref
          .read(songUrlRepositoryProvider)
          .resolve(
            platform: entry.platform,
            song: entry.song,
            quality: quality,
          );
    } catch (_) {
      // 真正切歌时会重新请求，并在失败时给出用户可见的提示。
    }
  }

  /// 结算当前播放：写入实际收听时长，并按收听比例判断完播或跳过。
  ///
  /// [completedNaturally] 为 true 表示由音频自然播完触发。
  void _settleSession({bool completedNaturally = false}) {
    final session = _activeSession;
    if (session == null) {
      return;
    }
    _activeSession = null;
    _lastSessionPosition = Duration.zero;

    final durationMs = session.duration.inMilliseconds;
    final listenedMs = session.listenedMs;
    final completed =
        completedNaturally ||
        (durationMs > 0 && listenedMs >= durationMs * 0.9);
    final skipped =
        !completed && durationMs > 0 && listenedMs < durationMs * 0.4;

    unawaited(
      ref
          .read(listeningHistoryControllerProvider.notifier)
          .recordListening(
            platform: session.platform,
            songId: session.song.id,
            startedAt: session.startedAt,
            listened: Duration(milliseconds: listenedMs),
            completed: completed,
            skipped: skipped,
            source: session.source,
          ),
    );
  }

  Future<bool> _resumeCurrent() async {
    if (_handler.playbackState.value.processingState ==
        AudioProcessingState.completed) {
      _clearSeekTarget();
      await _handler.seek(Duration.zero);
      _setPosition(Duration.zero);
    }
    await _handler.play();
    state = state.copyWith(isPlaying: true, clearError: true);
    return true;
  }

  Future<bool> _restartCurrent() async {
    if (state.track == null) {
      return false;
    }
    _clearSeekTarget();
    await _handler.seek(Duration.zero);
    await _handler.play();
    state = state.copyWith(isPlaying: true, clearError: true);
    _setPosition(Duration.zero);
    return true;
  }
}

/// 高频播放位置。
///
/// just_audio 的 positionStream 约 5Hz。位置如果写回 [PlayerState]，所有
/// 依赖播放状态的界面都会被高频重建；这里改为独立广播，进度类界面只在
/// 需要位置的小范围内消费。
final playerPositionProvider = Provider<ValueNotifier<Duration>>((ref) {
  final notifier = ValueNotifier<Duration>(Duration.zero);
  ref.onDispose(notifier.dispose);
  return notifier;
});

final playerControllerProvider =
    NotifierProvider<PlayerController, PlayerState>(PlayerController.new);

/// 用户主动起播歌曲后的跳转请求。
///
/// 自动切歌、通知栏控制与队列内切歌不会递增；是否真正打开播放页
/// 由「播放歌曲时进入播放页」设置决定。
final playerPageOpenRequestProvider =
    NotifierProvider<PlayerPageOpenRequest, int>(PlayerPageOpenRequest.new);

class PlayerPageOpenRequest extends Notifier<int> {
  @override
  int build() => 0;

  /// 递增一次，通知界面层按设置打开播放页。
  void request() => state++;
}

/// 一轮播放的统计上下文，在切歌或播完时结算。
class _PlaybackSession {
  _PlaybackSession({
    required this.platform,
    required this.song,
    required this.duration,
    required this.startedAt,
    required this.source,
  });

  final SearchPlatform platform;
  final SearchSong song;
  final Duration duration;

  /// 本轮开始播放的时间与来源（用于 play_events）。
  final DateTime startedAt;
  final String source;

  /// 实际收听的累计毫秒数。
  int listenedMs = 0;
}
