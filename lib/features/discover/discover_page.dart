import 'package:flutter/material.dart';

import '../../shared/layout/bottom_chrome.dart';
import '../../shared/widgets/page_header.dart';
import 'widgets/discover_carousel_section.dart';
import 'widgets/discover_search_entry.dart';
import 'widgets/listening_stats_card.dart';
import 'widgets/recently_played_section.dart';
import 'widgets/your_rem_section.dart';

class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key});

  @override
  Widget build(BuildContext context) {
    final bottomPadding =
        BottomChrome.contentInset + MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const PageHeader(title: '发现'),
            Expanded(
              child: ListView(
                padding: EdgeInsets.only(top: 4, bottom: bottomPadding),
                children: const [
                  _PageInset(child: DiscoverSearchEntry()),
                  SizedBox(height: 20),
                  _PageInset(child: YourRemSection()),
                  DiscoverCarouselSection(),
                  _PageInset(child: ListeningStatsCard()),
                  SizedBox(height: 24),
                  RecentlyPlayedSection(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 页面左右留白；「最近播放」需要通栏横向滚动，故不套这一层。
class _PageInset extends StatelessWidget {
  const _PageInset({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: child,
    );
  }
}
