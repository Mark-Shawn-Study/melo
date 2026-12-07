import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/audio/audio_handler_provider.dart';
import '../core/audio/audio_session_config.dart';
import '../core/platform/notification_permission.dart';
import '../features/accounts/accounts_controller.dart';
import '../features/accounts/platform_brand.dart';
import '../features/discover/daily_recommendation_controller.dart';
import '../features/discover/data/discover_carousel_repository.dart';
import '../features/discover/data/podcast_repository.dart';
import '../features/discover/data/rem_default_playlist_repository.dart';
import '../features/discover/listening_stats_controller.dart';
import '../features/player/desktop_lyrics_controller.dart';
import '../features/settings/settings_controller.dart';
import 'auto_open_player_controller.dart';
import 'auto_update_checker.dart';
import 'cover_theme_controller.dart';
import 'launch_splash.dart';
import 'router.dart';
import 'theme.dart';

/// 全局提示入口：后台完成的登录可以在任意页面弹出提示。
final appScaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

class MeloApp extends ConsumerStatefulWidget {
  const MeloApp({super.key});

  @override
  ConsumerState<MeloApp> createState() => _MeloAppState();
}

class _MeloAppState extends ConsumerState<MeloApp> with WidgetsBindingObserver {
  /// 首次启动时是否已经申请过通知权限；只自动询问一次。
  static const _notificationPermissionAskedKey =
      'notification_permission_asked_v1';

