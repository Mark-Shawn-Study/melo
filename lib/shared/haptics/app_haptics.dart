import 'package:flutter/services.dart';

/// 统一振动反馈入口，受设置页「振动」开关控制。
abstract final class AppHaptics {
  static bool enabled = true;

  static void selectionClick() {
    if (enabled) {
      HapticFeedback.selectionClick();
    }
  }

  static void lightImpact() {
    if (enabled) {
      HapticFeedback.lightImpact();
    }
  }

  static void mediumImpact() {
    if (enabled) {
      HapticFeedback.mediumImpact();
    }
  }

  static void heavyImpact() {
    if (enabled) {
      HapticFeedback.heavyImpact();
    }
  }
}
