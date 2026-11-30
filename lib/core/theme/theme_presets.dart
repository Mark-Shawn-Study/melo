import 'package:flutter/material.dart';

/// 封面取色不可用、或用户关闭封面取色时的默认主题色（橙色）。
const int defaultThemeSeedColorValue = 0xFFF4511E;

/// 外观设置中可选的固定主题色。
class ThemePreset {
  const ThemePreset(this.label, this.color);

  final String label;
  final Color color;
}

/// 与 PixelPlayer 一致的固定主题色板。
const List<ThemePreset> themePresets = [
  ThemePreset('橙色', Color(0xFFF4511E)),
  ThemePreset('绿色', Color(0xFF43A047)),
  ThemePreset('蓝色', Color(0xFF1E88E5)),
  ThemePreset('紫色', Color(0xFF8E24AA)),
  ThemePreset('黄色', Color(0xFFFDD835)),
  ThemePreset('红色', Color(0xFFE53935)),
];
