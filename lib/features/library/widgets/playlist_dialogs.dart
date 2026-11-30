import 'package:flutter/material.dart';

import '../library_models.dart';

/// 歌单名称输入对话框；确认时返回 trim 后的标题，取消返回 null。
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  required String title,
  String? initialValue,
  String confirmLabel = '创建',
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _PlaylistNameDialog(
      title: title,
      initialValue: initialValue,
      confirmLabel: confirmLabel,
    ),
  );
}

/// 删除歌单确认；确认返回 true。
Future<bool> showDeletePlaylistDialog(
  BuildContext context, {
  required LibraryPlaylist playlist,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('删除歌单'),
      content: Text(
        '「${playlist.title}」中的 ${playlist.songCount} 首歌曲将从音乐库移除，此操作不可撤销。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('删除'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({
    required this.title,
    required this.initialValue,
    required this.confirmLabel,
  });

  final String title;
  final String? initialValue;
  final String confirmLabel;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue ?? '')
        ..selection = TextSelection(
          baseOffset: 0,
          extentOffset: (widget.initialValue ?? '').length,
        );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _trimmed => _controller.text.trim();

  void _submit() {
    if (_trimmed.isEmpty) {
      return;
    }
    Navigator.of(context).pop(_trimmed);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: LibraryPlaylist.maxTitleLength,
        textInputAction: TextInputAction.done,
        decoration: const InputDecoration(hintText: '歌单名称'),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _trimmed.isEmpty ? null : _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
