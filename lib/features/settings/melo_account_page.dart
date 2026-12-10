import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/errors/melo_exception.dart';
import '../../shared/widgets/circle_icon_button.dart';
import '../../shared/widgets/page_header.dart';
import '../auth/data/melo_auth_models.dart';
import '../auth/melo_auth_controller.dart';
import 'widgets/settings_tile.dart';

/// Melo 账号页：展示登录状态与账号资料，并提供登录 / 退出入口。
class MeloAccountPage extends ConsumerStatefulWidget {
  const MeloAccountPage({super.key});

  @override
  ConsumerState<MeloAccountPage> createState() => _MeloAccountPageState();
}

class _MeloAccountPageState extends ConsumerState<MeloAccountPage> {
  final ImagePicker _picker = ImagePicker();

  var _updatingAvatar = false;
  var _savingProfile = false;

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(meloAuthControllerProvider);
    final account = auth.account;
    final bottomPadding = MediaQuery.paddingOf(context).bottom + 32;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            PageHeader(
              title: '账号',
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
                  if (auth.isRestoring)
                    const _AccountLoadingCard()
                  else if (account == null)
                    _GuestAccountHero(
                      onPressed: () =>
                          context.push<void>('/settings/account/auth'),
                    )
                  else
                    _SignedInAccountHero(
                      account: account,
                      avatarBusy: _updatingAvatar,
                      onEditAvatar: _pickAvatar,
                      onEditNickname: () => _showEditProfile(
                        account,
                        field: _ProfileField.nickname,
                      ),
                      onEditSignature: () => _showEditProfile(
                        account,
                        field: _ProfileField.signature,
                      ),
                    ),
                  const SizedBox(height: 14),
                  if (account != null)
                    SettingsSection(
                      title: '账号信息',
                      children: [
                        SettingsTile(
                          icon: Icons.fingerprint_rounded,
                          title: '账号 ID',
                          subtitle: account.id,
                          trailing: IconButton(
                            tooltip: '复制账号 ID',
                            onPressed: () =>
                                _copyAccountId(context, account.id),
                            icon: const Icon(Icons.copy_rounded),
                          ),
                        ),
                      ],
                    ),
                  if (account != null)
                    SettingsSection(
                      title: '我的音乐',
                      children: [
                        SettingsTile(
                          icon: Icons.send_rounded,
                          title: '我推的歌',
                          subtitle: '查看并管理你推荐到歌曲池的歌曲',
                          showChevron: true,
                          onTap: () => context.push<void>(
                            '/settings/account/recommendations',
                          ),
                        ),
                      ],
                    ),
                  if (account != null)
                    SettingsSection(
                      title: '登录',
                      children: [
                        SettingsTile(
                          icon: Icons.logout_rounded,
                          title: '退出登录',
                          subtitle: '当前设备将不再保持登录',
                          destructive: true,
                          onTap: () => _confirmLogout(context, ref),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _copyAccountId(BuildContext context, String id) async {
    await Clipboard.setData(ClipboardData(text: id));
    if (!context.mounted) {
      return;
    }
    _showMessage('账号 ID 已复制');
  }

  /// 点击昵称或签名区域：在同一个抽屉里编辑两项资料。
  Future<void> _showEditProfile(
    MeloAccount account, {
    required _ProfileField field,
  }) async {
    if (_savingProfile || _updatingAvatar) {
      return;
    }

    final draft = await showModalBottomSheet<_ProfileDraft>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) =>
          _EditProfileSheet(account: account, initialField: field),
    );
    if (draft == null || !mounted) {
      return;
    }
    if (draft.nickname == account.nickname &&
        draft.signature == account.signature) {
      return;
    }

    await _saveProfile(() async {
      await ref
          .read(meloAuthControllerProvider.notifier)
          .updateProfile(
            displayName: draft.nickname,
            signature: draft.signature,
          );
    }, successText: '资料已更新');
  }

  /// 点击头像：从相册选择图片，压缩后以 data URL 随资料一起保存。
  Future<void> _pickAvatar() async {
    if (_savingProfile || _updatingAvatar) {
      return;
    }

    XFile? picked;
    try {
      picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
    } catch (_) {
      if (mounted) {
        _showMessage('无法打开相册');
      }
      return;
    }
    if (picked == null || !mounted) {
      return;
    }

    final bytes = await picked.readAsBytes();
    if (!mounted) {
      return;
    }
    if (bytes.isEmpty || bytes.length > 256 * 1024) {
      _showMessage('图片过大，请选择更小的图片');
      return;
    }

    final dataUrl =
        'data:${_imageMimeType(bytes)};base64,${base64Encode(bytes)}';
    setState(() => _updatingAvatar = true);
    try {
      await ref
          .read(meloAuthControllerProvider.notifier)
          .updateProfile(avatar: dataUrl);
      if (mounted) {
        _showMessage('头像已更新');
      }
    } on MeloException catch (error) {
      if (mounted) {
        _showMessage(error.message);
      }
    } catch (_) {
      if (mounted) {
        _showMessage('头像更新失败，请稍后重试');
      }
    } finally {
      if (mounted) {
        setState(() => _updatingAvatar = false);
      }
    }
  }

  Future<void> _saveProfile(
    Future<void> Function() action, {
    required String successText,
  }) async {
    setState(() => _savingProfile = true);
    try {
      await action();
      if (mounted) {
        _showMessage(successText);
      }
    } on MeloException catch (error) {
      if (mounted) {
        _showMessage(error.message);
      }
    } catch (_) {
      if (mounted) {
        _showMessage('保存失败，请稍后重试');
      }
    } finally {
      if (mounted) {
        setState(() => _savingProfile = false);
      }
    }
  }

  Future<void> _confirmLogout(BuildContext context, WidgetRef ref) async {
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('退出登录？'),
        content: const Text('退出后需要重新输入邮箱和密码才能再次登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) {
      return;
    }
    await ref.read(meloAuthControllerProvider.notifier).logout();
    if (!context.mounted) {
      return;
    }
    _showMessage('已退出登录');
  }
}

String _imageMimeType(Uint8List bytes) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/jpeg';
}

typedef _ProfileDraft = ({String nickname, String signature});

enum _ProfileField { nickname, signature }

/// 昵称与个性签名的合并编辑抽屉。
///
/// 控制器随抽屉一起创建与释放，避免退场动画期间继续使用已销毁的控制器。
class _EditProfileSheet extends StatefulWidget {
  const _EditProfileSheet({required this.account, required this.initialField});

