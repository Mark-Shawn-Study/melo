import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/audio/audio_handler_provider.dart';

/// 睡眠定时器状态。
///
/// 只维护倒计时：到点后暂停播放并自动复位。
class SleepTimerState {
  const SleepTimerState({
    this.endAt,
    this.duration = Duration.zero,
    this.remaining = Duration.zero,
  });

  /// 结束时间；为 null 表示未开启。
  final DateTime? endAt;

  /// 本次定时选择的总时长。
  final Duration duration;

  /// 剩余时间，由控制器每秒刷新。
  final Duration remaining;

  bool get isActive => endAt != null;
}

class SleepTimerController extends Notifier<SleepTimerState> {
  Timer? _ticker;

  @override
  SleepTimerState build() {
    ref.onDispose(() {
      _ticker?.cancel();
      _ticker = null;
    });
    return const SleepTimerState();
  }

  /// 以指定时长开始或重新开始倒计时。
  void start(Duration duration) {
    if (duration <= Duration.zero) {
      cancel();
      return;
    }
    _ticker?.cancel();
    state = SleepTimerState(
      endAt: DateTime.now().add(duration),
      duration: duration,
      remaining: duration,
    );
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  /// 取消倒计时；到点暂停后也会自动回到未开启状态。
  void cancel() {
    _ticker?.cancel();
    _ticker = null;
    state = const SleepTimerState();
  }

  void _tick() {
    final endAt = state.endAt;
    if (endAt == null) {
      _ticker?.cancel();
      _ticker = null;
      return;
    }
    final remaining = endAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      _ticker?.cancel();
      _ticker = null;
      state = const SleepTimerState();
      unawaited(ref.read(audioHandlerProvider).pause());
      return;
    }
    state = SleepTimerState(
      endAt: endAt,
      duration: state.duration,
      remaining: remaining,
    );
  }
}

final sleepTimerControllerProvider =
    NotifierProvider<SleepTimerController, SleepTimerState>(
      SleepTimerController.new,
    );