  var _showSplash = true;
  var _notificationFlowStarted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 首帧完成后再预热推荐与账号状态，避免和首屏渲染争抢主 isolate。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      ref.read(dailyRecommendationPrewarmProvider);
      ref.read(accountsPrewarmProvider);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 默认 REM 歌单可能由管理员更新，先于每日推荐失效。
      ref.invalidate(remDefaultPlaylistProvider);
      // 回到前台时重新检查日期：跨天后会静默生成新一天的推荐。
      ref.invalidate(dailyRecommendationProvider);
      // 轮播与每日播客先展示本地缓存，再在后台静默刷新。
      ref.invalidate(discoverCarouselConfigProvider);
      ref.invalidate(todayPodcastProvider);
      // 后台播放的结算可能发生在离开前台期间，回来时重新聚合听歌数据。
      ref.invalidate(listeningStatsProvider);
      // 平台账号 Cookie 保活：按需校验登录态，避免频繁请求。
      unawaited(
        ref.read(accountsControllerProvider.notifier).refreshStatuses(),
      );
      // 进程被回收后，继续完成在其他 App 里确认过的二维码登录。
      unawaited(
        ref.read(accountsControllerProvider.notifier).resumePendingLogins(),
      );
    }
  }

  /// 启动页淡出后移除并继续启动流程。
  void _handleSplashFinished() {
    if (!mounted) {
      return;
    }
    setState(() => _showSplash = false);
    unawaited(_syncNotificationPermission());
  }

  /// 首次启动时申请通知权限，并把结果写入「通知栏播放控件」开关。
  ///
  /// 后续启动只检查权限是否被系统收回，不重复弹出申请框。
  Future<void> _syncNotificationPermission() async {
    if (_notificationFlowStarted) {
      return;
    }
    _notificationFlowStarted = true;

    final SharedPreferencesAsync preferences;
    try {
      preferences = SharedPreferencesAsync();
    } catch (_) {
      // 单元测试或平台实现不可用时跳过自动权限流程。
      return;
    }
    var asked = true;
    try {
      asked =
          await preferences.getBool(_notificationPermissionAskedKey) ?? false;
    } catch (_) {
      // 本地存储不可用时按已询问处理，避免每次启动都弹出系统权限框。
    }

    if (!asked) {
      final granted = await NotificationPermission.instance.requestPermission();
      try {
        await preferences.setBool(_notificationPermissionAskedKey, true);
      } catch (_) {
        // 写入失败只影响下次是否重复询问。
      }
      if (!mounted) {
        return;
      }
      ref
          .read(settingsControllerProvider.notifier)
          .setNotificationControlsEnabled(granted);
      return;
    }

    // 权限可能在系统设置中被收回；同步关闭开关，避免显示与实际不符。
    if (!mounted) {
      return;
    }
    if (!ref.read(settingsControllerProvider).notificationControlsEnabled) {
      return;
    }
    final granted = await NotificationPermission.instance.hasPermission();
    if (!granted && mounted) {
      ref
          .read(settingsControllerProvider.notifier)
          .setNotificationControlsEnabled(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 后台完成的平台登录（例如切 App 扫码后进程被回收）统一给出提示。
    ref.listen(loginNoticeProvider, (previous, next) {
      if (next == null) {
        return;
      }
      final displayName = next.displayName?.trim() ?? '';
      final message = next.success
          ? '已关联${next.platform.brandName}'
                '${displayName.isEmpty ? '' : '：$displayName'}'
          : (next.message ?? '${next.platform.brandName}登录未完成');
      appScaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(message)),
      );
    });

    // 混音开关变更后立即重新配置音频会话。
    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.allowPlayWithOthers,
      ),
      (previous, next) {
        if (previous == next) {
          return;
        }
        unawaited(applyAudioSession(allowPlayWithOthers: next));
      },
    );

    // 通知栏播放控件开关变更后，同步系统通知里的控制按钮。
    ref.listen(
      settingsControllerProvider.select(
        (settings) => settings.notificationControlsEnabled,
      ),
      (previous, next) {
        if (previous == next) {
          return;
        }
        ref.read(audioHandlerProvider).setNotificationControlsEnabled(next);
      },
    );

    final router = ref.watch(routerProvider);

    // 当前歌曲封面推导出的配色。换歌时先沿用上一首，取色完成后再切换，
    // 由 MaterialApp 的主题动画平滑过渡到新配色。
    final coverTheme = ref.watch(appCoverThemeProvider);
    final themeMode = ref.watch(
      settingsControllerProvider.select((settings) => settings.themeMode),
    );
    final predictiveBack = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.predictiveBackEnabled,
      ),
    );

    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        MaterialApp.router(
          title: 'Melo',
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: appScaffoldMessengerKey,
          theme: AppTheme.fromScheme(
            coverTheme.schemeFor(Brightness.light),
            predictiveBack: predictiveBack,
          ),
          darkTheme: AppTheme.fromScheme(
            coverTheme.schemeFor(Brightness.dark),
            predictiveBack: predictiveBack,
          ),
          themeMode: themeMode,
          themeAnimationDuration: const Duration(milliseconds: 520),
          themeAnimationCurve: Curves.easeOutCubic,
          builder: (context, child) {
            final theme = Theme.of(context);
            final scheme = theme.colorScheme;
            final isDark = theme.brightness == Brightness.dark;

            return AnnotatedRegion<SystemUiOverlayStyle>(
              value: SystemUiOverlayStyle(
                statusBarColor: Colors.transparent,
                statusBarIconBrightness: isDark
                    ? Brightness.light
                    : Brightness.dark,
                statusBarBrightness: isDark
                    ? Brightness.dark
                    : Brightness.light,
                systemNavigationBarColor: scheme.surface,
                systemNavigationBarIconBrightness: isDark
                    ? Brightness.light
                    : Brightness.dark,
              ),
              // 转场期间页面会位移、缩放，未覆盖到的区域必须由主题底色兜底，
              // 否则会露出 Navigator 下方的黑色背景。
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(color: scheme.surface, child: child!),
                  if (_showSplash)
                    LaunchSplash(onFinished: _handleSplashFinished),
                ],
              ),
            );
          },
          routerConfig: router,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          supportedLocales: const [Locale('zh', 'CN'), Locale('en')],
        ),
        // 纯控制器：启动页结束后再静默检查更新，回到前台时按天节流复查。
        if (!_showSplash)
          AutoUpdateChecker(
            navigatorKey: appNavigatorKey,
            messengerKey: appScaffoldMessengerKey,
          ),
        // 纯控制器：把歌词推送到原生桌面歌词浮窗，不渲染界面。
        const DesktopLyricsController(),
        // 纯控制器：按设置决定用户起播歌曲后是否自动打开播放页。
        const AutoOpenPlayerController(),
      ],
    );
  }
}
