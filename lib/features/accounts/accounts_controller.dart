import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import '../search/data/search_platform.dart';
import 'data/kugou_auth_client.dart';
import 'data/netease_auth_client.dart';
import 'data/pending_login_store.dart';
import 'data/platform_account.dart';
import 'data/platform_account_store.dart';
import 'data/platform_auth_client.dart';
import 'data/qq_auth_client.dart';
import 'platform_brand.dart';

class AccountsState {
  const AccountsState({
    this.accounts = const {},
    this.loaded = false,
    this.checking = const {},
    this.pending = const {},
  });

  final Map<SearchPlatform, PlatformAccount> accounts;

  /// 是否已完成本机账号读取。
  final bool loaded;

  /// 正在校验登录态的平台。
  final Set<SearchPlatform> checking;

  /// 已生成二维码、正在等待用户确认的登录会话。
  final Map<SearchPlatform, PlatformQrLogin> pending;

  PlatformAccount? accountFor(SearchPlatform platform) => accounts[platform];

  /// 当前账号状态下能否播放该平台的歌曲。
  ///
  /// 播客音频由 Melo 服务端直接托管，不需要平台账号；其余平台必须有
  /// 已关联且未失效的账号，才能向平台换取播放直链。
  bool canPlay(SearchPlatform platform) {
    if (platform == SearchPlatform.podcast) {
      return true;
    }
    final account = accounts[platform];
    return account != null && account.isActive;
  }

  AccountsState copyWith({
    Map<SearchPlatform, PlatformAccount>? accounts,
    bool? loaded,
    Set<SearchPlatform>? checking,
    Map<SearchPlatform, PlatformQrLogin>? pending,
  }) {
    return AccountsState(
      accounts: accounts ?? this.accounts,
      loaded: loaded ?? this.loaded,
      checking: checking ?? this.checking,
      pending: pending ?? this.pending,
    );
  }
}

/// 登录结果通知：成功或后台失败，用于在任意页面弹出提示。
class LoginNotice {
  const LoginNotice({
    required this.platform,
    required this.success,
    this.message,
    this.displayName,
  });

  final SearchPlatform platform;
  final bool success;
  final String? message;
  final String? displayName;
}

class LoginNoticeController extends Notifier<LoginNotice?> {
  @override
  LoginNotice? build() => null;

  void report(LoginNotice notice) {
    state = notice;
  }
}

final loginNoticeProvider =
    NotifierProvider<LoginNoticeController, LoginNotice?>(
      LoginNoticeController.new,
    );

final platformAuthClientsProvider =
    Provider<Map<SearchPlatform, PlatformAuthClient>>((ref) {
      return {
        SearchPlatform.netease: ref.watch(neteaseAuthClientProvider),
        SearchPlatform.qqMusic: ref.watch(qqAuthClientProvider),
        SearchPlatform.kugou: ref.watch(kugouAuthClientProvider),
      };
    });

/// 平台账号的唯一读写入口：登录、持久化、校验与解绑。
class AccountsController extends Notifier<AccountsState> {
  /// 避免每次回到前台都请求平台接口。
  static const _minCheckInterval = Duration(minutes: 30);

  /// 超过这个时间的待确认会话直接丢弃。
  static const _pendingMaxAge = Duration(days: 1);
  static const _resumePollAttempts = 5;
  static const _resumePollInterval = Duration(seconds: 2);

  final _ready = Completer<void>();
  final _pending = <SearchPlatform, PlatformQrLogin>{};
  final _polling = <SearchPlatform>{};
  DateTime? _lastCheckedAt;

  @override
  AccountsState build() {
    unawaited(_restore());
    return const AccountsState();
  }

  Future<void> _restore() async {
    Map<SearchPlatform, PlatformAccount> accounts = const {};
    try {
      accounts = await ref.read(platformAccountStoreProvider).loadAll();
    } catch (error, stackTrace) {
      appLogger.e('读取平台账号失败', error: error, stackTrace: stackTrace);
    }

    Map<SearchPlatform, PlatformQrLogin> pending = const {};
    try {
      pending = await ref.read(pendingLoginStoreProvider).loadAll();
    } catch (error, stackTrace) {
      appLogger.e('读取待确认登录失败', error: error, stackTrace: stackTrace);
    }

    _pending
      ..clear()
      ..addAll(pending);
    state = AccountsState(
      accounts: accounts,
      loaded: true,
      pending: {..._pending},
    );
    if (!_ready.isCompleted) {
      _ready.complete();
    }

    if (_pending.isNotEmpty) {
      // 进程被回收后重新启动：继续完成用户在其他 App 里确认过的登录。
      unawaited(_resumePending());
    }
  }

  /// 等待本机账号读取完成；播放前需要确认是否已绑定平台账号。
  Future<void> ensureLoaded() => _ready.future;

