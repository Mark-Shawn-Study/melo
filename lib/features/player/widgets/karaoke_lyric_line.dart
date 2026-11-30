import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/lyrics_models.dart';
import 'lyrics_clock.dart';

/// 长音词的逐字动画参数，对齐 SPICaMusic 的常量。
const _slowWordMinDurationMs = 1000;
const _slowWordCharDurationThresholdMs = 200.0;
const _slowWordAnimationRatio = 0.8;
const _slowWordMaxScaleIncrease = 0.1;
const _slowWordMaxDip = 0.5;
const _slowWordMaxFloatOffset = 4.0;
const _wordGlowAlpha = 0.3;
const _wordGlowBlurSigma = 8.0;

/// 已唱词相对基线的上抬距离。
const _wordLift = -1.5;

/// 激活行里未唱部分的透明度比例，与已唱部分保持同一颜色。
const _unsungDimAlpha = 0.32;

/// 蒙版在首尾行额外的上下余量，覆盖逐字上抬与长音词下沉。
const _maskOverflow = 6.0;

/// 一行歌词：逐字歌词在当前行使用卡拉 OK 扫描，其余行保持静态显示。
///
/// 整行只绘制一次：已唱部分保持原色并随进度轻微上抬，未唱部分由蒙版压暗
/// 到低透明度，前沿带羽化渐变，因此不会出现两层文字叠加。长音词（拉丁文
/// 等非中日韩文字）还会逐字膨胀、下沉并外发光。
class KaraokeLyricLine extends StatelessWidget {
  const KaraokeLyricLine({
    super.key,
    required this.line,
    required this.clock,
    required this.isActive,
    required this.fontSize,
    required this.sungColor,
    required this.unsungColor,
    required this.translationSungColor,
    required this.translationUnsungColor,
    required this.onTap,
    this.showTranslation = true,
    this.showRomanization = true,
    this.timeOffset = Duration.zero,
    this.translationReveal,
    this.romanizationReveal,
  });

  final LyricLine line;
  final LyricsClock clock;
  final bool isActive;
  final double fontSize;
  final Color sungColor;
  final Color unsungColor;
  final Color translationSungColor;
  final Color translationUnsungColor;
  final VoidCallback onTap;

  /// 是否显示译文；关闭后整行高度随之收缩。仅在未提供动画时生效。
  final bool showTranslation;

  /// 是否显示罗马音；关闭后整行高度随之收缩。仅在未提供动画时生效。
  final bool showRomanization;

  /// 歌词同步偏移，正值让逐字扫描提前。
  final Duration timeOffset;

  /// 译文展开/收起动画；提供后由动画值接管显隐。
  final Animation<double>? translationReveal;

  /// 罗马音展开/收起动画；提供后由动画值接管显隐。
  final Animation<double>? romanizationReveal;

  @override
  Widget build(BuildContext context) {
    // 逐字歌词由 TextPainter 直接排版，不会自动继承主题字体，这里显式合并。
    final baseStyle = DefaultTextStyle.of(context).style;

    if (line.kind == LyricLineKind.credit) {
      // 制作人信息与正文同字号，只靠透明度区分层级。
      return _wrap(
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          child: Text(
            line.text,
            style: baseStyle.merge(
              TextStyle(
                fontSize: fontSize,
                height: 1.35,
                fontWeight: FontWeight.w500,
                color: unsungColor.withValues(alpha: 0.55),
              ),
            ),
          ),
        ),
      );
    }

