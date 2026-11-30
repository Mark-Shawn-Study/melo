import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../../shared/widgets/segmented_tabs.dart';
import 'melo_auth_controller.dart';

enum _AuthMode { login, register }

/// Melo 账号登录 / 注册页，通过标签切换两种模式。
class MeloAuthPage extends ConsumerStatefulWidget {
  const MeloAuthPage({super.key});

  @override
  ConsumerState<MeloAuthPage> createState() => _MeloAuthPageState();
}

class _MeloAuthPageState extends ConsumerState<MeloAuthPage> {
  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _codePattern = RegExp(r'^\d{6}$');

  static const _loginSubtitle = '使用邮箱登录，管理个人资料与共享推荐';
  static const _registerSubtitle = '通过邮箱验证码注册，登录后可管理个人资料与共享推荐';

  var _formKey = GlobalKey<FormState>();
  var _emailFieldKey = GlobalKey<FormFieldState<String>>();

  final _emailController = TextEditingController();
  final _codeController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _signatureController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmController = TextEditingController();

  var _mode = _AuthMode.login;
  var _obscurePassword = true;
  var _obscureConfirm = true;
  var _sendingCode = false;
  var _codeCountdown = 0;
  Timer? _codeTimer;

  bool get _isRegister => _mode == _AuthMode.register;

