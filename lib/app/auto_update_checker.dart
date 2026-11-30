import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/logging/app_logger.dart';
import '../features/settings/app_version.dart';
import '../features/settings/data/app_update.dart';
import '../features/settings/data/app_update_check_service.dart';
import '../features/settings/widgets/app_update_sheet.dart';

/// 全局自动更新检查：启动后静默检查一次，之后回到前台时按天节流检查。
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
  /// 启动后稍等再检查，避免与首屏渲染、推荐预热争抢资源。
  static const _startupDelay = Duration(seconds: 6);

  Timer? _timer;
  var _checking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer(_startupDelay, _checkIfDue);
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_checkIfDue());
    }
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

      // 先记录再提示：本次运行内不再重复打扰，下个版本仍会提示。
      await service.markPrompted(release.version);
      if (!mounted) {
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
