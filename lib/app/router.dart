import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../features/auth/melo_auth_page.dart';
import '../features/discover/discover_page.dart';
import '../features/discover/listening_stats_page.dart';
import '../features/discover/my_recommendations_page.dart';
import '../features/discover/podcast_history_page.dart';
import '../features/discover/rem_playlist_page.dart';
import '../features/history/recently_played_page.dart';
import '../features/library/add_songs_page.dart';
import '../features/library/data/online_playlist_models.dart';
import '../features/library/online_playlist_detail_page.dart';
import '../features/library/playlist_editor_page.dart';
import '../features/library/library_models.dart';
import '../features/library/library_page.dart';
import '../features/library/playlist_detail_page.dart';
import '../features/player/lyrics_page.dart';
import '../features/player/player_page.dart';
import '../features/player/widgets/mini_player_bar.dart';
import '../features/search/search_page.dart';
import '../features/settings/accounts_page.dart';
import '../features/settings/donation_page.dart';
import '../features/settings/melo_account_page.dart';
import '../features/settings/open_source_licenses_page.dart';
import '../features/settings/settings_article.dart';
import '../features/settings/settings_article_page.dart';
import '../features/settings/settings_category.dart';
import '../features/settings/settings_category_page.dart';
import '../features/settings/settings_page.dart';
import '../shared/layout/bottom_chrome.dart';
import 'page_transitions.dart';
import 'widgets/floating_navigation_bar.dart';

part 'router.g.dart';

/// 根导航入口：自动更新等全局提示需要在任意页面打开弹层。
final appNavigatorKey = GlobalKey<NavigatorState>();

