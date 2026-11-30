import 'package:flutter/material.dart';

/// 设置分类：一级列表的入口，同时提供二级页的标题与图标配色。
///
/// 配色沿用 PixelPlayer 的分类色思路：浅色用柔和底色 + 深色图标，
/// 深色模式反转为深色底色 + 浅色图标。
enum SettingsCategory {
  appearance(
    path: '/settings/appearance',
    title: '外观',
    subtitle: '深色模式、封面取色',
    icon: Icons.dark_mode_outlined,
    lightBackground: Color(0xFFFFD8E4),
    lightForeground: Color(0xFF631835),
    darkBackground: Color(0xFF7D5260),
    darkForeground: Color(0xFFFFD8E4),
  ),
  playback(
    path: '/settings/playback',
    title: '播放',
    subtitle: '淡入淡出、音质、默认播放模式',
    icon: Icons.graphic_eq_rounded,
    lightBackground: Color(0xFFFFD8EC),
    lightForeground: Color(0xFF631B4B),
    darkBackground: Color(0xFF633B48),
    darkForeground: Color(0xFFFFD8EC),
  ),
  interaction(
    path: '/settings/interaction',
    title: '交互',
    subtitle: '振动反馈、预测返回',
    icon: Icons.touch_app_outlined,
    lightBackground: Color(0xFFE8DEF8),
    lightForeground: Color(0xFF4A148C),
    darkBackground: Color(0xFF4A4458),
    darkForeground: Color(0xFFE8DEF8),
  ),
  lyrics(
    path: '/settings/lyrics',
    title: '歌词',
    subtitle: '翻译、罗马音、桌面歌词',
    icon: Icons.lyrics_outlined,
    lightBackground: Color(0xFFCCE8EA),
    lightForeground: Color(0xFF004F58),
    darkBackground: Color(0xFF004F58),
    darkForeground: Color(0xFF88FAFF),
  ),
  storage(
    path: '/settings/storage',
    title: '储存',
    subtitle: '缓存占用、缓存上限',
    icon: Icons.storage_rounded,
    lightBackground: Color(0xFFD7E3FF),
    lightForeground: Color(0xFF005AC1),
    darkBackground: Color(0xFF004A77),
    darkForeground: Color(0xFFC2E7FF),
  ),
  device(
    path: '/settings/device',
    title: '设备',
    subtitle: '播放路径、设备信息',
    icon: Icons.developer_board_rounded,
    lightBackground: Color(0xFFACEFEE),
    lightForeground: Color(0xFF002022),
    darkBackground: Color(0xFF004D61),
    darkForeground: Color(0xFFACEFEE),
  ),
  accounts(
    path: '/settings/accounts',
    title: '平台',
    subtitle: '网易云音乐、QQ 音乐、酷狗音乐',
    icon: Icons.account_circle_rounded,
    lightBackground: Color(0xFFD6EAF5),
    lightForeground: Color(0xFF103548),
    darkBackground: Color(0xFF37474F),
    darkForeground: Color(0xFFBBD9E8),
  ),
  about(
    path: '/settings/about',
    title: '关于',
    subtitle: '政策与协议、帮助与关于',
    icon: Icons.info_outline_rounded,
    lightBackground: Color(0xFFEFF1F7),
    lightForeground: Color(0xFF44474F),
    darkBackground: Color(0xFF3F474D),
    darkForeground: Color(0xFFDEE3EB),
  );

  const SettingsCategory({
    required this.path,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.lightBackground,
    required this.lightForeground,
    required this.darkBackground,
    required this.darkForeground,
  });

  final String path;
  final String title;
  final String subtitle;
  final IconData icon;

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