  final MeloAccount account;
  final _ProfileField initialField;

  @override
  State<_EditProfileSheet> createState() => _EditProfileSheetState();
}

class _EditProfileSheetState extends State<_EditProfileSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nickname = TextEditingController(
    text: widget.account.nickname,
  );
  late final TextEditingController _signature = TextEditingController(
    text: widget.account.signature,
  );

  @override
  void dispose() {
    _nickname.dispose();
    _signature.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    Navigator.of(context).pop<_ProfileDraft>((
      nickname: _nickname.text.trim(),
      signature: _signature.text.trim(),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '编辑资料',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nickname,
                autofocus: widget.initialField == _ProfileField.nickname,
                maxLength: 32,
                textInputAction: TextInputAction.next,
                decoration: _decoration('昵称', '输入新的昵称'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? '昵称不能为空' : null,
                onFieldSubmitted: (_) => _submit(),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _signature,
                autofocus: widget.initialField == _ProfileField.signature,
                maxLength: 64,
                maxLines: 3,
                minLines: 1,
                decoration: _decoration('个性签名', '写一句想说的话，留空即清除'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text('保存'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _decoration(String label, String hint) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    );
  }
}

class _AccountLoadingCard extends StatelessWidget {
  const _AccountLoadingCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.4),
          ),
          const SizedBox(width: 14),
          Text(
            '正在恢复登录状态',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestAccountHero extends StatelessWidget {
  const _GuestAccountHero({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHigh,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.person_rounded,
                  size: 28,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '未登录',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '登录后可管理个人资料与共享推荐',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: const Text('登录 / 注册'),
          ),
        ],
      ),
    );
  }
}

class _SignedInAccountHero extends StatelessWidget {
  const _SignedInAccountHero({
    required this.account,
    required this.avatarBusy,
    required this.onEditAvatar,
    required this.onEditNickname,
    required this.onEditSignature,
  });

  final MeloAccount account;
  final bool avatarBusy;
  final VoidCallback onEditAvatar;
  final VoidCallback onEditNickname;
  final VoidCallback onEditSignature;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final signature = account.signature.trim();

    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: avatarBusy ? null : onEditAvatar,
              customBorder: const CircleBorder(),
              child: Stack(
                children: [
                  _AccountAvatar(url: account.avatarUrl, size: 64),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: scheme.surface, width: 2),
                      ),
                      child: Icon(
                        Icons.photo_camera_rounded,
                        size: 11,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                  if (avatarBusy)
                    Positioned.fill(
                      child: ClipOval(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: 0.32),
                          child: const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.2,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _EditableProfileRow(
                    onTap: onEditNickname,
                    child: Text(
                      account.nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (account.email.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      account.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  _EditableProfileRow(
                    onTap: onEditSignature,
                    child: Text(
                      signature.isEmpty ? '点击添加个性签名' : signature,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: signature.isEmpty
                            ? scheme.onSurfaceVariant.withValues(alpha: 0.55)
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 资料卡片中可点击编辑的一行：内容 + 小号编辑图标。
class _EditableProfileRow extends StatelessWidget {
  const _EditableProfileRow({required this.onTap, required this.child});

  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: child),
            const SizedBox(width: 6),
            Icon(
              Icons.edit_rounded,
              size: 14,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountAvatar extends StatelessWidget {
  const _AccountAvatar({required this.url, required this.size});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = ColoredBox(
      color: scheme.primaryContainer,
      child: Icon(
        Icons.person_rounded,
        size: size * 0.5,
        color: scheme.onPrimaryContainer,
      ),
    );
    final data = _decodeAvatarData(url);

    return ClipOval(
      child: SizedBox(
        width: size,
        height: size,
        child: data != null
            ? Image.memory(
                data,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                errorBuilder: (context, error, stackTrace) => fallback,
              )
            : url.trim().isEmpty
            ? fallback
            : CachedNetworkImage(
                imageUrl: url,
                fit: BoxFit.cover,
                memCacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                    .round()
                    .clamp(96, 480),
                placeholder: (context, url) => fallback,
                errorWidget: (context, url, error) => fallback,
              ),
      ),
    );
  }
}

/// 解码数据库中以 data URL 保存的头像；不是 data URL 时返回 null。
Uint8List? _decodeAvatarData(String url) {
  const marker = ';base64,';
  if (!url.startsWith('data:image/')) {
    return null;
  }
  final index = url.indexOf(marker);
  if (index < 0) {
    return null;
  }
  try {
    return base64Decode(url.substring(index + marker.length));
  } catch (_) {
    return null;
  }
}
