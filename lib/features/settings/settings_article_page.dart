import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../shared/haptics/app_haptics.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import 'app_version.dart';
import 'settings_article.dart';

/// 关于类静态内容页：隐私政策、用户协议、帮助、鸣谢等。
class SettingsArticlePage extends ConsumerWidget {
  const SettingsArticlePage({super.key, required this.article});

  final SettingsArticle article;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;
    final version = ref
        .watch(appVersionProvider)
        .when(
          data: (value) => value,
          loading: () => '…',
          error: (error, stackTrace) => '未知',
        );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: article.title,
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 4, 16, bottomPadding),
                children: [
                  if (article == SettingsArticle.aboutMelo) ...[
                    _AboutHeroCard(version: version),
                    const SizedBox(height: 10),
                  ],
                  for (final section in article.sections) ...[
                    if (section.contributors.isNotEmpty)
                      _ContributorSection(section: section)
                    else
                      _ArticleCard(section: section),
                    const SizedBox(height: 10),
                  ],
                  if (article == SettingsArticle.feedback) ...[
                    _FeedbackActions(email: meloSupportEmail),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArticleCard extends StatelessWidget {
  const _ArticleCard({required this.section});

  final SettingsArticleSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (section.avatarAssetPath != null || section.title.isNotEmpty) ...[
            Row(
              children: [
                if (section.avatarAssetPath != null) ...[
                  ClipOval(
                    child: Image.asset(
                      section.avatarAssetPath!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) => Container(
                        width: 56,
                        height: 56,
                        color: scheme.surfaceContainerHighest,
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.person_rounded,
                          size: 28,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                if (section.title.isNotEmpty)
                  Expanded(
                    child: Text(
                      section.title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
          ],
          SelectableText(
            section.body,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
              height: 1.65,
            ),
          ),
        ],
      ),
    );
  }
}

/// 鸣谢名单：独立的分组卡片列表，沿用 PixelPlayer 的贡献者样式。
class _ContributorSection extends StatelessWidget {
  const _ContributorSection({required this.section});

  final SettingsArticleSection section;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final contributors = section.contributors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 12),
          child: Text(
            section.title,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        for (var index = 0; index < contributors.length; index++) ...[
          if (index > 0) const SizedBox(height: 3),
          _ContributorCard(
            contributor: contributors[index],
            borderRadius: _contributorShapeAt(index, contributors.length),
          ),
        ],
      ],
    );
  }
}

/// 相邻卡片的首尾保留 22 圆角、中间收窄到 8，配合 3dp 缝隙形成整组观感。
BorderRadius _contributorShapeAt(int index, int total) {
  if (total <= 1) {
    return BorderRadius.circular(22);
  }
  if (index == 0) {
    return const BorderRadius.only(
      topLeft: Radius.circular(22),
      topRight: Radius.circular(22),
      bottomLeft: Radius.circular(8),
      bottomRight: Radius.circular(8),
    );
  }
  if (index == total - 1) {
    return const BorderRadius.only(
      topLeft: Radius.circular(8),
      topRight: Radius.circular(8),
      bottomLeft: Radius.circular(22),
      bottomRight: Radius.circular(22),
    );
  }
  return BorderRadius.circular(8);
}

/// 单个贡献者：圆形头像 + 名称 + 贡献描述。
class _ContributorCard extends StatelessWidget {
  const _ContributorCard({
    required this.contributor,
    required this.borderRadius,
  });

  final SettingsContributor contributor;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: borderRadius,
      ),
      child: Row(
        children: [
          _ContributorAvatar(contributor: contributor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '@${contributor.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  contributor.role,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ContributorAvatar extends StatelessWidget {
  const _ContributorAvatar({required this.contributor});

  final SettingsContributor contributor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = contributor.name.trim();
    final initial = name.isEmpty ? '?' : name.substring(0, 1).toUpperCase();

    return Container(
      width: 48,
      height: 48,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(shape: BoxShape.circle),
      child: Image.asset(
        contributor.avatarAssetPath,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => ColoredBox(
          color: scheme.surfaceContainerHighest,
          child: Center(
            child: Text(
              initial,
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onSurfaceVariant,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 「关于 Melo」顶部的品牌卡片：渐变背景、应用图标、名称、标语与版本。
class _AboutHeroCard extends StatelessWidget {
  const _AboutHeroCard({required this.version});

  final String version;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primaryContainer,
            scheme.secondaryContainer,
            scheme.tertiaryContainer,
          ],
        ),
      ),
      child: Column(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Image.asset(
              'assets/images/app_icon.png',
              width: 72,
              height: 72,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                width: 72,
                height: 72,
                color: scheme.onPrimaryContainer.withValues(alpha: 0.12),
                alignment: Alignment.center,
                child: Icon(
                  Icons.music_note_rounded,
                  size: 36,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Melo',
            style: theme.textTheme.headlineSmall?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '基于Flutter框架构建的在线多平台音乐播放器',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onPrimaryContainer.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: scheme.onPrimaryContainer.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              '版本 $version',
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FeedbackActions extends StatelessWidget {
  const _FeedbackActions({required this.email});

  final String email;

  Future<void> _sendEmail(BuildContext context) async {
    AppHaptics.selectionClick();
    final uri = Uri(
      scheme: 'mailto',
      path: email,
      queryParameters: {'subject': 'Melo 反馈'},
    );
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }
    if (!launched && context.mounted) {
      await _copyEmail(context);
    }
  }

  Future<void> _copyEmail(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: email));
    if (!context.mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('已复制邮箱 $email')));
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            onPressed: () => _sendEmail(context),
            icon: const Icon(Icons.mail_outline_rounded, size: 18),
            label: const Text('发送邮件'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () => _copyEmail(context),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: const Text('复制邮箱'),
        ),
      ],
    );
  }
}
