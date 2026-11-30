import 'package:flutter/services.dart';

/// 桌面歌词原生浮窗通道（仅 Android 实现）。
///
/// 浮窗由原生 `DesktopLyricOverlay` 通过 WindowManager 绘制，
/// 因此离开 APP 后仍能继续显示当前歌词。
class DesktopLyricChannel {
  DesktopLyricChannel._();

  static final instance = DesktopLyricChannel._();

  static const _channel = MethodChannel('melo/desktop_lyric');

  /// 检查是否已有悬浮窗权限；未授予或非 Android 时返回 false。
  Future<bool> hasOverlayPermission() async {
    try {
      await _channel.invokeMethod<void>('checkOverlayPermission');
      return true;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统的「显示在其他应用上层」授权页。
  Future<void> openOverlayPermissionSettings() async {
    try {
      await _channel.invokeMethod<void>('openOverlayPermissionActivity');
    } catch (_) {}
  }

  /// 显示原生浮窗。
  Future<void> show() async {
    try {
      await _channel.invokeMethod<void>('show');
    } catch (_) {}
  }

  /// 隐藏原生浮窗。
  Future<void> hide() async {
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (_) {}
  }

  /// 更新当前歌词；[translation] 为空时隐藏译文行。
  Future<void> updateLyric(String text, {String? translation}) async {
    try {
      await _channel.invokeMethod<void>('updateLyric', {
        'text': text,
        'translation': translation ?? '',
      });
    } catch (_) {}
  }

  /// 设置浮窗是否可拖拽；不可拖拽时触摸穿透到下层。
  Future<void> setDraggable(bool value) async {
    try {
      await _channel.invokeMethod<void>('setDraggable', {'value': value});
    } catch (_) {}
  }
}
