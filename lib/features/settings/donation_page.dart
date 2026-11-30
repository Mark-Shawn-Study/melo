import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import 'data/app_remote_config.dart';

/// 捐赠支持页：展示服务端下发的收款图片。
class DonationPage extends ConsumerStatefulWidget {
  const DonationPage({super.key});

  @override
  ConsumerState<DonationPage> createState() => _DonationPageState();
}

class _DonationPageState extends ConsumerState<DonationPage> {
  late Future<AppRemoteConfig> _configFuture;

  @override
  void initState() {
    super.initState();
    _configFuture = ref.read(appRemoteConfigApiProvider).fetch();
  }

  void _reload() {
    setState(() {
      _configFuture = ref.read(appRemoteConfigApiProvider).fetch();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '捐赠支持',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: FutureBuilder<AppRemoteConfig>(
                future: _configFuture,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  if (snapshot.hasError) {
                    return _DonationStatus(
                      icon: Icons.cloud_off_rounded,
                      message: '无法获取收款图片',
                      hint: '请检查网络或 Melo 服务端后重试。',
                      onRetry: _reload,
                    );
                  }
                  final imageUrl = snapshot.data?.donationImageUrl.trim() ?? '';
                  if (imageUrl.isEmpty) {
                    return _DonationStatus(
                      icon: Icons.image_not_supported_outlined,
                      message: '开发者尚未配置收款图片',
                      hint: '可以稍后再来看看。',
                      onRetry: _reload,
                    );
                  }
                  return ListView(
                    padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
                    children: [
                      _DonationImageCard(imageUrl: imageUrl, onRetry: _reload),
                      const SizedBox(height: 12),
                      Text(
                        '感谢你愿意支持 Melo。',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 收款图片卡片：加载中显示进度，失败时可重新加载。
class _DonationImageCard extends StatelessWidget {
  const _DonationImageCard({required this.imageUrl, required this.onRetry});

  final String imageUrl;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.network(
          imageUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) {
            if (progress == null) {
              return child;
            }
            return const SizedBox(
              height: 240,
              child: Center(child: CircularProgressIndicator()),
            );
          },
          errorBuilder: (context, error, stackTrace) => SizedBox(
            height: 240,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.broken_image_outlined,
                  size: 40,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(height: 12),
                Text(
                  '图片加载失败',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(onPressed: onRetry, child: const Text('重新加载')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DonationStatus extends StatelessWidget {
  const _DonationStatus({
    required this.icon,
    required this.message,
    required this.hint,
    required this.onRetry,
  });

  final IconData icon;
  final String message;
  final String hint;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: scheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(message, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            OutlinedButton(onPressed: onRetry, child: const Text('重试')),
          ],
        ),
      ),
    );
  }
}
