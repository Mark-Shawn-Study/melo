import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/cover_theme.dart';
import '../features/player/player_controller.dart';
import '../features/settings/settings_controller.dart';

/// 当前歌曲封面推导出的应用主题。
///
/// 换歌时先沿用上一首的配色，等新封面取色完成再切换，避免闪回默认色。
class AppCoverTheme extends Notifier<CoverTheme> {
  /// 请求序号：快速连续换歌时只采用最后一次的结果。
  var _requestId = 0;
  var _current = CoverTheme.fallback;

  @override
  CoverTheme build() {
    final enabled = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.coverThemeEnabled,
      ),
    );
    // 用户选定的固定主题色；关闭封面取色或没有封面时使用。
    final fixedTheme = CoverTheme.fromSeedCached(
      Color(
        ref.watch(
          settingsControllerProvider.select(
            (settings) => settings.themeSeedColor,
          ),
        ),
      ),
    );

    if (!enabled) {
      _requestId++;
      _current = fixedTheme;
      return _current;
    }

    final url = ref.watch(
      playerControllerProvider.select((state) => state.track?.coverUrl),
    );

    if (url == null || url.isEmpty) {
      _requestId++;
      _current = fixedTheme;
      return _current;
    }

    // 命中缓存时立即切换，回到听过的歌曲不必等一帧。
    final cached = CoverTheme.cached(url);
    if (cached != null) {
      _requestId++;
      _current = cached;
      return cached;
    }

    // 不阻塞本帧：先用当前配色渲染，取色完成后再更新。
    Future.microtask(() => _resolve(url, fixedTheme));
    return _current;
  }

  Future<void> _resolve(String url, CoverTheme fallbackTheme) async {
    final request = ++_requestId;
    final theme =
        CoverTheme.cached(url) ??
        await CoverTheme.load(url, fallbackTheme: fallbackTheme);
    if (!ref.mounted || request != _requestId || identical(theme, _current)) {
      return;
    }
    _current = theme;
    state = theme;
  }
}

final appCoverThemeProvider = NotifierProvider<AppCoverTheme, CoverTheme>(
  AppCoverTheme.new,
);