@Riverpod(keepAlive: true)
GoRouter router(Ref ref) {
  return GoRouter(
    navigatorKey: appNavigatorKey,
    initialLocation: '/discover',
    routes: [
      StatefulShellRoute(
        pageBuilder: (context, state, navigationShell) => _meloPage(
          state,
          AppShell(navigationShell: navigationShell),
          withMiniPlayer: false,
        ),
        navigatorContainerBuilder: (context, navigationShell, children) =>
            MeloBranchContainer(
              navigationShell: navigationShell,
              children: children,
            ),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/discover',
                pageBuilder: (context, state) => _meloPage(
                  state,
                  const DiscoverPage(),
                  withMiniPlayer: false,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/library',
                pageBuilder: (context, state) => _meloPage(
                  state,
                  const LibraryPage(),
                  withMiniPlayer: false,
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                pageBuilder: (context, state) => _meloPage(
                  state,
                  const SettingsPage(),
                  withMiniPlayer: false,
                ),
              ),
            ],
          ),
        ],
      ),
      for (final category in SettingsCategory.values)
        if (category != SettingsCategory.accounts)
          GoRoute(
            path: category.path,
            pageBuilder: (context, state) =>
                _meloPage(state, SettingsCategoryPage(category: category)),
          ),
      GoRoute(
        path: SettingsCategory.accounts.path,
        pageBuilder: (context, state) => _meloPage(state, const AccountsPage()),
      ),
      GoRoute(
        path: '/settings/account',
        pageBuilder: (context, state) =>
            _meloPage(state, const MeloAccountPage()),
      ),
      GoRoute(
        path: '/settings/account/auth',
        pageBuilder: (context, state) => _meloPage(state, const MeloAuthPage()),
      ),
      GoRoute(
        path: '/settings/account/recommendations',
        pageBuilder: (context, state) =>
            _meloPage(state, const MyRecommendationsPage()),
      ),
      GoRoute(
        path: '/settings/article/:article',
        pageBuilder: (context, state) {
          final article =
              SettingsArticle.fromName(state.pathParameters['article']) ??
              SettingsArticle.help;
          return _meloPage(state, SettingsArticlePage(article: article));
        },
      ),
      GoRoute(
        path: '/settings/licenses',
        pageBuilder: (context, state) =>
            _meloPage(state, const OpenSourceLicensesPage()),
      ),
      GoRoute(
        path: '/settings/licenses/:package',
        pageBuilder: (context, state) => _meloPage(
          state,
          OpenSourceLicenseDetailPage(
            package: state.pathParameters['package']!,
          ),
        ),
      ),
      GoRoute(
        path: '/settings/donation',
        pageBuilder: (context, state) => _meloPage(state, const DonationPage()),
      ),
      GoRoute(
        path: '/search',
        pageBuilder: (context, state) => _meloPage(state, const SearchPage()),
      ),
      GoRoute(
        path: '/listening-stats',
        pageBuilder: (context, state) =>
            _meloPage(state, const ListeningStatsPage()),
      ),
      GoRoute(
        path: '/recently-played',
        pageBuilder: (context, state) =>
            _meloPage(state, const RecentlyPlayedPage()),
      ),
      GoRoute(
        path: '/rem',
        pageBuilder: (context, state) =>
            _meloPage(state, const RemPlaylistPage()),
      ),
      GoRoute(
        path: '/podcast-history',
        pageBuilder: (context, state) =>
            _meloPage(state, const PodcastHistoryPage()),
      ),
      GoRoute(
        path: '/playlists/new',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _meloPage(
            state,
            PlaylistEditorPage.create(
              initialSong: extra is LibrarySong ? extra : null,
            ),
            withMiniPlayer: false,
          );
        },
      ),
      GoRoute(
        path: '/playlists/:id/edit',
        pageBuilder: (context, state) => _meloPage(
          state,
          PlaylistEditorPage.edit(playlistId: state.pathParameters['id']!),
          withMiniPlayer: false,
        ),
      ),
      GoRoute(
        path: '/playlists/:id/add',
        pageBuilder: (context, state) => _meloPage(
          state,
          AddSongsPage(playlistId: state.pathParameters['id']!),
          withMiniPlayer: false,
        ),
      ),
      GoRoute(
        path: '/playlists/:id/add/source/:sourceId',
        pageBuilder: (context, state) => _meloPage(
          state,
          AddSongsSourcePage(
            playlistId: state.pathParameters['id']!,
            sourceId: state.pathParameters['sourceId']!,
          ),
          withMiniPlayer: false,
        ),
      ),
      GoRoute(
        path: '/online-playlists/:platform',
        pageBuilder: (context, state) {
          final extra = state.extra;
          return _meloPage(
            state,
            extra is OnlinePlaylist
                ? OnlinePlaylistDetailPage(playlist: extra)
                : const OnlinePlaylistUnavailablePage(),
          );
        },
      ),
      GoRoute(
        path: '/playlists/:id',
        pageBuilder: (context, state) => _meloPage(
          state,
          PlaylistDetailPage(playlistId: state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/player',
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          child: const PlayerPage(),
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.06),
                end: Offset.zero,
              ).animate(curved),
              child: FadeTransition(opacity: curved, child: child),
            );
          },
        ),
      ),
      GoRoute(
        path: '/lyrics',
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          // 非不透明路由：歌词页四周的圆角会露出下面的播放页。
          opaque: false,
          child: const LyricsPage(),
          transitionDuration: const Duration(milliseconds: 420),
          reverseTransitionDuration: const Duration(milliseconds: 320),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: Curves.easeOutCubic,
              reverseCurve: Curves.easeInCubic,
            );
            return FadeTransition(
              opacity: curved,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.05),
                  end: Offset.zero,
                ).animate(curved),
                child: ScaleTransition(
                  scale: Tween<double>(begin: 0.94, end: 1).animate(curved),
                  child: child,
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

/// 显式创建 [MaterialPage]，确保页面使用 [PageTransitionsTheme] 中的转场。
///
/// go_router 18 的 `builder` 在部分 MaterialApp 组合下会退化成
/// `NoTransitionPage`，因此统一改用 `pageBuilder` + [MaterialPage]。
///
/// 除底部导航外壳与歌单编辑类页面外，其余页面默认附带常驻迷你播放器
/// （[withMiniPlayer]），保证在搜索、歌单等二级页面也能一步回到播放页；
/// 播放页与歌词页使用自定义转场页，不经过这里，因此不会重复出现。
MaterialPage<void> _meloPage(
  GoRouterState state,
  Widget child, {
  bool withMiniPlayer = true,
}) {
  return MaterialPage<void>(
    key: state.pageKey,
    name: state.name ?? state.path,
    arguments: <String, String>{
      ...state.pathParameters,
      ...state.uri.queryParameters,
    },
    restorationId: state.pageKey.value,
    child: withMiniPlayer ? _PageWithMiniPlayer(child: child) : child,
  );
}

/// 给二级页面挂上悬浮迷你播放器。
///
/// 播放器像 Tab 页一样浮在内容之上，不额外铺底、不占据布局空间；
/// 页面底部安全区加上播放器高度作为内容内边距下发给页面，
/// 列表滚到底时仍能完整露出，滚动过程中内容从播放器下方穿过。
class _PageWithMiniPlayer extends StatelessWidget {
  const _PageWithMiniPlayer({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);

    return Stack(
      children: [
        Positioned.fill(
          child: MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(
                bottom:
                    media.padding.bottom +
                    BottomChrome.miniPlayerHeight +
                    BottomChrome.bottomMargin,
              ),
            ),
            child: child,
          ),
        ),
        Positioned(
          left: BottomChrome.horizontalMargin,
          right: BottomChrome.horizontalMargin,
          bottom: 0,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.only(bottom: BottomChrome.bottomMargin),
              child: const MiniPlayerBar(),
            ),
          ),
        ),
      ],
    );
  }
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(child: navigationShell),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  BottomChrome.horizontalMargin,
                  0,
                  BottomChrome.horizontalMargin,
                  BottomChrome.bottomMargin,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MiniPlayerBar(),
                    const SizedBox(height: BottomChrome.gap),
                    FloatingNavigationBar(
                      selectedIndex: navigationShell.currentIndex,
                      onSelected: (index) => navigationShell.goBranch(
                        index,
                        initialLocation: index == navigationShell.currentIndex,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
