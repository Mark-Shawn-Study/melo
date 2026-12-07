import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/cache/app_cache_repository.dart';
import '../../core/cache/audio_cache_repository.dart';
import '../../core/logging/app_logger.dart';
import '../../core/platform/desktop_lyric_channel.dart';
import '../../core/platform/notification_permission.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../player/data/playback_quality.dart';
import 'app_version.dart';
import 'data/app_remote_config.dart';
import 'data/app_settings.dart';
import 'data/app_update.dart';
import 'data/app_update_check_service.dart';
import 'data/device_info.dart';
import 'settings_article.dart';
import 'settings_category.dart';
import 'settings_controller.dart';
import 'widgets/app_update_sheet.dart';
import 'widgets/device_settings_cards.dart';
import 'widgets/settings_tile.dart';
import 'widgets/theme_settings_card.dart';

/// 设置二级页：按分类展示分组设置。
class SettingsCategoryPage extends ConsumerStatefulWidget {
  const SettingsCategoryPage({super.key, required this.category});

  final SettingsCategory category;

  @override
  ConsumerState<SettingsCategoryPage> createState() =>
      _SettingsCategoryPageState();
}

class _SettingsCategoryPageState extends ConsumerState<SettingsCategoryPage> {
  var _clearingCache = false;
  var _checkingUpdate = false;
  var _sharing = false;

