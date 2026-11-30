import 'package:flutter/material.dart';

import '../search/data/search_platform.dart';

/// 平台品牌图标与配色；账号页与登录抽屉共用。
class PlatformBrand {
  const PlatformBrand({
    required this.name,
    required this.icon,
    this.iconAsset,
    required this.lightBackground,
    required this.lightForeground,
    required this.darkBackground,
    required this.darkForeground,
  });

  final String name;
  final IconData icon;

  /// 平台官方应用图标资源；为空时回退到 [icon]。
  final String? iconAsset;
  final Color lightBackground;
  final Color lightForeground;
  final Color darkBackground;
  final Color darkForeground;

  Color backgroundFor(Brightness brightness) {
    return brightness == Brightness.dark ? darkBackground : lightBackground;
  }

  Color foregroundFor(Brightness brightness) {
    return brightness == Brightness.dark ? darkForeground : lightForeground;
  }
}

extension SearchPlatformBrand on SearchPlatform {
  String get brandName => switch (this) {
    SearchPlatform.netease => '网易云音乐',
    SearchPlatform.qqMusic => 'QQ 音乐',
    SearchPlatform.kugou => '酷狗音乐',
    SearchPlatform.podcast => '播客',
  };

  PlatformBrand get brand => switch (this) {
    SearchPlatform.netease => const PlatformBrand(
      name: '网易云音乐',
      icon: Icons.cloud_rounded,
      iconAsset: 'assets/images/platforms/netease.png',
      lightBackground: Color(0xFFFFE3E1),
      lightForeground: Color(0xFFC62828),
      darkBackground: Color(0xFF5C1A16),
      darkForeground: Color(0xFFFFB4AB),
    ),
    SearchPlatform.qqMusic => const PlatformBrand(
      name: 'QQ 音乐',
      icon: Icons.music_note_rounded,
      iconAsset: 'assets/images/platforms/qq.png',
      lightBackground: Color(0xFFFFF0C7),
      lightForeground: Color(0xFF7A4D00),
      darkBackground: Color(0xFF5A3E00),
      darkForeground: Color(0xFFFFD98A),
    ),
    SearchPlatform.kugou => const PlatformBrand(
      name: '酷狗音乐',
      icon: Icons.pets_rounded,
      iconAsset: 'assets/images/platforms/kugou.png',
      lightBackground: Color(0xFFD7E9FF),
      lightForeground: Color(0xFF00558C),
      darkBackground: Color(0xFF00344F),
      darkForeground: Color(0xFFA8D8FF),
    ),
    SearchPlatform.podcast => const PlatformBrand(
      name: '播客',
      icon: Icons.mic_rounded,
      lightBackground: Color(0xFFE8DEF8),
      lightForeground: Color(0xFF4F378B),
      darkBackground: Color(0xFF3B2A5A),
      darkForeground: Color(0xFFD0BCFF),
    ),
  };
}
