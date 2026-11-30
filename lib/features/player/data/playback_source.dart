/// 目标平台的一项音质参数。
///
/// [param] 使用平台官方接口的原始取值；[format] 是该音质对应的音频
/// 容器格式，用于缓存扩展名与格式回退。
class SongQualityParam {
  const SongQualityParam({required this.param, required this.format});

  final String param;
  final String format;
}

/// 一次播放所需的直链与请求参数。
class PlaybackSource {
  const PlaybackSource({
    required this.url,
    required this.quality,
    required this.headers,
    this.format,
    this.bitrate,
    this.size,
  });

  final String url;
  final String quality;
  final String? format;
  final int? bitrate;
  final int? size;
  final Map<String, String> headers;
}