    final wordStyle = baseStyle.merge(
      TextStyle(
        fontSize: fontSize,
        height: 1.35,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    );
    // 逐字行始终使用同一字重，避免切换为扫描渲染时换行位置发生变化。
    final plainStyle = baseStyle.merge(
      TextStyle(
        fontSize: fontSize,
        height: 1.35,
        fontWeight: line.hasWords
            ? FontWeight.w600
            : (isActive ? FontWeight.w700 : FontWeight.w500),
        letterSpacing: 0.1,
        color: isActive ? sungColor : unsungColor,
      ),
    );
    final translationStyle = baseStyle.merge(
      TextStyle(
        fontSize: fontSize * 0.72,
        height: 1.3,
        fontWeight: FontWeight.w500,
      ),
    );

    return _wrap(
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (line.hasWords)
              _SweepText(
                words: line.words!,
                clock: clock,
                active: isActive,
                style: wordStyle,
                sungColor: sungColor,
                unsungColor: unsungColor,
                timeOffset: timeOffset,
              )
            else
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                style: plainStyle,
                child: Text(line.text),
              ),
            if (line.translation != null)
              _revealable(
                reveal: translationReveal,
                visible: showTranslation,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    if (line.hasTranslationWords)
                      _SweepText(
                        words: line.translationWords!,
                        clock: clock,
                        active: isActive,
                        style: translationStyle,
                        sungColor: translationSungColor,
                        unsungColor: translationUnsungColor,
                        timeOffset: timeOffset,
                      )
                    else
                      Text(
                        line.translation!,
                        style: translationStyle.copyWith(
                          color: isActive
                              ? translationSungColor
                              : translationUnsungColor,
                        ),
                      ),
                  ],
                ),
              ),
            if (line.romanization != null)
              _revealable(
                reveal: romanizationReveal,
                visible: showRomanization,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 2),
                    Text(
                      line.romanization!,
                      style: TextStyle(
                        fontSize: fontSize * 0.62,
                        height: 1.25,
                        fontWeight: FontWeight.w500,
                        color: unsungColor.withValues(alpha: 0.7),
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

  /// 有动画时交给动画控制显隐，没有动画时按开关直接显示或隐藏。
  Widget _revealable({
    required Animation<double>? reveal,
    required bool visible,
    required Widget child,
  }) {
    final animation = reveal;
    if (animation != null) {
      return LyricExtrasReveal(reveal: animation, child: child);
    }
    return visible ? child : const SizedBox.shrink();
  }

  Widget _wrap(Widget child) {
    // 不用 ClipRRect 包裹整行：文字的墨迹可能超出排版盒（不同字体的
    // 下伸部、放大与模糊都会溢出），硬裁剪会把罗马音等行的下沿削掉。
    // 点击水波仍通过 customBorder 保持圆角。
    return Material(
      type: MaterialType.transparency,
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        child: child,
      ),
    );
  }
}

/// 译文/罗马音的展开与收起动画。
///
/// 高度按动画值收缩，内容同时淡入淡出；收起到 0 时整块直接移除，
/// 收起过程结束前仍保留在树里，从而得到平滑的收起效果。
class LyricExtrasReveal extends StatelessWidget {
  const LyricExtrasReveal({
    super.key,
    required this.reveal,
    required this.child,
  });

  final Animation<double> reveal;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: reveal,
      child: child,
      builder: (context, child) {
        final factor = reveal.value.clamp(0.0, 1.0).toDouble();
        if (factor <= 0.001) {
          return const SizedBox.shrink();
        }
        if (factor >= 0.999) {
          return child!;
        }
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: factor,
            child: Opacity(opacity: factor, child: child),
          ),
        );
      },
    );
  }
}

/// 单行逐字扫描文本。
///
/// 排版结果按文本与样式缓存，播放位置更新引起的重建不会重复测量。
class _SweepText extends StatefulWidget {
  const _SweepText({
    required this.words,
    required this.clock,
    required this.active,
    required this.style,
    required this.sungColor,
    required this.unsungColor,
    required this.timeOffset,
  });

  final List<LyricWord> words;
  final LyricsClock clock;
  final bool active;
  final TextStyle style;
  final Color sungColor;
  final Color unsungColor;
  final Duration timeOffset;

  @override
  State<_SweepText> createState() => _SweepTextState();
}

class _SweepTextState extends State<_SweepText> {
  _SweptLayout? _layout;

  @override
  void didUpdateWidget(covariant _SweepText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.words, widget.words) ||
        oldWidget.style != widget.style ||
        oldWidget.sungColor != widget.sungColor ||
        oldWidget.unsungColor != widget.unsungColor) {
      _layout = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.words.map((word) => word.text).join();
    if (text.trim().isEmpty) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final scaler = MediaQuery.textScalerOf(context);
        final layout = _resolveLayout(maxWidth, scaler);
        return SizedBox(
          width: double.infinity,
          height: layout.height,
          child: CustomPaint(
            painter: _SweepPainter(
              layout: layout,
              clock: widget.clock,
              active: widget.active,
              timeOffset: widget.timeOffset,
            ),
          ),
        );
      },
    );
  }

  _SweptLayout _resolveLayout(double maxWidth, TextScaler scaler) {
    final cached = _layout;
    if (cached != null &&
        cached.maxWidth == maxWidth &&
        cached.textScaler == scaler) {
      return cached;
    }
    final layout = _SweptLayout.build(
      words: widget.words,
      maxWidth: maxWidth,
      textScaler: scaler,
      style: widget.style,
      sungColor: widget.sungColor,
      unsungColor: widget.unsungColor,
    );
    _layout = layout;
    return layout;
  }
}

