import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/network/http_headers.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../accounts/accounts_controller.dart';
import '../accounts/data/platform_account.dart';
import '../accounts/netease_web_login_page.dart';
import '../accounts/platform_brand.dart';
import '../accounts/widgets/platform_login_sheet.dart';
import '../search/data/search_platform.dart';
import 'settings_controller.dart';
import 'widgets/settings_tile.dart';

/// 平台页：国内主流音乐平台的关联与登录状态。
class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(accountsControllerProvider);
    final accounts = state.accounts;
    final settingsController = ref.read(settingsControllerProvider.notifier);
    final defaultSearchPlatform = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.defaultSearchPlatform,
      ),
    );
    final defaultOnlinePlatform = ref.watch(
      settingsControllerProvider.select(
        (settings) => settings.defaultOnlinePlatform,
      ),
    );
    final activeCount = accounts.values.where((item) => item.isActive).length;
    final linked = [
      for (final platform in SearchPlatform.streamingPlatforms)
        if (accounts[platform] != null) platform,
    ];
    final unlinked = [
      for (final platform in SearchPlatform.streamingPlatforms)
        if (accounts[platform] == null) platform,
    ];
    // 在线歌单需要携带已登录账号的凭据，未关联的平台无法读取数据：
    // 只允许在已关联平台中选择，尚未关联任何平台时禁用该项。
    final canPickOnlinePlatform = state.loaded && linked.isNotEmpty;
    final onlinePlatform = linked.contains(defaultOnlinePlatform)
        ? defaultOnlinePlatform
        : (linked.isEmpty ? defaultOnlinePlatform : linked.first);
    final String onlineSubtitle;
    if (!state.loaded) {
      onlineSubtitle = '正在读取已关联的平台';
    } else if (linked.isEmpty) {
      onlineSubtitle = '关联平台账号后才能获取在线歌单';
    } else if (!linked.contains(defaultOnlinePlatform)) {
      onlineSubtitle = '当前平台尚未关联，将使用已关联的平台';
    } else {
      onlineSubtitle = '进入在线歌单时优先使用的平台';
    }
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '平台',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(14, 4, 14, bottomPadding),
                children: [
                  _AccountsHero(
                    activeCount: activeCount,
                    availableCount: SearchPlatform.streamingPlatforms.length,
                  ),
                  const SizedBox(height: 14),
                  SettingsSection(
                    title: '默认平台',
                    children: [
                      SettingsChoiceTile<SearchPlatform>(
                        icon: Icons.search_rounded,
                        title: '搜索页',
                        subtitle: '进入搜索页时优先使用的平台',
                        value: defaultSearchPlatform,
                        options: SearchPlatform.streamingPlatforms,
                        labelOf: (platform) => platform.brandName,
                        onChanged: settingsController.setDefaultSearchPlatform,
                      ),
                      SettingsChoiceTile<SearchPlatform>(
                        icon: Icons.queue_music_rounded,
                        title: '在线歌单',
                        subtitle: onlineSubtitle,
                        value: onlinePlatform,
                        options: linked,
                        labelOf: (platform) => platform.brandName,
                        onChanged: canPickOnlinePlatform
                            ? settingsController.setDefaultOnlinePlatform
                            : null,
                      ),
                    ],
                  ),
                  if (state.pending.isNotEmpty) ...[
                    const _SectionHeader('等待确认'),
                    for (final entry in state.pending.entries) ...[
                      if (entry.key != state.pending.keys.first)
                        const SizedBox(height: 10),
                      _PendingLoginCard(platform: entry.key),
                    ],
                    const SizedBox(height: 14),
                  ],
                  if (!state.loaded)
                    const _AccountsLoadingCard()
                  else ...[
                    if (linked.isNotEmpty) ...[
                      const _SectionHeader('已关联服务'),
                      for (var index = 0; index < linked.length; index++) ...[
                        if (index > 0) const SizedBox(height: 10),
                        _LinkedAccountCard(
                          platform: linked[index],
                          account: accounts[linked[index]]!,
                          checking: state.checking.contains(linked[index]),
                        ),
                      ],
                      const SizedBox(height: 14),
                    ],
                    if (unlinked.isNotEmpty) ...[
                      const _SectionHeader('未关联服务'),
                      _UnlinkedServicesCard(
                        platforms: unlinked,
                        hasLinked: linked.isNotEmpty,
                      ),
                    ],
                  ],
                  const SizedBox(height: 14),
                  const _PrivacyNote(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountsHero extends StatelessWidget {
  const _AccountsHero({
    required this.activeCount,
    required this.availableCount,
  });

  final int activeCount;
  final int availableCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '已连接的账户',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '管理关联的音乐平台，并将收藏、歌单与播放记录掌握在自己手中。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroStat(label: '活跃', value: '$activeCount'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HeroStat(label: '可用', value: '$availableCount'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStat extends StatelessWidget {
  const _HeroStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
      child: Text(
        title,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _AccountsLoadingCard extends StatelessWidget {
  const _AccountsLoadingCard();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 120,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      child: const Center(child: CircularProgressIndicator()),
    );
  }
}

class _PendingLoginCard extends ConsumerWidget {
  const _PendingLoginCard({required this.platform});

  final SearchPlatform platform;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final brand = platform.brand;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: brand.backgroundFor(theme.brightness),
                  borderRadius: BorderRadius.circular(13),
                ),
                child: Icon(
                  brand.icon,
                  size: 22,
                  color: brand.foregroundFor(theme.brightness),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '正在等待${brand.name}扫码确认',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '完成扫码后会自动登录；若已在手机上确认，可立即检查。',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  onPressed: () => ref
                      .read(accountsControllerProvider.notifier)
                      .resumePendingLogins(),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(42),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: const Text('立即检查'),
                ),
              ),
              const SizedBox(width: 8),
              TextButton(
                onPressed: () => ref
                    .read(accountsControllerProvider.notifier)
                    .cancelPendingLogin(platform),
                child: const Text('取消'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LinkedAccountCard extends ConsumerWidget {
  const _LinkedAccountCard({
    required this.platform,
    required this.account,
    required this.checking,
  });

  final SearchPlatform platform;
  final PlatformAccount account;
  final bool checking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final vipLabel = account.vipLabel ?? '';
    final hasVip = vipLabel.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _AccountAvatar(platform: platform, avatarUrl: account.avatarUrl),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.displayName.isEmpty
                          ? platform.brandName
                          : account.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      platform.brandName,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _StatusChip(active: account.isActive),
            ],
          ),
          if (hasVip || checking) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (hasVip)
                  _InfoChip(
                    icon: Icons.workspace_premium_rounded,
                    label: vipLabel,
                  ),
                if (hasVip && checking) const SizedBox(width: 8),
                if (checking)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(strokeWidth: 1.6),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '正在校验',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: () => _connect(context, ref, platform),
                  icon: Icon(
                    platform == SearchPlatform.netease
                        ? Icons.language_rounded
                        : Icons.qr_code_rounded,
                    size: 18,
                  ),
                  label: Text(
                    account.isActive
                        ? '重新登录'
                        : (platform == SearchPlatform.netease
                              ? '网页登录'
                              : '扫码登录'),
                  ),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _logout(context, ref, platform),
                  icon: const Icon(Icons.link_off_rounded, size: 18),
                  label: const Text('解除关联'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(44),
                    foregroundColor: scheme.error,
                    side: BorderSide(
                      color: scheme.error.withValues(alpha: 0.4),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar({required this.platform, this.avatarUrl});

  final SearchPlatform platform;
  final String? avatarUrl;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brand = platform.brand;
    final url = _normalizeAvatarUrl(avatarUrl);

    final fallback = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: brand.backgroundFor(theme.brightness),
        shape: BoxShape.circle,
      ),
      child: Icon(
        brand.icon,
        size: 24,
        color: brand.foregroundFor(theme.brightness),
      ),
    );

    if (url == null) {
      return fallback;
    }

    return ClipOval(
      child: CachedNetworkImage(
        imageUrl: url,
        width: 48,
        height: 48,
        memCacheWidth: 144,
        fit: BoxFit.cover,
        fadeInDuration: const Duration(milliseconds: 150),
        httpHeaders: platform == SearchPlatform.netease
            ? coverImageHeaders
            : null,
        placeholder: (context, url) => fallback,
        errorWidget: (context, url, error) => fallback,
      ),
    );
  }
}

