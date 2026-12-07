import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/player/player_controller.dart';
import '../features/settings/settings_controller.dart';
import 'router.dart';

/// 用户主动点击歌曲起播后，按设置自动打开播放页。
///
/// 只在播放真正开始后跳转：换取直链失败（如无版权）时停留在原页面，
/// 保留调用方原有的错误提示；已经在播放页或歌词页时不重复跳转。
class AutoOpenPlayerController extends ConsumerWidget {
  const AutoOpenPlayerController({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(playerPageOpenRequestProvider, (previous, next) {
      if (previous == null || previous == next) {
        return;
      }
      if (!ref.read(settingsControllerProvider).autoOpenPlayerPage) {
        return;
      }

      final router = ref.read(routerProvider);
      final path = router.state.uri.path;
      if (path == '/player' || path == '/lyrics') {
        return;
      }
      unawaited(router.push<void>('/player'));
    });

    return const SizedBox.shrink();
  }
}
