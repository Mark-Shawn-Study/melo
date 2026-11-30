import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/theme/cover_theme.dart';
import 'page_transitions.dart';

abstract final class AppTheme {
  /// 全局默认主色；没有封面时播放页也回落到同一套配色。
  static const seedColor = CoverTheme.fallbackSeed;

  static final ThemeData light = fromScheme(
    CoverTheme.fallback.schemeFor(Brightness.light),
  );
  static final ThemeData dark = fromScheme(
    CoverTheme.fallback.schemeFor(Brightness.dark),
  );

  /// 用一套配色生成完整主题。
  ///
  /// 应用根节点会把当前歌曲封面的配色传进来，使所有页面共享同一份
  /// [ColorScheme]；未播放歌曲时回落到 [light] / [dark] 的默认紫色。
  /// 页面默认使用 PixelPlayer 首页 → 搜索页的横向滑动转场；
  /// [predictiveBack] 为 true 时，Android 14+ 改用系统预测返回动画。
  static ThemeData fromScheme(
    ColorScheme colorScheme, {
    bool predictiveBack = false,
  }) {
    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.android: predictiveBack
              ? const PredictiveBackPageTransitionsBuilder()
              : const MeloPageTransitionsBuilder(),
          TargetPlatform.iOS: const CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: const CupertinoPageTransitionsBuilder(),
          TargetPlatform.fuchsia: const MeloPageTransitionsBuilder(),
          TargetPlatform.linux: const MeloPageTransitionsBuilder(),
          TargetPlatform.windows: const MeloPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        centerTitle: false,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
      ),
    );
  }
}
