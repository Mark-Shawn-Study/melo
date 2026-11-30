import '../../search/data/search_platform.dart';

/// 从用户粘贴的链接或分享文本中提取平台歌单标识。
///
/// 平台由用户在导入抽屉中手动选择，因此这里只按所选平台的规则提取：
/// - 网易云：`/playlist?id=...`、`#/playlist?id=...`、`/playlist/...`
/// - QQ 音乐：`/playlist/...`、`/playsquare/...`、taoge 分享的 `id`
/// - 酷狗：优先取 `collection_...` / `gcid_...`，其次数字歌单 id
///
/// 也接受直接输入歌单 id。无法识别时返回 null。
String? parsePlaylistId(SearchPlatform platform, String input) {
  final text = input.trim();
  if (text.isEmpty) {
    return null;
  }
  return switch (platform) {
    SearchPlatform.netease => _parseNetease(text),
    SearchPlatform.qqMusic => _parseQq(text),
    SearchPlatform.kugou => _parseKugou(text),
    SearchPlatform.podcast => null,
  };
}

String? _parseNetease(String text) {
  if (_onlyDigits.hasMatch(text)) {
    return text;
  }
  // 歌曲 / 专辑链接也带 id 参数，必须先确认是歌单路径。
  if (!text.contains('/playlist')) {
    return null;
  }
  return RegExp(r'/playlist/(\d+)').firstMatch(text)?.group(1) ??
      RegExp(r'[?&#]id=(\d+)').firstMatch(text)?.group(1);
}

String? _parseQq(String text) {
  if (_onlyDigits.hasMatch(text)) {
    return text;
  }
  final path = RegExp(r'/(?:playlist|playsquare)/(\d+)')
      .firstMatch(text)
      ?.group(1);
  if (path != null) {
    return path;
  }
  if (RegExp(r'taoge|share/details').hasMatch(text)) {
    return RegExp(r'[?&]id=(\d+)').firstMatch(text)?.group(1);
  }
  return RegExp(r'[?&]disstid=(\d+)').firstMatch(text)?.group(1);
}

String? _parseKugou(String input) {
  // 概念版分享链接会被转义成 %3A%2F%2F 这类形式，解码后再找标识。
  final decoded = _safeDecode(input);
  for (final source in [input, decoded]) {
    final collection = RegExp(r'collection_[A-Za-z0-9]+(?:_[A-Za-z0-9]+)*')
        .firstMatch(source)
        ?.group(0);
    if (collection != null) {
      return collection;
    }
    final gcid = RegExp(
      r'gcid_[A-Za-z0-9]+',
      caseSensitive: false,
    ).firstMatch(source)?.group(0);
    if (gcid != null) {
      return gcid;
    }
  }

  final text = decoded.trim();
  if (RegExp(r'^\d{4,}$').hasMatch(text)) {
    return text;
  }
  for (final pattern in const [
    r'/(?:songlist|special)/(?:single/)?(\d{4,})',
    r'/plview/(\d{4,})',
    r'[?&](?:specialid|listid|id)=(\d{4,})',
  ]) {
    final id = RegExp(pattern).firstMatch(text)?.group(1);
    if (id != null) {
      return id;
    }
  }
  return null;
}

final _onlyDigits = RegExp(r'^\d+$');

String _safeDecode(String input) {
  try {
    return Uri.decodeComponent(input);
  } catch (_) {
    return input;
  }
}
