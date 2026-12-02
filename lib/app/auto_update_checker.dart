import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging/app_logger.dart';
import '../features/settings/app_version.dart';
import '../features/settings/data/app_update.dart';
import '../features/settings/data/app_update_check_service.dart';
import '../features/settings/widgets/app_update_sheet.dart';

/// 全局自动更新检查：启动页结束后静默检查一次，之后回到前台时按天节流检查。
///
/// 发现新版本时不打断当前操作，只用 SnackBar 提示；同一版本只提示一次，
/// 用户仍可在设置页手动检查更新。
class AutoUpdateChecker extends ConsumerStatefulWidget {
  const AutoUpdateChecker({
    super.key,
    required this.navigatorKey,
    required this.messengerKey,
  });

  final GlobalKey<NavigatorState> navigatorKey;
  final GlobalKey<ScaffoldMessengerState> messengerKey;

  @override
  ConsumerState<AutoUpdateChecker> createState() => _AutoUpdateCheckerState();
}

class _AutoUpdateCheckerState extends ConsumerState<AutoUpdateChecker>
    with WidgetsBindingObserver {
  /// 启动页结束后再等一会儿：让首屏渲染、推荐预热先跑完，避免争抢资源。
  static const _startupDelay = Duration(seconds: 3);

  /// 回到前台后稍等再检查：避让同一时刻的推荐、轮播与账号刷新，也避免
  /// 用户刚切回来就看到提示。
  static const _resumeDelay = Duration(seconds: 3);

  Timer? _timer;
  var _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _schedule(_startupDelay);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _schedule(Duration delay) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(_checkIfDue()));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // 频繁切换前后台时重新计时，只在稳定停留前台后才发起检查。
      _schedule(_resumeDelay);
      return;
    }
    // 进入后台或不可见时取消尚未执行的检查，避免在后台发请求、弹提示。
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _checkIfDue() async {
    if (_checking ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _checking = true;
    try {
      final service = ref.read(appUpdateCheckServiceProvider);
      if (!await service.isAutoCheckDue()) {
        return;
      }

      final currentVersion = await ref.read(appVersionProvider.future);
      final release = await service.fetchLatest();
      if (!mounted ||
          release == null ||
          release.downloadUrl.trim().isEmpty ||
          !isNewerVersion(release.version, currentVersion) ||
          !await service.shouldPrompt(release.version)) {
        return;
      }

      // 请求期间又切到后台时不再提示，也不记为已提示，留待下一次检查。
      if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }

      // 先记录再提示：本次运行内不再重复打扰，下个版本仍会提示。
      await service.markPrompted(release.version);
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
        return;
      }

      widget.messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text('发现新版本 ${release.displayVersion}'),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: '查看',
            onPressed: () {
              final context = widget.navigatorKey.currentContext;
              if (context == null) {
                return;
              }
              unawaited(
                showAppUpdateSheet(
                  context,
                  release: release,
                  currentVersion: currentVersion,
                ),
              );
            },
          ),
        ),
      );
    } catch (error, stackTrace) {
      // 自动检查失败保持静默，不打扰用户。
      appLogger.e('自动检查更新失败', error: error, stackTrace: stackTrace);
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
