import 'dart:io';

import 'package:flutter/services.dart';

/// 系统通知权限（仅 Android 13+ 需要运行时申请）。
///
/// 通知栏播放控件依赖该权限；其余平台没有对应的运行时权限，
/// 始终按已授权处理。
class NotificationPermission {
  NotificationPermission._();

  static final instance = NotificationPermission._();

  static const _channel = MethodChannel('melo/notifications');

  /// 当前是否已获得通知权限。
  Future<bool> hasPermission() async {
    if (!Platform.isAndroid) {
      return true;
    }
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? true;
    } on MissingPluginException {
      // 单元测试或未注册通道时按已授权处理，避免误关设置。
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// 申请通知权限；返回用户最终是否授权。
  Future<bool> requestPermission() async {
    if (!Platform.isAndroid) {
      return true;
    }
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }
}