  Future<PlatformQrLogin> startLogin(SearchPlatform platform) async {
    final session = await _client(platform).createQrLogin();
    _pending[platform] = session;
    _syncPendingState();
    await _persistPending();
    return session;
  }

  Future<PlatformQrPoll> pollLogin(
    PlatformQrLogin session, {
    bool background = false,
  }) async {
    final platform = session.platform;
    if (!_polling.add(platform)) {
      return PlatformQrPoll(
        PlatformQrStatus.pending,
        session: _pending[platform] ?? session,
      );
    }

    try {
      final result = await _client(platform).pollQrLogin(session);
      final next = result.session ?? session;
      switch (result.status) {
        case PlatformQrStatus.success:
          final account = result.account;
          if (account != null) {
            await _saveAccount(account);
          }
          _pending.remove(platform);
          _syncPendingState();
          await _persistPending();
          ref
              .read(loginNoticeProvider.notifier)
              .report(
                LoginNotice(
                  platform: platform,
                  success: true,
                  displayName: account?.displayName,
                ),
              );
          break;
        case PlatformQrStatus.expired:
        case PlatformQrStatus.refused:
          _pending.remove(platform);
          _syncPendingState();
          await _persistPending();
          if (background) {
            ref
                .read(loginNoticeProvider.notifier)
                .report(
                  LoginNotice(
                    platform: platform,
                    success: false,
                    message: result.status == PlatformQrStatus.expired
                        ? '${platform.brandName}登录二维码已过期，请重新扫码'
                        : '已取消${platform.brandName}登录',
                  ),
                );
          }
          break;
        default:
          _pending[platform] = next;
          _syncPendingState();
          if (result.status == PlatformQrStatus.scanned ||
              result.status == PlatformQrStatus.confirmed) {
            await _persistPending();
          }
      }
      return result;
    } finally {
      _polling.remove(platform);
    }
  }

  Future<void> cancelPendingLogin(SearchPlatform platform) async {
    if (_pending.remove(platform) == null) {
      return;
    }
    _syncPendingState();
    await _persistPending();
  }

  /// 用网页登录拿到的 Cookie 直接完成平台登录。
  Future<PlatformAccount> loginWithCookies(
    SearchPlatform platform,
    Map<String, String> cookies,
  ) async {
    if (cookies.isEmpty) {
      throw const PlatformAuthException('未读取到登录信息');
    }
    final pending = PlatformAccount(
      platform: platform,
      uid: '',
      displayName: '',
      cookies: cookies,
      updatedAt: DateTime.now(),
    );
    final profile = await _client(platform).fetchProfile(pending);
    final account = pending.copyWith(
      uid: profile.uid,
      displayName: profile.displayName,
      avatarUrl: profile.avatarUrl,
      vipLabel: profile.vipLabel ?? '',
      lastCheckedAt: DateTime.now(),
    );

    _pending.remove(platform);
    _syncPendingState();
    await _persistPending();
    await _saveAccount(account);
    ref
        .read(loginNoticeProvider.notifier)
        .report(
          LoginNotice(
            platform: platform,
            success: true,
            displayName: account.displayName,
          ),
        );
    return account;
  }

  /// 应用启动 / 回到前台时继续处理待确认的二维码登录。
  Future<void> resumePendingLogins() async {
    await _ready.future;
    if (_pending.isEmpty) {
      return;
    }
    await _resumePending();
  }

  Future<void> _resumePending() async {
    for (final platform in _pending.keys.toList()) {
      if (_polling.contains(platform)) {
        continue;
      }
      final pending = _pending[platform];
      if (pending == null) {
        continue;
      }
      var session = pending;
      if (DateTime.now().difference(session.expiresAt) > _pendingMaxAge) {
        _pending.remove(platform);
        _syncPendingState();
        continue;
      }

      for (var attempt = 0; attempt < _resumePollAttempts; attempt++) {
        if (!_pending.containsKey(platform)) {
          break;
        }
        try {
          final result = await pollLogin(session, background: true);
          session = result.session ?? session;
          if (result.status != PlatformQrStatus.pending &&
              result.status != PlatformQrStatus.scanned &&
              result.status != PlatformQrStatus.confirmed) {
            break;
          }
        } catch (error, stackTrace) {
          appLogger.e('恢复待确认登录失败', error: error, stackTrace: stackTrace);
          break;
        }
        if (attempt + 1 < _resumePollAttempts) {
          await Future<void>.delayed(_resumePollInterval);
        }
      }
    }
    await _persistPending();
  }

  Future<void> logout(SearchPlatform platform) async {
    if (!state.accounts.containsKey(platform)) {
      return;
    }
    final next = {...state.accounts}..remove(platform);
    state = state.copyWith(accounts: next);
    _pending.remove(platform);
    _syncPendingState();
    await Future.wait([_persist(next), _persistPending()]);
  }

