import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/melo_exception.dart';
import 'data/melo_auth_api.dart';
import 'data/melo_auth_models.dart';
import 'data/melo_auth_store.dart';

enum MeloAuthStatus { restoring, signedOut, signedIn }

class MeloAuthState {
  const MeloAuthState({
    this.status = MeloAuthStatus.restoring,
    this.account,
    this.tokens,
    this.submitting = false,
    this.error,
  });

  final MeloAuthStatus status;
  final MeloAccount? account;
  final MeloAuthTokens? tokens;

  /// 登录 / 注册 / 退出请求进行中。
  final bool submitting;

  /// 最近一次操作失败的原因，用于表单内提示。
  final String? error;

  bool get isSignedIn => status == MeloAuthStatus.signedIn && account != null;

  bool get isRestoring => status == MeloAuthStatus.restoring;

  static const _unset = Object();

  MeloAuthState copyWith({
    MeloAuthStatus? status,
    MeloAccount? account,
    MeloAuthTokens? tokens,
    bool? submitting,
    Object? error = _unset,
  }) {
    return MeloAuthState(
      status: status ?? this.status,
      account: account ?? this.account,
      tokens: tokens ?? this.tokens,
      submitting: submitting ?? this.submitting,
      error: identical(error, _unset) ? this.error : error as String?,
    );
  }
}

/// 发送邮箱验证码的结果。
class EmailCodeResult {
  const EmailCodeResult.sent(this.debugCode) : error = null;

  const EmailCodeResult.failed(this.error) : debugCode = null;

  final String? debugCode;
  final String? error;

  bool get ok => error == null;
}

/// Melo 账号登录态；启动时从安全存储恢复并静默校验。
class MeloAuthController extends Notifier<MeloAuthState> {
  Future<MeloAuthTokens?>? _refreshing;

  @override
  MeloAuthState build() {
    Future<void>.microtask(_restore);
    return const MeloAuthState();
  }

  Future<bool> login({required String email, required String password}) {
    return _submit(
      () => ref
          .read(meloAuthApiProvider)
          .login(email: email, password: password),
    );
  }

  Future<bool> register({
    required String email,
    required String code,
    required String password,
    required String displayName,
    required String signature,
  }) {
    return _submit(
      () => ref
          .read(meloAuthApiProvider)
          .register(
            email: email,
            code: code,
            password: password,
            displayName: displayName,
            signature: signature,
          ),
    );
  }

  /// 发送注册邮箱验证码；失败原因直接返回给表单展示。
  Future<EmailCodeResult> sendRegistrationCode(String email) async {
    try {
      final sent = await ref
          .read(meloAuthApiProvider)
          .sendRegistrationCode(email);
      return EmailCodeResult.sent(sent.debugCode);
    } on MeloException catch (error) {
      return EmailCodeResult.failed(_messageFor(error));
    } catch (_) {
      return const EmailCodeResult.failed('无法连接服务器，请稍后重试');
    }
  }

  /// 获取可用的 access token；临近过期时先刷新并立即落盘。
  ///
  /// 未登录、刷新失败或刷新令牌已过期时返回 null。
  Future<String?> freshAccessToken() async {
    final tokens = state.tokens;
    if (state.status != MeloAuthStatus.signedIn ||
        tokens == null ||
        tokens.isRefreshExpired) {
      return null;
    }
    if (!tokens.needsRefresh) {
      return tokens.accessToken;
    }
    final refreshed = await _refreshTokens(tokens);
    return refreshed?.accessToken;
  }

  /// 同一时间只允许一个刷新请求，避免并发轮换让旧 refresh token 失效。
  Future<MeloAuthTokens?> _refreshTokens(MeloAuthTokens tokens) {
    return _refreshing ??= _performRefresh(tokens).whenComplete(() {
      _refreshing = null;
    });
  }