/// 逐字文本的排版结果：未唱层整段、按视觉行切分的词片段、以及激活行才需要的逐词绘制。
class _SweptLayout {
  _SweptLayout({
    required this.words,
    required this.maxWidth,
    required this.textScaler,
    required this.sungColor,
    required this.sungStyle,
    required this.unsung,
    required this.wordStarts,
    required this.wordSegments,
    required this.rows,
  });

  final List<LyricWord> words;
  final double maxWidth;
  final TextScaler textScaler;
  final Color sungColor;
  final TextStyle sungStyle;
  final TextPainter unsung;
  final List<int> wordStarts;

  /// 每个词按视觉行切分后的片段；单词跨行时会被拆成多段。
  final List<List<_WordSegment>> wordSegments;
  final List<_SweepRow> rows;

  double get height => unsung.height;

  late final List<List<TextPainter>?> _segmentPainters =
      List<List<TextPainter>?>.filled(wordSegments.length, null);
  Map<int, _SlowWord>? _slowWords;

  /// 指定词某个片段的绘制器，仅在激活行被首次绘制时创建。
  TextPainter segmentPainter(int wordIndex, int segmentIndex) {
    final painters = _segmentPainters[wordIndex] ??= [
      for (final segment in wordSegments[wordIndex])
        TextPainter(
          text: TextSpan(text: segment.text, style: sungStyle),
          textDirection: TextDirection.ltr,
          textScaler: textScaler,
        )..layout(),
    ];
    return painters[segmentIndex];
  }

  /// 需要逐字动画的长音词；跨行词由片段绘制兜底，不参与逐字动画。
  Map<int, _SlowWord> get slowWords {
    return _slowWords ??= _buildSlowWords();
  }

