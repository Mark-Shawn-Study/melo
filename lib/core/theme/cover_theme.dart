import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import '../network/http_headers.dart';
import 'theme_presets.dart';

/// 由歌曲封面推导出的整套主题配色。
///
/// 取色与配色生成都交给 material_color_utilities：
/// 1. [QuantizerCelebi] 对封面像素做量化；
/// 2. [Score] 依据色相分布与彩度挑出最适合做主题的主色；
/// 3. [SchemeTonalSpot] 保留封面色相的同时压低彩度，生成柔和的亮/暗配色。
///
/// 播放页、歌词页和全局主题系统都从这里取色，避免各自维护一套取色算法
/// 造成视觉割裂。
class CoverTheme {
  CoverTheme._(this.seedColor, this._source, this._contrastLevel);

  /// 封面缺失或取色失败时使用的种子色。
  static const Color fallbackSeed = Color(defaultThemeSeedColorValue);

  /// 兜底主题：没有封面时维持 App 的默认紫色。
  static final CoverTheme fallback = CoverTheme.fromSeed(fallbackSeed);

  /// 固定主题色的结果缓存，避免切换主题时重复生成配色。
  static final _fixed = <int, CoverTheme>{};

  /// 已解析完成的结果，按封面地址缓存；超过上限时淘汰最久未使用的项。
  static final _resolved = <String, CoverTheme>{};
  static const _maxResolved = 64;

  /// 进行中的请求，同一封面并发请求时只加载一次。
  static final _pending = <String, Future<CoverTheme>>{};

  /// 从封面中提取出的主色。
  final Color seedColor;

  final Hct _source;
  final double _contrastLevel;

  /// 按需生成的明暗配色；通常只用到当前明暗模式的一套。
  final Map<Brightness, ColorScheme> _schemes = {};

  /// 当前明暗模式对应的配色，首次访问时才生成。
  ColorScheme schemeFor(Brightness brightness) {
    return _schemes.putIfAbsent(
      brightness,
      () => _buildScheme(
        _source,
        isDark: brightness == Brightness.dark,
        contrastLevel: _contrastLevel,
      ),
    );
  }

  /// 用指定主色生成主题。
  factory CoverTheme.fromSeed(Color seed, {double contrastLevel = 0}) {
    return CoverTheme._(seed, Hct.fromInt(seed.toARGB32()), contrastLevel);
  }

  /// 固定主题色共用同一份结果，设置页反复切换时不会重复计算配色。
  static CoverTheme fromSeedCached(Color seed) {
    return _fixed.putIfAbsent(seed.toARGB32(), () => CoverTheme.fromSeed(seed));
  }

  /// 已解析过的封面主题，未解析时为 null。
  static CoverTheme? cached(String? url) {
    if (url == null || url.isEmpty) {
      return null;
    }
    final theme = _resolved.remove(url);
    if (theme == null) {
      return null;
    }
    // 重新插入到末尾，保持 Map 的插入顺序即 LRU 顺序。
    _resolved[url] = theme;
    return theme;
  }

  /// 写入取色结果并维持容量上限。
  static void _remember(String url, CoverTheme theme) {
    _resolved
      ..remove(url)
      ..[url] = theme;
    if (_resolved.length > _maxResolved) {
      _resolved.remove(_resolved.keys.first);
    }
  }

  /// 加载封面并生成主题；失败时回落到 [fallbackTheme]，未指定时用 [fallback]。
  static Future<CoverTheme> load(
    String url, {
    Duration timeout = const Duration(seconds: 10),
    CoverTheme? fallbackTheme,
  }) {
    final resolved = _resolved[url];
    if (resolved != null) {
      return Future.value(resolved);
    }

    return _pending.putIfAbsent(url, () async {
      try {
        final image = await _loadImage(url).timeout(timeout);
        final theme = await fromImage(image);
        _remember(url, theme);
        return theme;
      } catch (_) {
        // 加载失败不写缓存，下次播放或刷新时可以重试。
        return fallbackTheme ?? fallback;
      } finally {
        _pending.remove(url);
      }
    });
  }

  /// 从已解码的封面图中提取主色并生成主题。
  static Future<CoverTheme> fromImage(ui.Image image) async {
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) {
        return fallback;
      }

      final pixels = _samplePixels(data, image.width * image.height);
      if (pixels.isEmpty) {
        return fallback;
      }

