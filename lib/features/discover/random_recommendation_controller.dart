import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/melo_auth_controller.dart';
import '../player/player_controller.dart';
import 'data/recommendation/pool_recommendation.dart';
import 'data/recommendation/pool_recommendation_repository.dart';

/// 首页「随机推荐」：登录后从共享歌曲池随机取一首其他人推荐的歌。
///
/// 尽量避开当前正在播放的歌曲；未登录或推荐池为空时返回 null。
final randomRecommendationProvider =
    FutureProvider.autoDispose<PoolRecommendation?>((ref) async {
      final signedIn = ref.watch(
        meloAuthControllerProvider.select((state) => state.isSignedIn),
      );
      if (!signedIn) {
        return null;
      }

      final current = ref.watch(
        playerControllerProvider.select(
          (state) => state.platform == null || state.track == null
              ? null
              : '${state.platform!.serverKey}:${state.track!.id}',
        ),
      );
      return ref
          .read(poolRecommendationRepositoryProvider)
          .random(exclude: {?current});
    });