  Future<void> _confirmClearCache() async {
    if (_clearingCache) {
      return;
    }

    // 打开确认框前重新统计，避免展示过期的占用大小。
    ref.invalidate(cacheUsageProvider);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Consumer(
        builder: (context, dialogRef, child) {
          final size = dialogRef
              .watch(cacheUsageProvider)
              .when(
                data: formatCacheSize,
                loading: () => '计算中…',
                error: (error, stackTrace) => '未知',
              );
          return AlertDialog(
            title: const Text('清除缓存？'),
            content: Text(
              '当前缓存占用 $size。将删除已缓存的音频、封面图片和歌词，'
              '不影响收藏、歌单和播放历史。当前歌曲的缓存会保留。',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('取消'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('清除'),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    setState(() => _clearingCache = true);
    try {
      final result = await ref.read(appCacheRepositoryProvider).clearAll();
      if (!mounted) {
        return;
      }
      ref.invalidate(cacheUsageProvider);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.keptActiveAudio ? '缓存已清除，当前歌曲的缓存已保留' : '缓存已清除'),
        ),
      );
    } catch (error, stackTrace) {
      appLogger.e('清除缓存失败', error: error, stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('清除缓存失败')));
    } finally {
      if (mounted) {
        setState(() => _clearingCache = false);
      }
    }
  }

  void _setCacheLimit(int limitMb) {
    ref.read(settingsControllerProvider.notifier).setCacheLimitMb(limitMb);
    if (limitMb > 0) {
      unawaited(() async {
        await ref
            .read(audioCacheRepositoryProvider)
            .trimToLimit(limitMb * 1024 * 1024);
        if (mounted) {
          ref.invalidate(cacheUsageProvider);
        }
      }());
    }
  }

  /// 开启通知栏播放控件前先申请通知权限。
  Future<void> _setNotificationControlsEnabled(bool value) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    if (!value) {
      controller.setNotificationControlsEnabled(false);
      return;
    }

    final granted = await NotificationPermission.instance.requestPermission();
    // 页面可能在系统权限框期间被关闭，开关状态仍要落盘。
    controller.setNotificationControlsEnabled(granted);
    if (granted || !mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('未获得通知权限，通知栏播放控件已关闭')),
      );
  }

  /// 桌面歌词开启前先确认悬浮窗权限。
  Future<void> _setDesktopLyricsEnabled(bool value) async {
    final controller = ref.read(settingsControllerProvider.notifier);
    if (!value) {
      controller.setDesktopLyricsEnabled(false);
      return;
    }
    if (!await _ensureOverlayPermission()) {
      return;
    }
    controller.setDesktopLyricsEnabled(true);
  }

  /// 检查「显示在其他应用上层」权限，缺失时用底部抽屉引导用户去系统设置。
  Future<bool> _ensureOverlayPermission() async {
    if (!Platform.isAndroid) {
      return true;
    }
    if (await DesktopLyricChannel.instance.hasOverlayPermission()) {
      return true;
    }
    if (!mounted) {
      return false;
    }

    final shouldOpen = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        final scheme = theme.colorScheme;

        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.screen_lock_portrait_rounded,
                      size: 24,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '需要悬浮窗权限',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '桌面歌词需要在其他应用上方显示内容。\n'
                  '请授予「显示在其他应用上层」权限，授权后返回 Melo 即可看到歌词。',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(sheetContext).pop(false),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(true),
                        child: const Text('去授权'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
    if (shouldOpen != true || !mounted) {
      return false;
    }

    await DesktopLyricChannel.instance.openOverlayPermissionSettings();
    // 用户去授权后可能直接返回；保持开关开启，回到前台时会重试显示。
    return true;
  }

  /// 复制分享文案；文案优先使用服务端下发的配置。
  Future<void> _shareApp() async {
    if (_sharing) {
      return;
    }
    setState(() => _sharing = true);

    var text = _defaultShareText;
    try {
      final config = await ref.read(appRemoteConfigApiProvider).fetch();
      final remoteText = config.shareText.trim();
      if (remoteText.isNotEmpty) {
        text = remoteText;
      }
    } catch (error, stackTrace) {
      // 服务端不可用时沿用内置文案，保证分享入口仍可使用。
      appLogger.e('获取分享文案失败', error: error, stackTrace: stackTrace);
    }

    try {
      await Clipboard.setData(ClipboardData(text: text));
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('分享文案已复制，可粘贴发送给朋友')));
    } finally {
      if (mounted) {
        setState(() => _sharing = false);
      }
    }
  }

  /// 向 melo-server 查询当前平台的最新版本。
  Future<void> _checkUpdate() async {
    if (_checkingUpdate) {
      return;
    }
    setState(() => _checkingUpdate = true);
    try {
      final updateCheck = ref.read(appUpdateCheckServiceProvider);
      final currentVersion = await ref.read(appVersionProvider.future);
      final release = await updateCheck.fetchLatest();
      if (!mounted) {
        return;
      }
      if (release != null && isNewerVersion(release.version, currentVersion)) {
        // 手动检查过的版本同样视为已提示，避免自动检查再次打扰。
        await updateCheck.markPrompted(release.version);
        if (!mounted) {
          return;
        }
        await showAppUpdateSheet(
          context,
          release: release,
          currentVersion: currentVersion,
        );
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(content: Text('当前已是最新版本')));
      }
    } catch (error, stackTrace) {
      appLogger.e('检查更新失败', error: error, stackTrace: stackTrace);
      if (!mounted) {
        return;
      }
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('检查更新失败，请稍后重试')));
    } finally {
      if (mounted) {
        setState(() => _checkingUpdate = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final controller = ref.read(settingsControllerProvider.notifier);
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: widget.category.title,
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
                children: _sections(settings, controller),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _sections(AppSettings settings, SettingsController controller) {
    return switch (widget.category) {
      SettingsCategory.appearance => [
        const SettingsSection(
          title: '主题',
          children: [ThemeColorSettingsCard()],
        ),
        const SettingsSection(
          title: '深色模式',
          children: [DarkModeSettingsCard()],
        ),
      ],
      SettingsCategory.playback => [
        SettingsSection(
          title: '播放与暂停',
          children: [
            SettingsSwitchTile(
              icon: Icons.volume_up_outlined,
              title: '淡入淡出',
              subtitle: '歌曲播放与暂停时音乐音量逐渐变小或增大，开启可提升用户体验',
              value: settings.fadeInOutEnabled,
              onChanged: controller.setFadeInOutEnabled,
            ),
            SettingsSwitchTile(
              icon: Icons.multitrack_audio_rounded,
              title: '与其它应用同时播放',
              subtitle: '播放时允许其它应用继续发声，部分系统会降低其它应用音量',
              value: settings.allowPlayWithOthers,
              onChanged: controller.setAllowPlayWithOthers,
            ),
            SettingsSwitchTile(
              icon: Icons.open_in_new_rounded,
              title: '播放歌曲时进入播放页',
              subtitle: '点击歌曲开始播放后自动打开播放页；关闭后停留在当前页面',
              value: settings.autoOpenPlayerPage,
              onChanged: controller.setAutoOpenPlayerPage,
            ),
            SettingsSwitchTile(
              icon: Icons.fast_forward_rounded,
              title: 'Wi-Fi 下预加载下一首',
              subtitle: '列表循环时，快播完提前换取下一首的播放地址与歌词，切歌更快；移动网络不预取',
              value: settings.prefetchNextTrack,
              onChanged: controller.setPrefetchNextTrack,
            ),
            SettingsChoiceTile<DefaultPlayMode>(
              icon: Icons.play_circle_outline_rounded,
              title: '默认播放模式',
              subtitle: '选择重新进入 APP 时歌曲的播放模式',
              value: settings.defaultPlayMode,
              options: DefaultPlayMode.values,
              labelOf: (mode) => mode.label,
              onChanged: controller.setDefaultPlayMode,
            ),
          ],
        ),
        SettingsSection(
          title: '通知栏',
          children: [
            SettingsSwitchTile(
              icon: Icons.notifications_active_outlined,
              title: '通知栏播放控件',
              subtitle: '在系统通知栏显示上一首、播放与下一首按钮；需要授予通知权限',
              value: settings.notificationControlsEnabled,
              onChanged: _setNotificationControlsEnabled,
            ),
          ],
        ),
        SettingsSection(
          title: '播放音质',
          children: [
            SettingsChoiceTile<PlaybackQuality>(
              icon: Icons.wifi_rounded,
              title: 'Wi-Fi 下默认音质',
              subtitle: '使用 Wi-Fi 起播新歌时采用的音质',
              value: settings.wifiQuality,
              options: PlaybackQuality.values,
              labelOf: (quality) => quality.label,
              onChanged: controller.setWifiQuality,
            ),
            SettingsChoiceTile<PlaybackQuality>(
              icon: Icons.signal_cellular_alt_rounded,
              title: '移动网络下默认音质',
              subtitle: '使用移动数据起播新歌时采用的音质',
              value: settings.mobileQuality,
              options: PlaybackQuality.values,
              labelOf: (quality) => quality.label,
              onChanged: controller.setMobileQuality,
            ),
          ],
        ),
        SettingsSection(
          title: '迷你播放器',
          children: [
            SettingsSwitchTile(
              icon: Icons.favorite_border_rounded,
              title: '收藏按钮',
              subtitle: '在迷你播放器的播放按钮左侧显示收藏按钮，可直接收藏当前歌曲',
              value: settings.miniPlayerFavoriteEnabled,
              onChanged: controller.setMiniPlayerFavoriteEnabled,
            ),
          ],
        ),
        SettingsSection(
          title: '封面旋转',
          children: [
            SettingsSwitchTile(
              icon: Icons.album_rounded,
              title: '迷你播放器封面',
              subtitle: '播放时让迷你播放器封面像唱片一样旋转',
              value: settings.miniPlayerCoverRotation,
              onChanged: controller.setMiniPlayerCoverRotation,
            ),
            SettingsSwitchTile(
              icon: Icons.music_video_rounded,
              title: '歌词页封面',
              subtitle: '播放时让歌词页顶部封面像唱片一样旋转',
              value: settings.lyricsCoverRotation,
              onChanged: controller.setLyricsCoverRotation,
            ),
          ],
        ),
      ],
      SettingsCategory.interaction => [
        SettingsSection(
          title: '反馈',
          children: [
            SettingsSwitchTile(
              icon: Icons.vibration_rounded,
              title: '振动',
              subtitle: '体验操控界面带来的振动效果',
              value: settings.hapticsEnabled,
              onChanged: controller.setHapticsEnabled,
            ),
          ],
        ),
        SettingsSection(
          title: '实验性功能',
          children: [
            SettingsSwitchTile(
              icon: Icons.swipe_right_alt_rounded,
              title: '预测返回',
              subtitle: '可在返回过程中预览下一步页面',
              value: settings.predictiveBackEnabled,
              onChanged: controller.setPredictiveBackEnabled,
            ),
          ],
        ),
      ],
      SettingsCategory.lyrics => [
        SettingsSection(
          title: '歌词展示偏好',
          children: [
            SettingsSwitchTile(
              icon: Icons.translate_rounded,
              title: '翻译',
              subtitle: '默认显示（如果有）',
              value: settings.lyricsShowTranslation,
              onChanged: controller.setLyricsShowTranslation,
            ),
            SettingsSwitchTile(
              icon: Icons.record_voice_over_rounded,
              title: '罗马音',
              subtitle: '默认显示（如果有）',
              value: settings.lyricsShowRomanization,
              onChanged: controller.setLyricsShowRomanization,
            ),
          ],
        ),
        SettingsSection(
          title: '桌面歌词',
          children: [
            SettingsSwitchTile(
              icon: Icons.picture_in_picture_alt_outlined,
              title: '显示桌面歌词',
              subtitle: '开启后，即使 Melo 在后台，用户也可看到当前播放歌曲的歌词',
              value: settings.desktopLyricsEnabled,
              onChanged: _setDesktopLyricsEnabled,
            ),
            if (settings.desktopLyricsEnabled) ...[
              SettingsSwitchTile(
                icon: Icons.translate_rounded,
                title: '翻译显示',
                subtitle: '显示歌词对应的翻译文本',
                value: settings.desktopLyricsTranslation,
                onChanged: controller.setDesktopLyricsTranslation,
              ),
              SettingsSwitchTile(
                icon: Icons.open_with_rounded,
                title: '位置调整',
                subtitle: '允许拖拽调整浮窗的纵向位置',
                value: settings.desktopLyricsDraggable,
                onChanged: controller.setDesktopLyricsDraggable,
              ),
            ],
          ],
        ),
      ],
      SettingsCategory.storage => _storageSections(settings),
      SettingsCategory.device => _deviceSections(),
      SettingsCategory.about => _aboutSections(),
      // 平台分类使用独立的 AccountsPage，不会经由本页渲染。
      SettingsCategory.accounts => const <Widget>[],
    };
  }

  /// 设备页：播放路径与设备信息两张卡片，内容来自原生侧快照。
  List<Widget> _deviceSections() {
    final snapshot = ref.watch(deviceSnapshotProvider);

    return [
      snapshot.when(
        loading: () => const Padding(
          padding: EdgeInsets.symmetric(vertical: 48),
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, stackTrace) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 32),
          child: Center(
            child: Text(
              '无法读取设备信息',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        data: (value) => Column(
          children: [
            PlaybackPathCard(info: value.playback),
            const SizedBox(height: 12),
            DeviceInfoCard(entries: value.deviceInfo),
          ],
        ),
      ),
    ];
  }

  List<Widget> _storageSections(AppSettings settings) {
    final cacheSize = ref
        .watch(cacheUsageProvider)
        .when(
          data: formatCacheSize,
          loading: () => '计算中…',
          error: (error, stackTrace) => '统计失败',
        );

    return [
      SettingsSection(
        title: '缓存管理',
        children: [
          SettingsTile(
            icon: Icons.storage_rounded,
            title: '缓存概览',
            subtitle: '收听的歌曲音频、封面与歌词会被缓存至本地，随时可清除',
            badge: cacheSize,
            onTap: _clearingCache ? null : _confirmClearCache,
          ),
          SettingsChoiceTile<int>(
            icon: Icons.data_usage_rounded,
            title: '缓存设定',
            subtitle: '管理允许缓存的最大容量',
            value: settings.cacheLimitMb,
            options: const [0, 256, 512, 1024, 2048, 4096],
            labelOf: _cacheLimitLabel,
            onChanged: _setCacheLimit,
          ),
        ],
      ),
    ];
  }

  List<Widget> _aboutSections() {
    final version = ref
        .watch(appVersionProvider)
        .when(
          data: (value) => value,
          loading: () => '…',
          error: (error, stackTrace) => '未知',
        );

    return [
      SettingsSection(
        title: '政策与协议',
        children: [
          _articleTile(SettingsArticle.privacy),
          _articleTile(SettingsArticle.terms),
          _articleTile(SettingsArticle.permissions),
        ],
      ),
      SettingsSection(
        title: '反馈与帮助',
        children: [
          _articleTile(SettingsArticle.help),
          _articleTile(SettingsArticle.feedback),
        ],
      ),
      SettingsSection(
        title: '关于',
        children: [
          _articleTile(SettingsArticle.aboutMelo, badge: version),
          SettingsTile(
            icon: Icons.system_update_alt_rounded,
            title: '检查更新',
            subtitle: '当前版本 $version',
            trailing: _checkingUpdate
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _checkingUpdate ? null : _checkUpdate,
          ),
          _articleTile(SettingsArticle.aboutDeveloper),
          SettingsTile(
            icon: Icons.description_outlined,
            title: '开源许可',
            subtitle: '了解 Melo 背后的开源支持',
            showChevron: true,
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Melo',
              applicationVersion: version,
            ),
          ),
          _articleTile(SettingsArticle.thanks),
        ],
      ),
      SettingsSection(
        title: '其它',
        children: [
          _articleTile(SettingsArticle.teamRecruit),
          SettingsTile(
            icon: Icons.share_outlined,
            title: '分享这款应用',
            subtitle: '欢迎各位小范围分享。希望它值得',
            trailing: _sharing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : null,
            onTap: _sharing ? null : _shareApp,
          ),
          SettingsTile(
            icon: Icons.coffee_outlined,
            title: '捐赠支持',
            subtitle: '认可开发者的话，可以送一杯咖啡吗？',
            showChevron: true,
            onTap: () => context.push('/settings/donation'),
          ),
        ],
      ),
    ];
  }

  SettingsTile _articleTile(SettingsArticle article, {String? badge}) {
    return SettingsTile(
      icon: article.icon,
      title: article.title,
      subtitle: article.description,
      badge: badge,
      showChevron: true,
      onTap: () => context.push('/settings/article/${article.name}'),
    );
  }
}

/// 服务端未配置分享文案时的兜底内容。
const _defaultShareText = '推荐一个很棒的音乐 App —— Melo。多平台聚合搜索、逐字歌词与封面取色主题，值得一试。';

String _cacheLimitLabel(int limitMb) {
  if (limitMb <= 0) {
    return '不限制';
  }
  if (limitMb >= 1024) {
    return '${limitMb ~/ 1024} GB';
  }
  return '$limitMb MB';
}
