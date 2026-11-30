import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../history/listening_history_controller.dart';
import 'data/listening_stats/listening_stats_models.dart';
import 'data/listening_stats/listening_stats_repository.dart';

/// 播放结算可能连续触发（切歌、播完），合并成一次聚合，
/// 避免在转场动画期间做整年数据的重算。
const _refreshDebounce = Duration(milliseconds: 1200);

/// 真实收听数据聚合。
///
/// 监听历史写入版本号，每次播放记录落库后重新从数据库聚合，
/// 保证首页卡片与统计页不会停留在旧数字。
final listeningStatsProvider = FutureProvider<ListeningStatsSnapshot>((
  ref,
) async {
  final revision = ref.watch(listeningDataRevisionProvider);
  if (revision > 0) {
    final completer = Completer<void>();
    final timer = Timer(_refreshDebounce, completer.complete);
    ref.onDispose(timer.cancel);
    await completer.future;
  }
  return ref.watch(listeningStatsRepositoryProvider).load();
});
