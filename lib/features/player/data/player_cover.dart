import '../../search/data/search_platform.dart';

/// 播放页使用的高清封面地址。
///
/// 搜索结果里保存的是列表缩略图（网易云 200、QQ 150、酷狗 240），
/// 放大到播放页尺寸会明显发虚，这里按平台换成可用的最大尺寸：
/// - 网易云：去掉 `?param=` 直接取原图（通常 640~1400）；
/// - QQ 音乐：CDN 最大 800；
/// - 酷狗：CDN 最大 800。
abstract final class PlayerCover {
  static String? highRes(SearchPlatform? platform, String? url) {
    if (url == null || url.isEmpty) {
      return url;
    }

    return switch (platform) {
      SearchPlatform.netease => url.split('?').first,
      SearchPlatform.qqMusic => url.replaceFirst(
        RegExp(r'R\d+x\d+'),
        'R800x800',
      ),
      SearchPlatform.kugou => url.replaceFirst(
        RegExp(r'stdmusic/\d+/'),
        'stdmusic/800/',
      ),
      SearchPlatform.podcast => url,
      null => url,
    };
  }
}
