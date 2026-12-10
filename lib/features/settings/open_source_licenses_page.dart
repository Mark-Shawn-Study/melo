import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import 'data/open_source_licenses.dart';

/// 开源许可列表页：按依赖展示许可标签，点击进入许可全文。
class OpenSourceLicensesPage extends ConsumerWidget {
  const OpenSourceLicensesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '开源许可',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ref
                  .watch(ossLicensesProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stackTrace) => const _LicensesStatus(
                      icon: Icons.article_outlined,
                      message: '无法读取开源许可',
                    ),
                    data: (packages) {
                      if (packages.isEmpty) {
                        return const _LicensesStatus(
                          icon: Icons.article_outlined,
                          message: '暂无开源许可信息',
                        );
                      }
                      return ListView.builder(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
                        itemCount: packages.length + 1,
                        itemBuilder: (context, index) {
                          if (index == 0) {
                            return _LicensesHeader(count: packages.length);
                          }
                          final package = packages[index - 1];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _LicensePackageCard(
                              package: package,
                              onTap: () => context.push(
                                '/settings/licenses/'
                                '${Uri.encodeComponent(package.package)}',
                              ),
                            ),
                          );
                        },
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

/// 开源许可详情页：展示指定依赖的许可全文。
class OpenSourceLicenseDetailPage extends ConsumerWidget {
  const OpenSourceLicenseDetailPage({super.key, required this.package});

  final String package;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: ossDisplayName(package),
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ref
                  .watch(ossLicensesProvider)
                  .when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, stackTrace) => const _LicensesStatus(
                      icon: Icons.article_outlined,
                      message: '无法读取开源许可',
                    ),
                    data: (packages) {
                      OssLicensePackage? item;
                      for (final candidate in packages) {
                        if (candidate.package == package) {
                          item = candidate;
                          break;
                        }
                      }
                      if (item == null) {
                        return const _LicensesStatus(
                          icon: Icons.article_outlined,
                          message: '未找到该依赖的许可信息',
                        );
                      }
                      return ListView(
                        padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
                        children: [
                          _LicenseMetaCard(item: item),
                          const SizedBox(height: 10),
                          for (final text in item.licenseTexts) ...[
                            _LicenseTextCard(text: text),
                            const SizedBox(height: 10),
                          ],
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

class _LicensesHeader extends StatelessWidget {
  const _LicensesHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Melo 的许多能力来自这些优秀的开源项目，感谢每一位维护者。',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '共 $count 个依赖',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
            ),
          ),
        ],
      ),
    );
  }
}

/// 依赖卡片：名称、包名与许可标签。
class _LicensePackageCard extends StatelessWidget {
  const _LicensePackageCard({required this.package, required this.onTap});

  final OssLicensePackage package;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      package.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      package.package,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                        fontFamily: 'monospace',
                      ),
                    ),
                    if (package.licenseTypes.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          for (final type in package.licenseTypes)
                            _LicenseChip(label: type),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.chevron_right_rounded,
                size: 24,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 详情页顶部信息卡：包名与许可标签。
class _LicenseMetaCard extends StatelessWidget {
  const _LicenseMetaCard({required this.item});

  final OssLicensePackage item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            item.package,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              fontFamily: 'monospace',
            ),
          ),
          if (item.licenseTypes.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final type in item.licenseTypes) _LicenseChip(label: type),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// 许可全文卡片：等宽字体、可选中复制。
class _LicenseTextCard extends StatelessWidget {
  const _LicenseTextCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: SelectableText(
        text,
        style: theme.textTheme.bodySmall?.copyWith(
          color: scheme.onSurfaceVariant,
          fontFamily: 'monospace',
          height: 1.65,
        ),
      ),
    );
  }
}

class _LicenseChip extends StatelessWidget {
  const _LicenseChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LicensesStatus extends StatelessWidget {
  const _LicensesStatus({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            message,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
