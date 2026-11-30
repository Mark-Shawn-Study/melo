import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../core/logging/app_logger.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../search/data/search_platform.dart';
import 'accounts_controller.dart';
import 'data/cookie_jar.dart';
import 'data/platform_auth_client.dart';

/// 网易云网页登录：在 WebView 内完成登录，读取 Cookie 后自动完成绑定。
Future<bool?> showNeteaseWebLogin(BuildContext context) {
  return Navigator.of(
    context,
    rootNavigator: true,
  ).push<bool>(MaterialPageRoute(builder: (_) => const NeteaseWebLoginPage()));
}

class NeteaseWebLoginPage extends ConsumerStatefulWidget {
  const NeteaseWebLoginPage({super.key});

  @override
  ConsumerState<NeteaseWebLoginPage> createState() =>
      _NeteaseWebLoginPageState();
}

class _NeteaseWebLoginPageState extends ConsumerState<NeteaseWebLoginPage> {
  static const _loginUrl = 'https://music.163.com/login';
  static const _cookieChannel = MethodChannel('melo/webview_cookies');
  static const _userAgent =
      'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  late final WebViewController _webViewController;
  Timer? _timer;
  var _progress = 0.0;
  var _verifying = false;
  var _saved = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _webViewController = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(_userAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (mounted) {
              setState(() => _progress = progress / 100);
            }
          },
          onPageFinished: (url) {
            unawaited(_checkCookies());
          },
          onWebResourceError: (error) {
            if (mounted && (error.isForMainFrame ?? false)) {
              setState(() => _error = '网页加载失败：${error.description}');
            }
          },
        ),
      )
      ..loadRequest(Uri.parse(_loginUrl));

    _timer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_checkCookies()),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<Map<String, String>> _readCookies() async {
    final result = <String, String>{};
    for (final url in const [
      'https://music.163.com',
      'https://interface.music.163.com',
      'https://music.163.com/login',
    ]) {
      final raw = await _cookieChannel.invokeMethod<String>('getCookies', {
        'url': url,
      });
      if (raw != null && raw.isNotEmpty) {
        mergeCookieJar(result, parseCookieString(raw));
      }
    }
    return result;
  }

  Future<void> _checkCookies({bool manual = false}) async {
    if (_verifying || _saved || !mounted) {
      return;
    }
    _verifying = true;
    setState(() => _error = null);
    try {
      final cookies = await _readCookies();
      if (!cookies.containsKey('MUSIC_U')) {
        if (manual && mounted) {
          setState(() => _error = '还没有检测到登录信息，请先在网页中完成登录');
        }
        return;
      }
      final account = await ref
          .read(accountsControllerProvider.notifier)
          .loginWithCookies(SearchPlatform.netease, cookies);
      appLogger.i('网易云网页登录成功：${account.displayName}');
      if (!mounted) {
        return;
      }
      _saved = true;
      Navigator.of(context).pop(true);
    } on MissingPluginException {
      if (mounted) {
        setState(() => _error = '当前平台暂不支持网页登录');
      }
    } on PlatformAuthException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } catch (error, stackTrace) {
      appLogger.e('网易云网页登录校验失败', error: error, stackTrace: stackTrace);
      if (mounted) {
        setState(() => _error = '登录态校验失败，请稍后重试');
      }
    } finally {
      _verifying = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '登录网易云音乐',
              leading: CircleIconButton(
                onPressed: () => Navigator.of(context).pop(),
                tooltip: '关闭',
                icon: Icons.close_rounded,
              ),
              action: CircleIconButton(
                onPressed: () => _webViewController.reload(),
                tooltip: '刷新网页',
                icon: Icons.refresh_rounded,
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  WebViewWidget(controller: _webViewController),
                  if (_progress < 1)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      child: LinearProgressIndicator(value: _progress),
                    ),
                ],
              ),
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.4,
                    ),
                  ),
                ),
              ),
              child: SafeArea(
                top: false,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _verifying ? '正在校验登录状态…' : '在网页中完成登录后会自动返回',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (_error != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              _error!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton(
                      onPressed: _verifying
                          ? null
                          : () => _checkCookies(manual: true),
                      child: const Text('我已完成登录'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