  /// 校验已关联账号；默认 30 分钟内只检查一次。
  Future<void> refreshStatuses({bool force = false}) async {
    await _ready.future;
    if (state.accounts.isEmpty) {
      return;
    }
    final now = DateTime.now();
    final last = _lastCheckedAt;
    if (!force && last != null && now.difference(last) < _minCheckInterval) {
      return;
    }
    _lastCheckedAt = now;

    for (final platform in state.accounts.keys.toList()) {
      await _validate(platform);
    }
  }

  Future<void> _validate(SearchPlatform platform) async {
    final account = state.accounts[platform];
    if (account == null) {
      return;
    }
    state = state.copyWith(checking: {...state.checking, platform});
    try {
      final refreshed = await _client(platform).refreshSession(account);
      await _saveAccount(refreshed);
    } on PlatformAuthException catch (error) {
      appLogger.w('校验平台账号失败：${error.message}');
      if (error.sessionExpired) {
        await _saveAccount(
          account.copyWith(
            status: PlatformAccountStatus.expired,
            lastCheckedAt: DateTime.now(),
          ),
        );
      }
    } catch (error, stackTrace) {
      appLogger.e('校验平台账号失败', error: error, stackTrace: stackTrace);
    } finally {
      state = state.copyWith(checking: {...state.checking}..remove(platform));
    }
  }

  Future<void> _saveAccount(PlatformAccount account) async {
    final merged = _mergeWithExisting(
      state.accounts[account.platform],
      account,
    );
    final next = {...state.accounts, account.platform: merged};
    state = state.copyWith(accounts: next);
    await _persist(next);
  }

  /// 重新登录时的合并策略：只有新登录拿到可用资料，才覆盖旧账号的展示信息。
  ///
  /// Cookie 与附加快照始终使用新登录结果；若新账号还没取到资料（uid 为空、
  /// 昵称仍是占位文案）或缺少头像，就沿用旧账号的昵称与头像，
  /// 避免重新登录失败后账号页上的信息被抹掉。
  static PlatformAccount _mergeWithExisting(
    PlatformAccount? previous,
    PlatformAccount incoming,
  ) {
    if (previous == null) {
      return incoming;
    }
    final sameAccount =
        incoming.uid.isEmpty ||
        previous.uid.isEmpty ||
        previous.uid == incoming.uid;
    if (!sameAccount) {
      return incoming;
    }

    final usePreviousName = _isPlaceholderName(
      incoming.platform,
      incoming.displayName,
    );
    final preserveName =
        usePreviousName &&
        previous.displayName.isNotEmpty &&
        !_isPlaceholderName(previous.platform, previous.displayName);
    final previousAvatar = previous.avatarUrl ?? '';
    final preserveAvatar = (incoming.avatarUrl ?? '').isEmpty;

    return incoming.copyWith(
      uid: incoming.uid.isEmpty ? previous.uid : incoming.uid,
      displayName: preserveName ? previous.displayName : incoming.displayName,
      avatarUrl: preserveAvatar ? previousAvatar : incoming.avatarUrl,
    );
  }

  /// 平台在取不到资料时会用「平台名 + 用户 ID」之类的占位昵称。
  static bool _isPlaceholderName(SearchPlatform platform, String name) {
    final value = name.trim();
    if (value.isEmpty) {
      return true;
    }
    return switch (platform) {
      SearchPlatform.netease =>
        value == '网易云音乐账号' || value.startsWith('网易云用户 '),
      SearchPlatform.qqMusic => value.startsWith('QQ音乐用户 '),
      SearchPlatform.kugou => value.startsWith('酷狗用户 '),
      SearchPlatform.podcast => false,
    };
  }

  Future<void> _persist(Map<SearchPlatform, PlatformAccount> accounts) async {
    try {
      await ref.read(platformAccountStoreProvider).saveAll(accounts);
    } catch (error, stackTrace) {
      appLogger.e('保存平台账号失败', error: error, stackTrace: stackTrace);
    }
  }

  Future<void> _persistPending() async {
    try {
      await ref.read(pendingLoginStoreProvider).saveAll(_pending);
    } catch (error, stackTrace) {
      appLogger.e('保存待确认登录失败', error: error, stackTrace: stackTrace);
    }
  }

  void _syncPendingState() {
    state = state.copyWith(pending: {..._pending});
  }

  PlatformAuthClient _client(SearchPlatform platform) {
    final client = ref.read(platformAuthClientsProvider)[platform];
    if (client == null) {
      throw const PlatformAuthException('暂不支持该平台账号');
    }
    return client;
  }
}

final accountsControllerProvider =
    NotifierProvider<AccountsController, AccountsState>(AccountsController.new);

/// 应用启动时保持账号控制器存活并触发一次登录态校验。
final accountsPrewarmProvider = Provider<void>((ref) {
  final controller = ref.watch(accountsControllerProvider.notifier);
  unawaited(controller.refreshStatuses());
});