String? _normalizeAvatarUrl(String? url) {
  final value = url?.trim();
  if (value == null || value.isEmpty) {
    return null;
  }
  return value.startsWith('http://')
      ? value.replaceFirst('http://', 'https://')
      : value;
}

class _UnlinkedServicesCard extends ConsumerWidget {
  const _UnlinkedServicesCard({
    required this.platforms,
    required this.hasLinked,
  });

  final List<SearchPlatform> platforms;
  final bool hasLinked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            hasLinked ? '尝试连接更多平台' : '尚未关联任何账户',
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '连接音乐平台账号后，可在此管理收藏、歌单与播放记录。'
            '登录信息仅保存在本机。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),
          for (var index = 0; index < platforms.length; index++) ...[
            if (index > 0) const SizedBox(height: 10),
            FilledButton.tonalIcon(
              onPressed: () => _connect(context, ref, platforms[index]),
              icon: Icon(platforms[index].brand.icon, size: 18),
              label: Text('连接${platforms[index].brandName}'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                backgroundColor: scheme.secondaryContainer,
                foregroundColor: scheme.onSecondaryContainer,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.active});

  final bool active;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: active ? scheme.primaryContainer : scheme.errorContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        active ? '已连接' : '已失效',
        style: theme.textTheme.labelSmall?.copyWith(
          color: active ? scheme.onPrimaryContainer : scheme.onErrorContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: scheme.primary),
          const SizedBox(width: 4),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _PrivacyNote extends StatelessWidget {
  const _PrivacyNote();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.lock_outline_rounded,
            size: 18,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '平台账号与 Cookie 仅保存在本机安全存储中，不会上传到 Melo 服务端。',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _connect(
  BuildContext context,
  WidgetRef ref,
  SearchPlatform platform,
) async {
  // 网易云二维码接口已被风控，统一改用网页登录并读取 Cookie。
  if (platform == SearchPlatform.netease) {
    await ref
        .read(accountsControllerProvider.notifier)
        .cancelPendingLogin(platform);
    if (!context.mounted) {
      return;
    }
    await showNeteaseWebLogin(context);
    return;
  }
  await showPlatformLoginSheet(context, platform);
}

Future<void> _logout(
  BuildContext context,
  WidgetRef ref,
  SearchPlatform platform,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text('解除关联${platform.brandName}？'),
      content: const Text('将删除本机保存的账号与登录信息，可随时重新扫码登录。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('解除关联'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) {
    return;
  }
  await ref.read(accountsControllerProvider.notifier).logout(platform);
  if (context.mounted) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已解除关联${platform.brandName}')));
  }
}
