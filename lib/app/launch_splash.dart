import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/settings/app_version.dart';

/// 冷启动时覆盖在应用上的启动页。
///
/// 背景使用白色，深色模式下使用黑色，中间展示应用图标，底部展示版本号。
/// 展示一小段时间后淡出，并通知外部启动流程继续。
class LaunchSplash extends ConsumerStatefulWidget {
  const LaunchSplash({super.key, required this.onFinished});

  /// 淡出动画结束后触发。
  final VoidCallback onFinished;

  @override
  ConsumerState<LaunchSplash> createState() => _LaunchSplashState();
}

class _LaunchSplashState extends ConsumerState<LaunchSplash> {
  static const _holdDuration = Duration(milliseconds: 1100);
  static const _fadeOutDuration = Duration(milliseconds: 340);

  var _opacity = 1.0;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    await Future<void>.delayed(_holdDuration);
    if (!mounted) {
      return;
    }
    setState(() => _opacity = 0);
  }

  void _handleFadeEnd() {
    if (_opacity == 0 && mounted) {
      widget.onFinished();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final background = isDark ? Colors.black : Colors.white;
    final foreground = isDark ? Colors.white : Colors.black;
    final version = ref.watch(appVersionProvider).value ?? '';
    // 启动页背景可能比普通页面更深或更亮，单独标注状态栏与导航栏图标。
    final backgroundBrightness = ThemeData.estimateBrightnessForColor(
      background,
    );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: backgroundBrightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
        statusBarBrightness: backgroundBrightness,
        systemNavigationBarColor: background,
        systemNavigationBarIconBrightness: backgroundBrightness == Brightness.dark
            ? Brightness.light
            : Brightness.dark,
      ),
      child: AnimatedOpacity(
        opacity: _opacity,
        duration: _fadeOutDuration,
        curve: Curves.easeOut,
        onEnd: _handleFadeEnd,
        child: ColoredBox(
          color: background,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Center(
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: 1),
                  duration: const Duration(milliseconds: 620),
                  curve: Curves.easeOutCubic,
                  builder: (context, value, child) {
                    return Opacity(
                      opacity: value,
                      child: Transform.scale(
                        scale: 0.92 + 0.08 * value,
                        child: child,
                      ),
                    );
                  },
                  child: Image.asset(
                    'assets/images/app_icon.png',
                    width: 132,
                    height: 132,
                    filterQuality: FilterQuality.high,
                    semanticLabel: 'Melo',
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.only(bottom: 24),
                  child: Text(
                    version,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: foreground.withValues(alpha: 0.72),
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