  factory _SweptLayout.build({
    required List<LyricWord> words,
    required double maxWidth,
    required TextScaler textScaler,
    required TextStyle style,
    required Color sungColor,
    required Color unsungColor,
  }) {
    final text = words.map((word) => word.text).join();
    final unsung = TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(color: unsungColor),
      ),
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.left,
      textScaler: textScaler,
    )..layout(maxWidth: maxWidth);

    final starts = <int>[];
    final segments = <List<_WordSegment>>[];
    final firstTop = _lineTopOf(unsung, 0);
    var offset = 0;
    for (final word in words) {
      starts.add(offset);
      segments.add(
        _buildWordSegments(
          unsung,
          word: word,
          wordStart: offset,
          firstTop: firstTop,
        ),
      );
      offset += word.text.length;
    }

    return _SweptLayout(
      words: words,
      maxWidth: maxWidth,
      textScaler: textScaler,
      sungColor: sungColor,
      sungStyle: style.copyWith(color: sungColor),
      unsung: unsung,
      wordStarts: starts,
      wordSegments: segments,
      rows: _buildRows(segments, unsung.computeLineMetrics(), unsung.height),
    );
  }

  /// 按视觉行把词切成片段：同一片段内的字符一定落在同一视觉行。
  ///
  /// 单个词可能因为行宽不足被拆到多行；整词用一套单行排版绘制会压到词首
  /// 所在行，因此这里先按字符的行顶位置分组，绘制时逐片段落位。
  static List<_WordSegment> _buildWordSegments(
    TextPainter layout, {
    required LyricWord word,
    required int wordStart,
    required double firstTop,
  }) {
    final segments = <_WordSegment>[];
    if (word.text.isEmpty) {
      return segments;
    }

    var segmentStart = 0;
    var segmentTop = _lineTopOf(layout, wordStart) - firstTop;
    for (var index = 1; index <= word.text.length; index++) {
      final isEnd = index == word.text.length;
      final rowTop = isEnd
          ? segmentTop
          : _lineTopOf(layout, wordStart + index) - firstTop;
      if (!isEnd && (rowTop - segmentTop).abs() < 0.5) {
        continue;
      }
      final text = word.text.substring(segmentStart, index);
      if (text.isNotEmpty) {
        segments.add(
          _WordSegment(
            text: text,
            rect: _wordBox(layout, wordStart + segmentStart, wordStart + index),
            rowTop: segmentTop,
          ),
        );
      }
      segmentStart = index;
      segmentTop = rowTop;
    }
    return segments;
  }

  /// 指定字符所在视觉行的顶部位置。
  static double _lineTopOf(TextPainter layout, int offset) {
    return layout.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dy;
  }

  Map<int, _SlowWord> _buildSlowWords() {
    final result = <int, _SlowWord>{};
    for (var index = 0; index < words.length; index++) {
      final segments = wordSegments[index];
      // 跨行词由片段绘制兜底，不再做逐字符动画。
      if (segments.length != 1) {
        continue;
      }
      final word = words[index];
      final intensity = _slowWordIntensity(word);
      if (intensity <= 0) {
        continue;
      }
      final rect = segments.first.rect;
      if (rect.width <= 0 || rect.height <= 0) {
        continue;
      }

      final chars = <TextPainter>[];
      final charRects = <Rect>[];
      final start = wordStarts[index];
      for (var i = 0; i < word.text.length; i++) {
        chars.add(
          TextPainter(
            text: TextSpan(text: word.text[i], style: sungStyle),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
          )..layout(),
        );
        charRects.add(_wordBox(unsung, start + i, start + i + 1));
      }

      result[index] = _SlowWord(
        word: word,
        chars: chars,
        charRects: charRects,
        bounds: rect,
        top: segments.first.rowTop,
        scaleAmplitude: _slowWordScaleAmplitude(intensity),
        dipAmplitude: _slowWordDipAmplitude(intensity),
      );
    }
    return result;
  }

  /// 把所有词的片段按视觉行聚合成蒙版行。
  ///
  /// 蒙版直接使用整行高度，而不是字形紧框：紧框按字体度量计算，像 y、g、(
  /// 这类下伸字符的底部可能落在框外，导致那一小段没被压暗。
  static List<_SweepRow> _buildRows(
    List<List<_WordSegment>> wordSegments,
    List<ui.LineMetrics> metrics,
    double fallbackHeight,
  ) {
    final all = <(int, _WordSegment)>[];
    for (var wordIndex = 0; wordIndex < wordSegments.length; wordIndex++) {
      for (final segment in wordSegments[wordIndex]) {
        all.add((wordIndex, segment));
      }
    }
    if (all.isEmpty) {
      return const [];
    }
    all.sort((a, b) {
      final byTop = a.$2.rowTop.compareTo(b.$2.rowTop);
      if (byTop != 0) {
        return byTop;
      }
      return a.$2.rect.left.compareTo(b.$2.rect.left);
    });

    final rows = <_SweepRow>[];
    var index = 0;
    var line = 0;
    while (index < all.length) {
      final top = all[index].$2.rowTop;
      final height = line < metrics.length
          ? metrics[line].height
          : fallbackHeight;
      final segments = <_RowSegment>[];
      while (index < all.length && (all[index].$2.rowTop - top).abs() < 0.5) {
        segments.add(
          _RowSegment(wordIndex: all[index].$1, rect: all[index].$2.rect),
        );
        index++;
      }
      segments.sort((a, b) => a.rect.left.compareTo(b.rect.left));
      rows.add(_SweepRow(segments: segments, top: top, bottom: top + height));
      line++;
    }

    // 首行与末行额外留出余量，覆盖逐字上抬和长音词的下沉。
    final first = rows.first;
    rows[0] = _SweepRow(
      segments: first.segments,
      top: first.top - _maskOverflow,
      bottom: first.bottom,
    );
    final last = rows.last;
    rows[rows.length - 1] = _SweepRow(
      segments: last.segments,
      top: last.top,
      bottom: last.bottom + _maskOverflow,
    );
    return rows;
  }

  /// 取词在整段排版中的紧凑框，用于横向定位。
  static Rect _wordBox(TextPainter layout, int start, int end) {
    final boxes = layout.getBoxesForSelection(
      TextSelection(baseOffset: start, extentOffset: end),
    );
    if (boxes.isEmpty) {
      return Rect.zero;
    }

    var rect = Rect.fromLTRB(
      boxes.first.left,
      boxes.first.top,
      boxes.first.right,
      boxes.first.bottom,
    );
    for (final box in boxes.skip(1)) {
      rect = Rect.fromLTRB(
        math.min(rect.left, box.left),
        math.min(rect.top, box.top),
        math.max(rect.right, box.right),
        math.max(rect.bottom, box.bottom),
      );
    }
    return rect;
  }
}