  @override
  void initState() {
    super.initState();
    // initState 阶段不能修改 provider，等首帧完成后再清理上一次的登录错误。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(meloAuthControllerProvider.notifier).clearError();
      }
    });
  }

  @override
  void dispose() {
    _codeTimer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
    _nicknameController.dispose();
    _signatureController.dispose();
    _passwordController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  void _switchMode(int index) {
    if (index == _mode.index) {
      return;
    }
    setState(() {
      _mode = _AuthMode.values[index];
      // 换一个表单 key，清掉上一个模式残留的校验错误。
      _formKey = GlobalKey<FormState>();
      _emailFieldKey = GlobalKey<FormFieldState<String>>();
      _obscurePassword = true;
      _obscureConfirm = true;
    });
    ref.read(meloAuthControllerProvider.notifier).clearError();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 3),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _sendCode() async {
    FocusScope.of(context).unfocus();
    if (!(_emailFieldKey.currentState?.validate() ?? false)) {
      return;
    }
    final email = _emailController.text.trim();
    setState(() => _sendingCode = true);
    final result = await ref
        .read(meloAuthControllerProvider.notifier)
        .sendRegistrationCode(email);
    if (!mounted) {
      return;
    }
    setState(() => _sendingCode = false);
    if (!result.ok) {
      _showMessage(result.error!);
      return;
    }
    _startCodeCountdown();
    final debugCode = result.debugCode;
    if (debugCode != null) {
      // 服务端开启 EMAIL_CODE_DEBUG 时直接填入，方便本地联调。
      _codeController.text = debugCode;
      _showMessage('验证码已生成（开发模式：$debugCode）');
    } else {
      _showMessage('验证码已发送至 $email');
    }
  }

  void _startCodeCountdown() {
    _codeTimer?.cancel();
    setState(() => _codeCountdown = 60);
    _codeTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        if (_codeCountdown > 0) {
          _codeCountdown -= 1;
        }
        if (_codeCountdown == 0) {
          timer.cancel();
        }
      });
    });
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    final controller = ref.read(meloAuthControllerProvider.notifier);
    final submitted = _isRegister
        ? await controller.register(
            email: _emailController.text.trim(),
            code: _codeController.text.trim(),
            password: _passwordController.text,
            displayName: _nicknameController.text.trim(),
            signature: _signatureController.text.trim(),
          )
        : await controller.login(
            email: _emailController.text.trim(),
            password: _passwordController.text,
          );
    if (!mounted || !submitted) {
      return;
    }
    TextInput.finishAutofillContext();
    _showMessage(_isRegister ? '账号已创建' : '登录成功');
    if (context.canPop()) {
      context.pop();
    }
  }

  String? _validateEmail(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return '请输入邮箱';
    }
    if (text.length > 254 || !_emailPattern.hasMatch(text)) {
      return '请输入有效的邮箱地址';
    }
    return null;
  }

  String? _validateCode(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) {
      return '请输入验证码';
    }
    if (!_codePattern.hasMatch(text)) {
      return '验证码为 6 位数字';
    }
    return null;
  }

  String? _validateNickname(String? value) {
    final text = value?.trim() ?? '';
    if (text.runes.length > 32) {
      return '昵称最多 32 个字符';
    }
    return null;
  }

  String? _validateSignature(String? value) {
    final text = value?.trim() ?? '';
    if (text.runes.length > 64) {
      return '签名最多 64 个字符';
    }
    return null;
  }

  String? _validatePassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) {
      return '请输入密码';
    }
    final length = text.runes.length;
    if (length < 8 || length > 128) {
      return '密码需为 8-128 位';
    }
    return null;
  }

  String? _validateConfirm(String? value) {
    if (value == null || value.isEmpty) {
      return '请再次输入密码';
    }
    if (value != _passwordController.text) {
      return '两次输入的密码不一致';
    }
    return null;
  }

  InputDecoration _decoration(
    BuildContext context, {
    required String label,
    String? hint,
    Widget? suffixIcon,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(18),
      borderSide: BorderSide.none,
    );
    return InputDecoration(
      labelText: label,
      hintText: hint,
      filled: true,
      fillColor: scheme.surfaceContainerHigh,
      suffixIcon: suffixIcon,
      contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
      border: border,
      enabledBorder: border,
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.error, width: 1.2),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(18),
        borderSide: BorderSide(color: scheme.error, width: 1.6),
      ),
    );
  }

  Widget _visibilityToggle({
    required bool obscure,
    required VoidCallback onPressed,
    required bool enabled,
  }) {
    return IconButton(
      tooltip: obscure ? '显示密码' : '隐藏密码',
      onPressed: enabled ? onPressed : null,
      icon: Icon(
        obscure ? Icons.visibility_off_rounded : Icons.visibility_rounded,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(meloAuthControllerProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = auth.submitting;
    final canSendCode = !busy && !_sendingCode && _codeCountdown == 0;
    final subtitleStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: 'Melo 账号',
              leading: CircleIconButton(
                onPressed: () => context.pop(),
                tooltip: '返回',
                icon: Icons.arrow_back_rounded,
              ),
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  MediaQuery.paddingOf(context).bottom + 32,
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _isRegister ? '创建账号' : '欢迎回来',
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        // 两段副标题宽度不同，切换模式时行数可能变化。
                        // 用 IndexedStack 始终按较高的那段撑开，避免标签页
                        // 及其下方内容整体上下跳动。
                        IndexedStack(
                          alignment: AlignmentDirectional.topStart,
                          index: _isRegister ? 1 : 0,
                          children: [
                            Text(_loginSubtitle, style: subtitleStyle),
                            Text(_registerSubtitle, style: subtitleStyle),
                          ],
                        ),
                      ],
                    ),
                  ),
                  SegmentedTabs(
                    labels: const ['登录', '注册'],
                    selectedIndex: _mode.index,
                    onSelected: _switchMode,
                  ),
                  const SizedBox(height: 18),
                  AutofillGroup(
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: _emailFieldKey,
                            controller: _emailController,
                            enabled: !busy,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.email],
                            decoration: _decoration(
                              context,
                              label: '邮箱',
                              hint: 'name@example.com',
                            ),
                            validator: _validateEmail,
                          ),
                          if (_isRegister) ...[
                            const SizedBox(height: 12),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _codeController,
                                    enabled: !busy,
                                    keyboardType: TextInputType.number,
                                    textInputAction: TextInputAction.next,
                                    autofillHints: const [
                                      AutofillHints.oneTimeCode,
                                    ],
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(6),
                                    ],
                                    decoration: _decoration(
                                      context,
                                      label: '验证码',
                                      hint: '6 位数字',
                                    ),
                                    validator: _validateCode,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                SizedBox(
                                  height: 56,
                                  child: OutlinedButton(
                                    onPressed: canSendCode ? _sendCode : null,
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    child: _sendingCode
                                        ? const SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Text(
                                            _codeCountdown > 0
                                                ? '${_codeCountdown}s 后重发'
                                                : '获取验证码',
                                          ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                          if (_isRegister) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _nicknameController,
                              enabled: !busy,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.nickname],
                              decoration: _decoration(
                                context,
                                label: '昵称（选填）',
                                hint: '留空时显示为 Melo 用户',
                              ),
                              validator: _validateNickname,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _signatureController,
                              enabled: !busy,
                              textInputAction: TextInputAction.next,
                              decoration: _decoration(
                                context,
                                label: '签名（选填）',
                                hint: '一句话介绍自己',
                              ),
                              validator: _validateSignature,
                            ),
                          ],
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _passwordController,
                            enabled: !busy,
                            obscureText: _obscurePassword,
                            textInputAction: _isRegister
                                ? TextInputAction.next
                                : TextInputAction.done,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: [
                              _isRegister
                                  ? AutofillHints.newPassword
                                  : AutofillHints.password,
                            ],
                            decoration: _decoration(
                              context,
                              label: '密码',
                              hint: '至少 8 位',
                              suffixIcon: _visibilityToggle(
                                obscure: _obscurePassword,
                                enabled: !busy,
                                onPressed: () => setState(
                                  () => _obscurePassword = !_obscurePassword,
                                ),
                              ),
                            ),
                            validator: _validatePassword,
                            onFieldSubmitted: _isRegister
                                ? null
                                : (_) => _submit(),
                          ),
                          if (_isRegister) ...[
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _confirmController,
                              enabled: !busy,
                              obscureText: _obscureConfirm,
                              textInputAction: TextInputAction.done,
                              autocorrect: false,
                              enableSuggestions: false,
                              autofillHints: const [AutofillHints.newPassword],
                              decoration: _decoration(
                                context,
                                label: '确认密码',
                                hint: '再次输入密码',
                                suffixIcon: _visibilityToggle(
                                  obscure: _obscureConfirm,
                                  enabled: !busy,
                                  onPressed: () => setState(
                                    () => _obscureConfirm = !_obscureConfirm,
                                  ),
                                ),
                              ),
                              validator: _validateConfirm,
                              onFieldSubmitted: (_) => _submit(),
                            ),
                          ],
                          if (auth.error != null) ...[
                            const SizedBox(height: 16),
                            _ErrorBanner(message: auth.error!),
                          ],
                          const SizedBox(height: 24),
                          FilledButton(
                            onPressed: busy ? null : _submit,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                            ),
                            child: busy
                                ? SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.4,
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  )
                                : Text(_isRegister ? '注册并登录' : '登录'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: scheme.onErrorContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onErrorContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
