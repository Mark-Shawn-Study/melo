import '../../search/data/search_platform.dart';
import 'playback_source.dart';

/// 播放音质档位。
///
/// 各平台官方接口的音质参数并不相同，因此由客户端按目标平台生成，
/// 并在直链不可用时按从高到低依次回退。
enum PlaybackQuality {
  standard('标准'),
  high('高'),
  lossless('无损');

  const PlaybackQuality(this.label);

  final String label;

  /// 该档位在 [platform] 上对应的官方音质参数与容器格式。
  SongQualityParam variantFor(SearchPlatform platform) {
    return switch (platform) {
      SearchPlatform.netease => switch (this) {
        PlaybackQuality.standard => const SongQualityParam(
          param: 'standard',
          format: 'mp3',
        ),
        PlaybackQuality.high => const SongQualityParam(
          param: 'exhigh',
          format: 'mp3',
        ),
        PlaybackQuality.lossless => const SongQualityParam(
          param: 'lossless',
          format: 'flac',
        ),
      },
      SearchPlatform.qqMusic => switch (this) {
        PlaybackQuality.standard => const SongQualityParam(
          param: 'M500',
          format: 'mp3',
        ),
        PlaybackQuality.high => const SongQualityParam(
          param: 'M800',
          format: 'mp3',
        ),
        PlaybackQuality.lossless => const SongQualityParam(
          param: 'F000',
          format: 'flac',
        ),
      },
      SearchPlatform.kugou => switch (this) {
        PlaybackQuality.standard => const SongQualityParam(
          param: '128',
          format: 'mp3',
        ),
        PlaybackQuality.high => const SongQualityParam(
          param: '320',
          format: 'mp3',
        ),
        PlaybackQuality.lossless => const SongQualityParam(
          param: 'flac',
          format: 'flac',
        ),
      },
      // 播客只有上传时的原始音频，不参与平台音质档位。
      SearchPlatform.podcast => const SongQualityParam(
        param: 'standard',
        format: '',
      ),
    };
  }

  /// 从当前档位开始、按音质从高到低排列的参数序列。
  ///
  /// 客户端按顺序尝试，高音质不可用时自动回退到下一档。
  List<SongQualityParam> variantsFor(SearchPlatform platform) {
    final fallbacks = switch (this) {
      PlaybackQuality.standard => const <PlaybackQuality>[],
      PlaybackQuality.high => const [PlaybackQuality.standard],
      PlaybackQuality.lossless => const [
        PlaybackQuality.high,
        PlaybackQuality.standard,
      ],
    };
    return [
      variantFor(platform),
      for (final quality in fallbacks) quality.variantFor(platform),
    ];
  }

  /// 根据实际命中的平台音质参数还原档位。
  static PlaybackQuality? fromParam(SearchPlatform platform, String param) {
    for (final quality in values) {
      if (quality.variantFor(platform).param == param) {
        return quality;
      }
    }
    return null;
  }

  /// 根据缓存索引里的音质名还原档位。
  static PlaybackQuality? fromName(String name) {
    for (final quality in values) {
      if (quality.name == name) {
        return quality;
      }
    }
    return null;
  }

  /// 从歌曲 extras 中读取各音质的文件大小（字节）。
  ///
  /// 搜索与在线歌单接口会在原始响应里给出这些数据，随歌曲保存到
  /// `extras['qualitySizes']` 后即可在音质抽屉里展示。
  static Map<PlaybackQuality, int> sizesFromExtras(
    Map<String, dynamic> extras,
  ) {
    final raw = extras['qualitySizes'];
    if (raw is! Map) {
      return const {};
    }
    final sizes = <PlaybackQuality, int>{};
    for (final quality in values) {
      final value = raw[quality.name];
      final size = value is num ? value.toInt() : null;
      if (size != null && size > 0) {
        sizes[quality] = size;
      }
    }
    return sizes;
  }
}

/// 把字节数格式化为音质抽屉里展示的易读文本。
String formatAudioSize(int bytes) {
  if (bytes <= 0) {
    return '';
  }
  const units = ['B', 'KB', 'MB', 'GB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  if (unit == 0) {
    return '${value.toInt()} B';
  }
  return '${value.toStringAsFixed(1)} ${units[unit]}';
}