/// 词在一个视觉行上的片段。
///
/// 单词被行宽拆到多行时，同一个词会对应多个片段；每个片段都带有自己的
/// 行顶位置，绘制时按片段落位，不会把整词压回词首所在行。
class _WordSegment {
  const _WordSegment({
    required this.text,
    required this.rect,
    required this.rowTop,
  });

  /// 该片段对应的原文子串。
  final String text;

  /// 片段在整段排版中的横向盒子。
  final Rect rect;

  /// 片段所在视觉行的顶部位置（相对首行）。
  final double rowTop;
}

class _RowSegment {
  const _RowSegment({required this.wordIndex, required this.rect});

  /// 片段所属的词下标。
  final int wordIndex;
  final Rect rect;
}

class _SweepRow {
  const _SweepRow({
    required this.segments,
    required this.top,
    required this.bottom,
  });

  /// 该视觉行上的所有词片段，按横向从左到右排序。
  final List<_RowSegment> segments;
  final double top;
  final double bottom;
}

class _SweepPosition {
  const _SweepPosition(this.index, this.progress);

  final int index;
  final double progress;

  /// 指定词的演唱比例：已唱为 1，未唱为 0。
  double progressOf(int wordIndex) {
    if (wordIndex < index) {
      return 1;
    }
    return wordIndex == index ? progress : 0;
  }

  static _SweepPosition at(List<LyricWord> words, Duration now) {
    var index = -1;
    for (var i = 0; i < words.length; i++) {
      if (words[i].start > now) {
        break;
      }
      index = i;
    }
    if (index < 0) {
      return const _SweepPosition(-1, 0);
    }

    final word = words[index];
    var end = word.end;
    if (index + 1 < words.length) {
      final nextStart = words[index + 1].start;
      if (nextStart > word.start && nextStart < end) {
        end = nextStart;
      }
    }
    final total = (end - word.start).inMilliseconds;
    if (total <= 0) {
      return _SweepPosition(index, 1);
    }
    final elapsed = (now - word.start).inMilliseconds;
    return _SweepPosition(index, (elapsed / total).clamp(0.0, 1.0));
  }
}

/// 长音词：逐字符缩放与下沉。
class _SlowWord {
  const _SlowWord({
    required this.word,
    required this.chars,
    required this.charRects,
    required this.bounds,
    required this.top,
    required this.scaleAmplitude,
    required this.dipAmplitude,
  });

  final LyricWord word;
  final List<TextPainter> chars;
  final List<Rect> charRects;
  final Rect bounds;

  /// 所在视觉行的顶部位置。
  final double top;
  final double scaleAmplitude;
  final double dipAmplitude;

  /// 单个字符的动画进度：字符依次起步，整词结束前全部完成。
  double charProgress(int index, double wordProgress) {
    final count = chars.length;
    if (count == 0) {
      return 1;
    }
    final durationMs = math
        .max(1, (word.end - word.start).inMilliseconds)
        .toDouble();
    final animationMs = durationMs * _slowWordAnimationRatio;
    final ratio = count > 1 ? index / (count - 1) : 0.5;
    final startMs = (durationMs - animationMs) * ratio;
    return ((wordProgress * durationMs - startMs) / animationMs).clamp(
      0.0,
      1.0,
    );
  }

  /// 膨胀曲线为经过三个基准点的抛物线。
  double charScale(double progress) {
    if (scaleAmplitude <= 0) {
      return 1;
    }
    return 1 + 4 * scaleAmplitude * progress * (1 - progress);
  }

  /// 下沉曲线按反向时间计算，经过三个基准点。
  double charFloatOffset(double progress) {
    if (dipAmplitude <= 0) {
      return 0;
    }
    final reversed = 1 - progress;
    final dip =
        (2 + 4 * dipAmplitude) * reversed * reversed -
        (1 + 4 * dipAmplitude) * reversed;
    return _slowWordMaxFloatOffset * dip;
  }
}

class _SweepPainter extends CustomPainter {
  _SweepPainter({
    required this.layout,
    required this.clock,
    required this.active,
    required this.timeOffset,
  }) : super(repaint: active ? clock : null);

