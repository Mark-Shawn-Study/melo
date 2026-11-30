import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../search/data/search_platform.dart';
import '../accounts_controller.dart';
import '../data/platform_auth_client.dart';
import '../platform_brand.dart';

/// 打开平台扫码登录抽屉；成功返回 true。
Future<bool?> showPlatformLoginSheet(
  BuildContext context,
  SearchPlatform platform,
) {
  return showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => _PlatformLoginSheet(platform: platform),
  );
}

class _PlatformLoginSheet extends ConsumerStatefulWidget {
  const _PlatformLoginSheet({required this.platform});

  final SearchPlatform platform;

  @override
  ConsumerState<_PlatformLoginSheet> createState() =>
      _PlatformLoginSheetState();
}

class _PlatformLoginSheetState extends ConsumerState<_PlatformLoginSheet>
    with WidgetsBindingObserver {
  PlatformQrLogin? _session;
  PlatformQrStatus _status = PlatformQrStatus.pending;
  String? _error;
  var _starting = true;
  var _polling = false;
  var _checking = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_start());
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 用户切到平台 App 扫码后返回，立即补一次检查，避免被后台计时器延迟。
    if (state == AppLifecycleState.resumed && mounted && _session != null) {
      _timer?.cancel();
      unawaited(_poll(showChecking: true));
    }
  }

  Future<void> _start() async {
    _timer?.cancel();
    setState(() {
      _starting = true;
      _error = null;
      _status = PlatformQrStatus.pending;
      _session = null;
    });
    try {
      final session = await ref
          .read(accountsControllerProvider.notifier)
          .startLogin(widget.platform);
      if (!mounted) {
        return;
      }
      setState(() {
        _session = session;
        _starting = false;
      });
      _schedulePoll();
    } on PlatformAuthException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _starting = false;
        _error = error.message;
      });
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _starting = false;
        _error = '二维码获取失败：$error';
      });
    }
  }

  void _schedulePoll() {
    _timer?.cancel();
    _timer = Timer(const Duration(seconds: 2), _poll);
  }

  Future<void> _poll({bool showChecking = false}) async {
    if (_polling) {
      return;
    }
    final session = _session;
    if (session == null || !mounted) {
      return;
    }
    // 本地到期后仍允许最后一次检查：用户可能在到期前一刻完成了确认。
    final expiredLocally = DateTime.now().isAfter(session.expiresAt);

    _polling = true;
    if (showChecking && mounted) {
      setState(() => _checking = true);
    }
    try {
      final result = await ref
          .read(accountsControllerProvider.notifier)
          .pollLogin(session);
      if (!mounted) {
        return;
      }
      setState(() {
        _session = result.session ?? session;
        _status = result.status;
        _error = null;
      });
      switch (result.status) {
        case PlatformQrStatus.pending:
        case PlatformQrStatus.scanned:
        case PlatformQrStatus.confirmed:
          if (expiredLocally) {
            setState(() => _status = PlatformQrStatus.expired);
          } else {
            _schedulePoll();
          }
          break;
        case PlatformQrStatus.success:
          if (ModalRoute.of(context)?.isCurrent ?? false) {
            Navigator.of(context).pop(true);
          }
          break;
        case PlatformQrStatus.expired:
        case PlatformQrStatus.refused:
          break;
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _error = error is PlatformAuthException ? error.message : '网络异常，正在重试…';
        if (expiredLocally) {
          _status = PlatformQrStatus.expired;
        }
      });
      if (!expiredLocally) {
        _schedulePoll();
      }
    } finally {
      _polling = false;
      if (mounted && _checking) {
        setState(() => _checking = false);
      }
    }
  }

  /// 扫码所用 App：QQ 音乐账号需使用手机 QQ 扫码，其余平台使用各自的 App。
  String get _scanAppName {
    return widget.platform == SearchPlatform.qqMusic
        ? '手机 QQ'
        : '${widget.platform.brandName} App';
  }

  String get _hint {
    return switch (_status) {
      PlatformQrStatus.pending => '请使用$_scanAppName 扫描二维码',
      PlatformQrStatus.scanned || PlatformQrStatus.confirmed => '已扫码，请在手机上确认登录',
      PlatformQrStatus.success => '登录成功',
      PlatformQrStatus.expired => '二维码已过期，请刷新后重试',
      PlatformQrStatus.refused => '已在手机上取消登录',
    };
  }

  bool get _canRetry {
    return !_starting &&
        (_status == PlatformQrStatus.expired ||
            _status == PlatformQrStatus.refused ||
            (_error != null && _session == null));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brand = widget.platform.brand;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: brand.backgroundFor(theme.brightness),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    brand.icon,
                    size: 22,
                    color: brand.foregroundFor(theme.brightness),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '登录${widget.platform.brandName}',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Opacity(
              opacity:
                  _status == PlatformQrStatus.expired ||
                      _status == PlatformQrStatus.refused
                  ? 0.25
                  : 1,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SizedBox(width: 220, height: 220, child: _buildQr()),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            if (_checking) ...[
              const SizedBox(height: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 1.6),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '正在检查登录状态…',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 6),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.error),
              ),
            ],
            if (_session != null &&
                !_starting &&
                _status != PlatformQrStatus.expired &&
                _status != PlatformQrStatus.refused) ...[
              const SizedBox(height: 4),
              TextButton(
                onPressed: () {
                  _timer?.cancel();
                  unawaited(_poll(showChecking: true));
                },
                child: const Text('已完成扫码？立即检查'),
              ),
            ],
            if (_canRetry) ...[
              const SizedBox(height: 14),
              FilledButton.tonalIcon(
                onPressed: _start,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: const Text('刷新二维码'),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              '登录信息仅保存在本机安全存储中，不会上传到非官方服务端。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQr() {
    if (_starting) {
      return const Center(child: CircularProgressIndicator());
    }
    final session = _session;
    if (session == null) {
      return Icon(
        Icons.qr_code_2_rounded,
        size: 96,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      );
    }

    final image = session.qrImage;
    if (image != null && image.startsWith('http')) {
      return Image.network(
        image,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => _buildQrCode(session),
      );
    }
    final bytes = _decodeDataUrl(image);
    if (bytes != null) {
      return Image.memory(bytes, fit: BoxFit.contain, gaplessPlayback: true);
    }
    return _buildQrCode(session);
  }

  Widget _buildQrCode(PlatformQrLogin session) {
    if (session.qrContent.isEmpty) {
      return Center(
        child: Text(
          '二维码加载失败',
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
    }
    return QrImageView(
      data: session.qrContent,
      version: QrVersions.auto,
      size: 220,
      gapless: true,
      backgroundColor: Colors.white,
      padding: EdgeInsets.zero,
    );
  }

  static Uint8List? _decodeDataUrl(String? value) {
    if (value == null || !value.startsWith('data:image')) {
      return null;
    }
    final comma = value.indexOf(',');
    if (comma < 0) {
      return null;
    }
    try {
      return base64Decode(value.substring(comma + 1));
    } on FormatException {
      return null;
    }
  }
}
