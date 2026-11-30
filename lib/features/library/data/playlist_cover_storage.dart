import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../../../core/logging/app_logger.dart';

/// 把相册选中的图片复制到应用文档目录，返回可持久化的绝对路径。
Future<String> savePlaylistCover(String sourcePath) async {
  final documents = await getApplicationDocumentsDirectory();
  final directory = Directory('${documents.path}/playlist_covers');
  if (!await directory.exists()) {
    await directory.create(recursive: true);
  }

  final dot = sourcePath.lastIndexOf('.');
  final extension = dot == -1 || sourcePath.length - dot > 6
      ? '.jpg'
      : sourcePath.substring(dot);
  final target = File(
    '${directory.path}/cover_${DateTime.now().microsecondsSinceEpoch}$extension',
  );
  await File(sourcePath).copy(target.path);
  return target.path;
}

/// 删除歌单时清理其封面文件；失败只记录日志。
Future<void> deletePlaylistCover(String? path) async {
  if (path == null || path.isEmpty) {
    return;
  }

  try {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  } catch (error, stackTrace) {
    appLogger.e('删除歌单封面失败', error: error, stackTrace: stackTrace);
  }
}