  final _SweptLayout layout;
  final LyricsClock clock;

  /// 只有激活行才绘制已唱层并跟随时间重绘。
  final bool active;

  /// 歌词同步偏移，正值让扫描提前。
  final Duration timeOffset;

  static const _opaque = Color(0xFF000000);
  static const _dimmed = Color.fromRGBO(0, 0, 0, _unsungDimAlpha);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    if (!active) {
      layout.unsung.paint(canvas, Offset.zero);
      return;
    }

    // 激活行只绘制一次文本：已唱部分保持原色，未唱部分由蒙版压暗，
    // 因此不会出现两层文字叠在一起的重影。
    // 蒙版层上下留出与蒙版一致的余量：逐字上抬、长音下沉都可能越过
    // 排版盒，严格按文本高度裁剪会削掉字形下沿。
    final sweep = _SweepPosition.at(layout.words, clock.value + timeOffset);
    canvas.saveLayer(
      Rect.fromLTRB(0, -_maskOverflow, size.width, size.height + _maskOverflow),
      Paint(),
    );
    _paintSung(canvas, sweep);
    _paintDim(canvas, size, sweep);
    canvas.restore();

    // 发光置于蒙版之后，保持整词均匀晕开。
    _paintGlow(canvas, sweep);
  }

  void _paintSung(Canvas canvas, _SweepPosition sweep) {
    final slowWords = layout.slowWords;

    for (var index = 0; index < layout.wordSegments.length; index++) {
      final progress = sweep.progressOf(index);
      final lift = _wordLift * progress;
      final slow = slowWords[index];
      if (slow != null) {
        _paintSlowWord(canvas, slow, progress, lift);
        continue;
      }

      final segments = layout.wordSegments[index];
      for (
        var segmentIndex = 0;
        segmentIndex < segments.length;
        segmentIndex++
      ) {
        final segment = segments[segmentIndex];
        final rect = segment.rect;
        if (rect.width <= 0 || rect.height <= 0) {
          continue;
        }
        layout
            .segmentPainter(index, segmentIndex)
            .paint(canvas, Offset(rect.left, segment.rowTop + lift));
      }
    }
  }

  void _paintSlowWord(
    Canvas canvas,
    _SlowWord slow,
    double progress,
    double lift,
  ) {
    final pivot = Offset(slow.bounds.center.dx, slow.bounds.bottom + lift);
    for (var index = 0; index < slow.chars.length; index++) {
      final charProgress = slow.charProgress(index, progress);
      final scale = slow.charScale(charProgress);
      final dy = slow.charFloatOffset(charProgress);
      final rect = slow.charRects[index];

      canvas.save();
      if (scale != 1) {
        canvas.translate(pivot.dx, pivot.dy);
        canvas.scale(scale);
        canvas.translate(-pivot.dx, -pivot.dy);
      }
      slow.chars[index].paint(canvas, Offset(rect.left, slow.top + lift + dy));
      canvas.restore();
    }
  }

  /// 把未唱部分压暗成同一颜色的低透明度，已唱部分保持全亮。
  void _paintDim(Canvas canvas, Size size, _SweepPosition sweep) {
    final dimPaint = Paint()
      ..color = _dimmed
      ..blendMode = BlendMode.dstIn;

    for (final row in layout.rows) {
      // 找到该视觉行上第一个尚未唱完的片段。
      _RowSegment? pending;
      for (final segment in row.segments) {
        if (segment.wordIndex >= sweep.index) {
          pending = segment;
          break;
        }
      }

      // 整行都已唱完，保持全亮。
      if (pending == null) {
        continue;
      }

      // 整行都还没唱，或当前词在该行没有片段。
      if (pending.wordIndex != sweep.index) {
        canvas.drawRect(
          Rect.fromLTRB(0, row.top, size.width, row.bottom),
          dimPaint,
        );
        continue;
      }

      final left = pending.rect.left.clamp(0.0, size.width);
      final right = pending.rect.right.clamp(left, size.width);
      if (right > left) {
        final feather = math.min(40.0, math.max(18.0, size.width * 0.08));
        final front = left + (right - left + feather) * sweep.progress;

        // 当前词内由全亮渐变到压暗，形成羽化的演唱前沿。
        canvas.drawRect(
          Rect.fromLTRB(left, row.top, right, row.bottom),
          Paint()
            ..shader = ui.Gradient.linear(
              Offset(front - feather, 0),
              Offset(front, 0),
              const [_opaque, _dimmed],
            )
            ..blendMode = BlendMode.dstIn,
        );
      }

      if (right < size.width) {
        canvas.drawRect(
          Rect.fromLTRB(right, row.top, size.width, row.bottom),
          dimPaint,
        );
      }
    }
  }

  void _paintGlow(Canvas canvas, _SweepPosition sweep) {
    final slow = layout.slowWords[sweep.index];
    if (slow == null) {
      return;
    }

    final swell = 4 * sweep.progress * (1 - sweep.progress);
    if (swell <= 0.01) {
      return;
    }

    final sigma = _wordGlowBlurSigma * swell;
    canvas.saveLayer(
      slow.bounds.inflate(24 + sigma * 2),
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
        ..colorFilter = ui.ColorFilter.mode(
          layout.sungColor.withValues(alpha: _wordGlowAlpha * swell),
          BlendMode.srcIn,
        ),
    );
    _paintSlowWord(canvas, slow, sweep.progress, _wordLift * sweep.progress);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SweepPainter oldDelegate) {
    return oldDelegate.layout != layout ||
        oldDelegate.clock != clock ||
        oldDelegate.active != active ||
        oldDelegate.timeOffset != timeOffset;
  }
}

