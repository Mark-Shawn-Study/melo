import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../accounts/accounts_controller.dart';
import '../../accounts/platform_brand.dart';
import '../../search/data/search_platform.dart';
import '../data/online_library_repository.dart';
import '../data/online_playlist_client.dart';

/// 打开「导入在线歌单」抽屉；解析成功时返回歌单元信息。
Future<OnlinePlaylist?> showImportOnlinePlaylistSheet(BuildContext context) {
  return showModalBottomSheet<OnlinePlaylist>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _ImportOnlinePlaylistSheet(),
  );
}

class _ImportOnlinePlaylistSheet extends ConsumerStatefulWidget {
  const _ImportOnlinePlaylistSheet();

  @override
  ConsumerState<_ImportOnlinePlaylistSheet> createState() =>
      _ImportOnlinePlaylistSheetState();
}

class _ImportOnlinePlaylistSheetState
    extends ConsumerState<_ImportOnlinePlaylistSheet> {
  final TextEditingController _addressController = TextEditingController();
  final FocusNode _addressFocus = FocusNode();

  SearchPlatform _platform = SearchPlatform.netease;

  /// 用户手动选过平台后，不再跟随账号恢复自动切换。
  bool _platformTouched = false;
  bool _parsing = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final accounts = ref.read(accountsControllerProvider).accounts;
    final connected = connectedOnlinePlatforms(accounts);
    if (connected.isNotEmpty) {
      _platform = connected.first;
    }
  }

  @override
  void dispose() {
    _addressController.dispose();
    _addressFocus.dispose();
    super.dispose();
  }

  void _selectPlatform(SearchPlatform platform) {
    if (platform == _platform) {
      return;
    }
    setState(() {
      _platform = platform;
      _platformTouched = true;
      _error = null;
    });
  }

  Future<void> _parse() async {
    if (_parsing) {
      return;
    }
    final address = _addressController.text.trim();
    if (address.isEmpty) {
      setState(() => _error = '请粘贴歌单链接或歌单 ID');
      _addressFocus.requestFocus();
      return;
    }

    final account = ref.read(accountsControllerProvider).accounts[_platform];
    if (account == null) {
      setState(() => _error = '请先登录${_platform.label}账号后再导入');
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _parsing = true;
      _error = null;
    });

    try {
      final playlist = await ref
          .read(onlineLibraryRepositoryProvider)
          .resolvePlaylist(
            platform: _platform,
            account: account,
            address: address,
          );
      if (!mounted) {
        return;
      }
      // 用户在解析期间可能已下拉关闭抽屉，避免误关下层页面。
      if (ModalRoute.of(context)?.isActive ?? false) {
        Navigator.of(context).pop(playlist);
      }
    } catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _parsing = false;
        _error = error is OnlinePlaylistException
            ? error.message
            : '解析失败，请检查链接后重试';
      });
    }
  }

  String get _addressHint => switch (_platform) {
    SearchPlatform.netease => '支持 music.163.com 的歌单链接或歌单 ID',
    SearchPlatform.qqMusic => '支持 y.qq.com 的歌单链接或歌单 ID',
    SearchPlatform.kugou => '支持酷狗分享链接、collection_ / gcid_ 标识或歌单 ID',
    SearchPlatform.podcast => '播客不支持导入在线歌单',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final accounts = ref.watch(
      accountsControllerProvider.select((state) => state.accounts),
    );

    ref.listen(accountsControllerProvider.select((state) => state.accounts), (
      previous,
      next,
    ) {
      if (_platformTouched) {
        return;
      }
      final connected = connectedOnlinePlatforms(next);
      if (connected.isNotEmpty && !connected.contains(_platform)) {
        setState(() => _platform = connected.first);
      }
    });

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 4, 20, 24 + bottomInset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.playlist_add_rounded,
                    size: 22,
                    color: scheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '导入在线歌单',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '选择平台并粘贴歌单链接，解析成功后进入歌单详情。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final platform in SearchPlatform.streamingPlatforms)
                  _PlatformChoice(
                    platform: platform,
                    selected: platform == _platform,
                    onTap: () => _selectPlatform(platform),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _addressController,
              focusNode: _addressFocus,
              enabled: !_parsing,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              onSubmitted: (_) => _parse(),
              onChanged: (_) {
                if (_error != null) {
                  setState(() => _error = null);
                } else {
                  setState(() {});
                }
              },
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
              ),
              decoration: InputDecoration(
                hintText: '粘贴歌单链接或歌单 ID',
                hintStyle: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.5),
                ),
                prefixIcon: Icon(
                  Icons.link_rounded,
                  size: 20,
                  color: scheme.onSurfaceVariant,
                ),
                suffixIcon: _addressController.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () {
                          _addressController.clear();
                          setState(() => _error = null);
                          _addressFocus.requestFocus();
                        },
                        tooltip: '清空',
                        icon: Icon(
                          Icons.close_rounded,
                          size: 18,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide.none,
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 14,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _addressHint,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
              ),
            ),
            if (!accounts.containsKey(_platform)) ...[
              const SizedBox(height: 6),
              Text(
                '${_platform.label}尚未登录，请先在设置中登录账号。',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.tertiary,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline_rounded,
                    size: 16,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: _parsing ? null : _parse,
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: _parsing
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        '解析',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlatformChoice extends StatelessWidget {
  const _PlatformChoice({
    required this.platform,
    required this.selected,
    required this.onTap,
  });

  final SearchPlatform platform;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brand = platform.brand;
    final background = selected
        ? brand.backgroundFor(theme.brightness)
        : scheme.surfaceContainerHigh;
    final foreground = selected
        ? brand.foregroundFor(theme.brightness)
        : scheme.onSurfaceVariant;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: selected
              ? foreground.withValues(alpha: 0.35)
              : Colors.transparent,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const StadiumBorder(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(brand.icon, size: 18, color: foreground),
                const SizedBox(width: 6),
                Text(
                  platform.label,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: foreground,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
