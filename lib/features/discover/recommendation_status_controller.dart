import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/melo_auth_controller.dart';
import '../search/data/search_platform.dart';
import 'data/recommendation/pool_recommendation_repository.dart';

/// 当前账号对某首歌的推荐状态。
///
/// 播放页展示时预取；打开「推荐」抽屉后直接采用已知状态，
/// 避免抽屉从「检查中」切到结果时高度跳变。
final recommendationStatusProvider = FutureProvider.autoDispose
    .family<
      PoolRecommendationStatus,
      ({SearchPlatform platform, String trackId})
    >((ref, key) {
      final signedIn = ref.watch(
        meloAuthControllerProvider.select((state) => state.isSignedIn),
      );
      if (!signedIn) {
        return (recommended: false, mine: false, id: null);
      }
      return ref
          .read(poolRecommendationRepositoryProvider)
          .status(platform: key.platform, trackId: key.trackId);
    });