/// 长音词动画强度，0 表示按普通词处理。
double _slowWordIntensity(LyricWord word) {
  final characters = word.text.length;
  final durationMs = (word.end - word.start).inMilliseconds;
  if (characters == 0 || durationMs < _slowWordMinDurationMs) {
    return 0;
  }
  if (durationMs / characters <= _slowWordCharDurationThresholdMs) {
    return 0;
  }
  if (_usesSimpleWordAnimation(word.text)) {
    return 0;
  }
  return (durationMs - _slowWordCharDurationThresholdMs * characters) / 1000;
}

double _slowWordScaleAmplitude(double intensity) {
  final value = _slowWordMaxScaleIncrease * intensity;
  return value.clamp(0.0, _slowWordMaxScaleIncrease);
}

double _slowWordDipAmplitude(double intensity) {
  final value = _slowWordMaxDip * intensity;
  return value.clamp(0.0, _slowWordMaxDip);
}

/// 中日韩文字与阿拉伯、天城文按整词呈现即可，逐字动画反而破坏排版。
bool _usesSimpleWordAnimation(String text) {
  var meaningful = 0;
  var allCjk = true;
  var hasComplexScript = false;

  for (final code in text.runes) {
    if (_isBlank(code) || _isPunctuation(code)) {
      continue;
    }
    meaningful++;
    if (_isCjkOrHangul(code)) {
      continue;
    }
    allCjk = false;
    if (_isArabicOrDevanagari(code)) {
      hasComplexScript = true;
    }
  }

  if (meaningful == 0) {
    return false;
  }
  return allCjk || hasComplexScript;
}

bool _isBlank(int code) {
  return code == 0x20 ||
      code == 0x09 ||
      code == 0x0A ||
      code == 0x0D ||
      code == 0xA0 ||
      code == 0x3000;
}

bool _isPunctuation(int code) {
  if ((code >= 0x21 && code <= 0x2F) ||
      (code >= 0x3A && code <= 0x40) ||
      (code >= 0x5B && code <= 0x60) ||
      (code >= 0x7B && code <= 0x7E)) {
    return true;
  }
  if (code == 0xB7) {
    return true;
  }
  return (code >= 0x3000 && code <= 0x303F) ||
      (code >= 0xFF01 && code <= 0xFF20) ||
      (code >= 0xFF3B && code <= 0xFF40) ||
      (code >= 0xFF5B && code <= 0xFF65);
}

bool _isCjkOrHangul(int code) {
  return (code >= 0x3400 && code <= 0x4DBF) ||
      (code >= 0x4E00 && code <= 0x9FFF) ||
      (code >= 0xF900 && code <= 0xFAFF) ||
      (code >= 0x3040 && code <= 0x30FF) ||
      (code >= 0xAC00 && code <= 0xD7AF);
}

bool _isArabicOrDevanagari(int code) {
  return (code >= 0x0600 && code <= 0x06FF) ||
      (code >= 0x0750 && code <= 0x077F) ||
      (code >= 0x0900 && code <= 0x097F);
}