  Future<MeloAuthTokens?> _performRefresh(MeloAuthTokens tokens) async {
    try {
      final refreshed = await ref
          .read(meloAuthApiProvider)
          .refresh(tokens.refreshToken);
      // 刷新期间用户可能已经退出登录，此时不再把令牌写回本地。
      if (!ref.mounted || state.status != MeloAuthStatus.signedIn) {
        return refreshed;
      }
      final account = state.account;
      if (account != null) {
        await ref
            .read(meloAuthStoreProvider)
            .write(MeloAuthSession(account: account, tokens: refreshed));
      }
      if (ref.mounted && state.status == MeloAuthStatus.signedIn) {
        state = state.copyWith(tokens: refreshed);
      }
      return refreshed;
    } on MeloException catch (error) {
      if (error.code == 'INVALID_SESSION' || error.code == 'UNAUTHORIZED') {
        await ref.read(meloAuthStoreProvider).clear();
        if (ref.mounted) {
          state = const MeloAuthState(status: MeloAuthStatus.signedOut);
        }
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<void> logout() async {
    if (state.submitting) {
      return;
    }
    final tokens = state.tokens;
    state = state.copyWith(submitting: true, error: null);
    if (tokens != null) {
      try {
        final api = ref.read(meloAuthApiProvider);
        var accessToken = tokens.accessToken;
        if (tokens.needsRefresh) {
          try {
            final refreshed = await api.refresh(tokens.refreshToken);
            accessToken = refreshed.accessToken;
          } catch (_) {
            // 刷新失败也继续清理本地登录态。
          }
        }
        await api.logout(accessToken);
      } catch (_) {
        // 服务端不可达时仍然允许本地退出。
      }
    }
    await ref.read(meloAuthStoreProvider).clear();
    if (!ref.mounted) {
      return;
    }
    state = const MeloAuthState(status: MeloAuthStatus.signedOut);
  }

  /// 修改昵称、签名或头像，并同步更新本地登录缓存。
  Future<MeloAccount> updateProfile({
    String? displayName,
    String? signature,
    String? avatar,
  }) async {
    final account = await _withToken(
      (token) => ref
          .read(meloAuthApiProvider)
          .updateProfile(
            accessToken: token,
            displayName: displayName,
            signature: signature,
            avatar: avatar,
          ),
    );
    if (!ref.mounted || state.status != MeloAuthStatus.signedIn) {
      return account;
    }
    final tokens = state.tokens;
    if (tokens != null) {
      await ref
          .read(meloAuthStoreProvider)
          .write(MeloAuthSession(account: account, tokens: tokens));
    }
    if (ref.mounted) {
      state = state.copyWith(account: account);
    }
    return account;
  }

  Future<T> _withToken<T>(Future<T> Function(String token) action) async {
    final token = await freshAccessToken();
    if (token == null) {
      throw const MeloException('INVALID_SESSION', '登录状态已失效，请重新登录');
    }
    try {
      return await action(token);
    } on MeloException catch (error) {
      throw MeloException(error.code, _messageFor(error));
    } catch (_) {
      throw const MeloException('NETWORK_ERROR', '无法连接服务器，请稍后重试');
    }
  }

  void clearError() {
    if (state.error != null) {
      state = state.copyWith(error: null);
    }
  }

  Future<bool> _submit(Future<MeloAuthSession> Function() action) async {
    if (state.submitting) {
      return false;
    }
    state = state.copyWith(submitting: true, error: null);
    try {
      final session = await action();
      await ref.read(meloAuthStoreProvider).write(session);
      if (!ref.mounted) {
        return false;
      }
      state = MeloAuthState(
        status: MeloAuthStatus.signedIn,
        account: session.account,
        tokens: session.tokens,
      );
      return true;
    } on MeloException catch (error) {
      if (!ref.mounted) {
        return false;
      }
      state = state.copyWith(submitting: false, error: _messageFor(error));
      return false;
    } catch (_) {
      if (!ref.mounted) {
        return false;
      }
      state = state.copyWith(submitting: false, error: '无法连接服务器，请稍后重试');
      return false;
    }
  }

  Future<void> _restore() async {
    final store = ref.read(meloAuthStoreProvider);
    final session = await store.read();
    if (!ref.mounted) {
      return;
    }
    if (session == null) {
      state = const MeloAuthState(status: MeloAuthStatus.signedOut);
      return;
    }
    if (session.tokens.isRefreshExpired) {
      await store.clear();
      if (!ref.mounted) {
        return;
      }
      state = const MeloAuthState(status: MeloAuthStatus.signedOut);
      return;
    }

    // 先用本地缓存恢复界面，再向服务端校验并刷新资料。
    state = MeloAuthState(
      status: MeloAuthStatus.signedIn,
      account: session.account,
      tokens: session.tokens,
    );
    await _validateSession(session);
  }

  Future<void> _validateSession(MeloAuthSession session) async {
    final api = ref.read(meloAuthApiProvider);
    final store = ref.read(meloAuthStoreProvider);
    try {
      var tokens = session.tokens;
      if (tokens.needsRefresh) {
        final refreshed = await _refreshTokens(tokens);
        if (refreshed == null) {
          return;
        }
        tokens = refreshed;
        if (!ref.mounted || state.status != MeloAuthStatus.signedIn) {
          return;
        }
      }

      final account = await api.me(tokens.accessToken);
      if (!ref.mounted || state.status != MeloAuthStatus.signedIn) {
        return;
      }
      await store.write(MeloAuthSession(account: account, tokens: tokens));
      if (!ref.mounted || state.status != MeloAuthStatus.signedIn) {
        return;
      }
      state = state.copyWith(account: account, tokens: tokens);
    } on MeloException catch (error) {
      if (!ref.mounted) {
        return;
      }
      if (error.code == 'INVALID_SESSION' || error.code == 'UNAUTHORIZED') {
        await store.clear();
        if (!ref.mounted) {
          return;
        }
        state = const MeloAuthState(status: MeloAuthStatus.signedOut);
      }
      // 网络异常时保留本地缓存的登录态，等待用户下次操作时再校验。
    } catch (_) {
      // 同上。
    }
  }

  String _messageFor(MeloException error) {
    switch (error.code) {
      case 'INVALID_CREDENTIALS':
        return '用户名或密码不正确';
      case 'INVALID_CURRENT_PASSWORD':
        return '当前密码不正确';
      case 'SESSION_NOT_FOUND':
        return '该设备已退出登录';
      case 'USERNAME_TAKEN':
        return '这个用户名已被占用';
      case 'EMAIL_TAKEN':
        return '这个邮箱已被使用';
      case 'INVALID_EMAIL_CODE':
        return '验证码不正确或已过期';
      case 'EMAIL_CODE_TOO_FREQUENT':
        return '验证码发送过于频繁，请稍后再试';
      case 'EMAIL_CODE_RATE_LIMITED':
        return '验证码发送次数过多，请稍后再试';
      case 'EMAIL_NOT_CONFIGURED':
        return '邮件服务未配置，暂时无法发送验证码';
      case 'EMAIL_SEND_FAILED':
        return '验证码邮件发送失败，请稍后重试';
      case 'ACCOUNT_DISABLED':
        return '账号已被禁用，请联系管理员';
      case 'REGISTRATION_CLOSED':
        return '当前暂未开放注册';
      case 'NETWORK_ERROR':
        return '无法连接服务器，请检查网络后重试';
      case 'INVALID_RESPONSE':
        return '服务端返回的数据不完整';
      default:
        return error.message;
    }
  }
}

final meloAuthControllerProvider =
    NotifierProvider<MeloAuthController, MeloAuthState>(MeloAuthController.new);