      final quantized = await QuantizerCelebi().quantize(pixels, 128);
      final scored = Score.score(
        quantized.colorToCount,
        desired: 1,
        fallbackColorARGB: fallbackSeed.toARGB32(),
      );
      return CoverTheme.fromSeed(Color(scored.first));
    } catch (_) {
      return fallback;
    }
  }

  /// 抽样像素并转成 MCU 使用的 ARGB 整数，同时丢弃透明像素。
  ///
  /// 取色图已在解码时限制到 128px 以内，这里仍按约 1.2 万个采样点做一层
  /// 保护，避免直接传入大图时量化耗时过长。
  static List<int> _samplePixels(ByteData data, int pixelCount) {
    if (pixelCount <= 0) {
      return const [];
    }

    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final stride = math.max(1, pixelCount ~/ 12000);
    final pixels = <int>[];

    for (var index = 0; index < pixelCount; index += stride) {
      final offset = index * 4;
      final alpha = bytes[offset + 3];
      if (alpha < 160) {
        continue;
      }
      pixels.add(
        (alpha << 24) |
            (bytes[offset] << 16) |
            (bytes[offset + 1] << 8) |
            bytes[offset + 2],
      );
    }
    return pixels;
  }

  static Future<ui.Image> _loadImage(String url) {
    final completer = Completer<ui.Image>();
    // 取色只需要颜色分布，限制解码尺寸可以显著减少大封面的解码与
    // toByteData 拷贝开销；与 PixelPlayer 的 128px 取色缩略图一致。
    final provider = ResizeImage(
      CachedNetworkImageProvider(url, headers: coverImageHeaders),
      width: 128,
      height: 128,
      policy: ResizeImagePolicy.fit,
    );
    final stream = provider.resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
        stream.removeListener(listener);
      },
      onError: (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  /// 把 MCU 的 [SchemeTonalSpot] 映射成 Flutter 的 [ColorScheme]。
  static ColorScheme _buildScheme(
    Hct source, {
    required bool isDark,
    required double contrastLevel,
  }) {
    final scheme = SchemeTonalSpot(
      sourceColorHct: source,
      isDark: isDark,
      contrastLevel: contrastLevel,
    );
    Color color(DynamicColor role) => Color(role.getArgb(scheme));

    return ColorScheme(
      brightness: isDark ? Brightness.dark : Brightness.light,
      primary: color(MaterialDynamicColors.primary),
      onPrimary: color(MaterialDynamicColors.onPrimary),
      primaryContainer: color(MaterialDynamicColors.primaryContainer),
      onPrimaryContainer: color(MaterialDynamicColors.onPrimaryContainer),
      primaryFixed: color(MaterialDynamicColors.primaryFixed),
      primaryFixedDim: color(MaterialDynamicColors.primaryFixedDim),
      onPrimaryFixed: color(MaterialDynamicColors.onPrimaryFixed),
      onPrimaryFixedVariant: color(MaterialDynamicColors.onPrimaryFixedVariant),
      secondary: color(MaterialDynamicColors.secondary),
      onSecondary: color(MaterialDynamicColors.onSecondary),
      secondaryContainer: color(MaterialDynamicColors.secondaryContainer),
      onSecondaryContainer: color(MaterialDynamicColors.onSecondaryContainer),
      secondaryFixed: color(MaterialDynamicColors.secondaryFixed),
      secondaryFixedDim: color(MaterialDynamicColors.secondaryFixedDim),
      onSecondaryFixed: color(MaterialDynamicColors.onSecondaryFixed),
      onSecondaryFixedVariant: color(
        MaterialDynamicColors.onSecondaryFixedVariant,
      ),
      tertiary: color(MaterialDynamicColors.tertiary),
      onTertiary: color(MaterialDynamicColors.onTertiary),
      tertiaryContainer: color(MaterialDynamicColors.tertiaryContainer),
      onTertiaryContainer: color(MaterialDynamicColors.onTertiaryContainer),
      tertiaryFixed: color(MaterialDynamicColors.tertiaryFixed),
      tertiaryFixedDim: color(MaterialDynamicColors.tertiaryFixedDim),
      onTertiaryFixed: color(MaterialDynamicColors.onTertiaryFixed),
      onTertiaryFixedVariant: color(
        MaterialDynamicColors.onTertiaryFixedVariant,
      ),
      error: color(MaterialDynamicColors.error),
      onError: color(MaterialDynamicColors.onError),
      errorContainer: color(MaterialDynamicColors.errorContainer),
      onErrorContainer: color(MaterialDynamicColors.onErrorContainer),
      outline: color(MaterialDynamicColors.outline),
      outlineVariant: color(MaterialDynamicColors.outlineVariant),
      surface: color(MaterialDynamicColors.surface),
      surfaceDim: color(MaterialDynamicColors.surfaceDim),
      surfaceBright: color(MaterialDynamicColors.surfaceBright),
      surfaceContainerLowest: color(
        MaterialDynamicColors.surfaceContainerLowest,
      ),
      surfaceContainerLow: color(MaterialDynamicColors.surfaceContainerLow),
      surfaceContainer: color(MaterialDynamicColors.surfaceContainer),
      surfaceContainerHigh: color(MaterialDynamicColors.surfaceContainerHigh),
      surfaceContainerHighest: color(
        MaterialDynamicColors.surfaceContainerHighest,
      ),
      onSurface: color(MaterialDynamicColors.onSurface),
      onSurfaceVariant: color(MaterialDynamicColors.onSurfaceVariant),
      inverseSurface: color(MaterialDynamicColors.inverseSurface),
      onInverseSurface: color(MaterialDynamicColors.inverseOnSurface),
      inversePrimary: color(MaterialDynamicColors.inversePrimary),
      shadow: color(MaterialDynamicColors.shadow),
      scrim: color(MaterialDynamicColors.scrim),
      surfaceTint: color(MaterialDynamicColors.primary),
    );
  }
}
