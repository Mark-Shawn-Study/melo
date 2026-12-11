import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/lyrics_models.dart';
import 'lyrics_clock.dart';
import 'lyrics_motion.dart';

/// 长音词的逐字动画参数。
///
/// 对齐 applemusic-like-lyrics：时长达到 1s 的词（包括中日韩单字）会
/// 逐字符做膨胀、上浮与辉光；最后一个词额外加强。
const _slowWordMinDurationMs = 1000;
const _slowWordAnimationRatio = 0.8;

/// 辉光相对歌词颜色的最大不透明度。
const _wordGlowAlpha = 0.55;

/// 扫光边缘宽度相对字号的倍数。0.5em 接近 iPad 版 Apple Music。
const _sweepFadeRatio = 0.5;

/// 蒙版图层在首尾行额外的上下余量，覆盖逐字上抬与辉光溢出。
const _maskOverflow = 12.0;

/// 蒙版图层左右额外的余量。
///
/// 行首的词在强调时会绕词中心放大并向左推挤，左侧墨迹会越过排版盒；
/// 如果图层从 0 开始，这部分会被硬裁掉，表现为首字左半边消失。
/// 歌词页左右各有 24dp 留白，取同样的值不会碰到滚动视口边缘。
const _maskOverflowX = 24.0;

/// 已唱文本整体上抬的高度（逻辑像素，负值向上）。
///
/// 对齐 applemusic-like-lyrics：一个词被唱过之后轻微上浮，当前词按自己的
/// 演唱进度从 0 抬到这个高度，唱完后并入“已唱”一侧，因此词与词之间不会
/// 出现落回基线的跳变。
///
/// 注意：排查“整行颜色跳变”期间，激活行被改成整行一次绘制，这个上抬只剩
/// 在辉光层里（肉眼看不到）。现在用「裁剪 + 平移整行排版结果」恢复：与
/// 整行共用同一套字形度量，不会像逐词 TextPainter 那样出现基线/字距偏差，
/// 也不用每帧给每个词单独排版或压栈。
const _wordLift = -1.5;

/// 蒙版与被清区域为抬起的词额外留出的上沿余量，避免削掉字形的上沿。
///
/// 只向上留：上抬只会让字形上移，向下扩展会压到下一视觉行的字形。
const _liftSlack = 3.0;

/// 强调动画的分段贝塞尔：中点达到峰值，结束时回落到原状。
const _empBezIn = Cubic(0.2, 0.4, 0.58, 1.0);
const _empBezOut = Cubic(0.3, 0.0, 0.58, 1.0);

double _empEasing(double value) {
  final t = value.clamp(0.0, 1.0).toDouble();
  final eased = t < 0.5
      ? _empBezIn.transform(t * 2)
      : 1 - _empBezOut.transform((t - 0.5) * 2);
  return eased.clamp(0.0, 1.0);
}

/// 一行歌词：逐字歌词在当前行使用整行连续扫光，其余行保持静态显示。
///
/// 激活行只绘制一次文本：已唱部分保持原色，未唱部分由一个贯穿整行的
/// 渐变前沿压暗；前沿按词的宽度与时间推进，词与词之间不会出现硬边。
/// 已唱的词会轻微上抬，当前词随演唱进度抬起；长音词（含中日韩单字）还会
/// 逐字膨胀、上浮并外发光。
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
  Widget build(BuildContext context) => _buildContent(context);

  Widget _buildContent(BuildContext context) {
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
                color: unsungColor.withValues(alpha: 0.45),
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
                        color: unsungColor.withValues(alpha: 0.35),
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
    required this.sung,
    required this.wordStarts,
    required this.wordSegments,
    required this.timedSegments,
    required this.rows,
    required this.fadeWidth,
  });

  final List<LyricWord> words;
  final double maxWidth;
  final TextScaler textScaler;
  final Color sungColor;
  final TextStyle sungStyle;
  final TextPainter unsung;

  /// 整行一次性绘制的已唱层；逐词重绘在真机上会占满 UI 线程。
  final TextPainter sung;
  final List<int> wordStarts;

  /// 每个词按视觉行切分后的片段；单词跨行时会被拆成多段。
  final List<List<_WordSegment>> wordSegments;

  /// 带时间的片段，用于计算整行扫光前沿。
  final List<_TimedSegment> timedSegments;
  final List<_SweepRow> rows;

  /// 扫光边缘宽度（逻辑像素）。
  final double fadeWidth;

  double get height => unsung.height;

  Map<int, _SlowWord>? _slowWords;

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
    final sungStyle = style.copyWith(color: sungColor);
    final sung = sungColor == unsungColor
        ? unsung
        : (TextPainter(
            text: TextSpan(text: text, style: sungStyle),
            textDirection: TextDirection.ltr,
            textAlign: TextAlign.left,
            textScaler: textScaler,
          )..layout(maxWidth: maxWidth));

    final starts = <int>[];
    final segments = <List<_WordSegment>>[];
    final metrics = unsung.computeLineMetrics();
    var offset = 0;
    for (final word in words) {
      starts.add(offset);
      segments.add(
        _buildWordSegments(
          unsung,
          metrics: metrics,
          word: word,
          wordStart: offset,
        ),
      );
      offset += word.text.length;
    }

    return _SweptLayout(
      words: words,
      maxWidth: maxWidth,
      textScaler: textScaler,
      sungColor: sungColor,
      sungStyle: sungStyle,
      unsung: unsung,
      sung: sung,
      wordStarts: starts,
      wordSegments: segments,
      timedSegments: _buildTimedSegments(words, segments),
      rows: _buildRows(segments, metrics, unsung.height),
      fadeWidth: (style.fontSize ?? 22) * _sweepFadeRatio,
    );
  }

  /// 为每个片段分配时间：单词跨行时按片段宽度分摊时长。
  static List<_TimedSegment> _buildTimedSegments(
    List<LyricWord> words,
    List<List<_WordSegment>> wordSegments,
  ) {
    final result = <_TimedSegment>[];
    for (var wordIndex = 0; wordIndex < words.length; wordIndex++) {
      final segments = wordSegments[wordIndex];
      if (segments.isEmpty) {
        continue;
      }
      final word = words[wordIndex];
      final totalMs = (word.end - word.start).inMilliseconds;
      final totalWidth = segments.fold<double>(
        0,
        (sum, segment) => sum + segment.rect.width,
      );
      var widths = 0.0;
      for (
        var segmentIndex = 0;
        segmentIndex < segments.length;
        segmentIndex++
      ) {
        final segment = segments[segmentIndex];
        final int startMs;
        final int rawEndMs;
        if (segments.length == 1 || totalWidth <= 0) {
          startMs = word.start.inMilliseconds;
          rawEndMs = word.end.inMilliseconds;
        } else {
          startMs =
              word.start.inMilliseconds +
              (totalMs * widths / totalWidth).round();
          rawEndMs =
              word.start.inMilliseconds +
              (totalMs * (widths + segment.rect.width) / totalWidth).round();
        }
        result.add(
          _TimedSegment(
            wordIndex: wordIndex,
            segmentIndex: segmentIndex,
            rect: segment.rect,
            rowTop: segment.rowTop,
            start: Duration(milliseconds: startMs),
            end: Duration(
              milliseconds: rawEndMs > startMs ? rawEndMs : startMs + 1,
            ),
          ),
        );
        widths += segment.rect.width;
      }
    }
    return result;
  }

  /// 按视觉行把词切成片段：同一片段内的字符一定落在同一视觉行。
  ///
  /// 单个词可能因为行宽不足被拆到多行；整词用一套单行排版绘制会压到词首
  /// 所在行，因此这里先按字符的行归属分组，绘制时逐片段落位。
  ///
  /// 行归属不能直接比较 caret 的 dy：同一视觉行内不同字体 run 的 caret 盒
  /// 高度不同（韩文与拉丁文混排时差约 2px），会被误判成两行；一行被拆成
  /// 两行后，压暗矩形会按“下一行从行首铺满”覆盖整行，扫光就会反复整行
  /// 变浅。这里统一改用 [ui.LineMetrics] 的行盒来判断归属。
  static List<_WordSegment> _buildWordSegments(
    TextPainter layout, {
    required List<ui.LineMetrics> metrics,
    required LyricWord word,
    required int wordStart,
  }) {
    final segments = <_WordSegment>[];
    if (word.text.isEmpty) {
      return segments;
    }

    var segmentStart = 0;
    var segmentLine = _lineIndexAt(layout, metrics, wordStart);
    for (var index = 1; index <= word.text.length; index++) {
      final isEnd = index == word.text.length;
      final line = isEnd
          ? segmentLine
          : _lineIndexAt(layout, metrics, wordStart + index);
      if (!isEnd && line == segmentLine) {
        continue;
      }
      final text = word.text.substring(segmentStart, index);
      if (text.isNotEmpty) {
        segments.add(
          _WordSegment(
            text: text,
            rect: _wordBox(layout, wordStart + segmentStart, wordStart + index),
            lineIndex: segmentLine,
            rowTop: _lineTop(metrics, segmentLine),
          ),
        );
      }
      segmentStart = index;
      segmentLine = line;
    }
    return segments;
  }

  /// 指定字符所在视觉行的顶部位置。
  static double _lineTop(List<ui.LineMetrics> metrics, int index) {
    var top = 0.0;
    for (var i = 0; i < index && i < metrics.length; i++) {
      top += metrics[i].height;
    }
    return top;
  }

  /// 指定字符属于哪一条视觉行（按 caret 与各行顶部最近匹配）。
  ///
  /// 不要再改回「caret.dy 相等就属于同一行」：同一视觉行里，韩文、拉丁文等
  /// 不同字体 run 的 caret 盒高度不同（实测相差约 2px），直接比较会把一行
  /// 拆成两行。拆出来的“下一行”在压暗时从行首铺满整宽，会把同一视觉行上
  /// 已唱的字重新压暗——表现为扫光经过字符间隔时整行反复变浅、点击歌词跳转
  /// 后高亮先扫一小段又“消失”。行归属只能由 [ui.LineMetrics] 的行盒给出。
  static int _lineIndexAt(
    TextPainter layout,
    List<ui.LineMetrics> metrics,
    int offset,
  ) {
    if (metrics.isEmpty) {
      return 0;
    }
    final dy = layout
        .getOffsetForCaret(TextPosition(offset: offset), Rect.zero)
        .dy;
    var best = 0;
    var bestDelta = double.infinity;
    var top = 0.0;
    for (var index = 0; index < metrics.length; index++) {
      final delta = (dy - top).abs();
      if (delta < bestDelta) {
        bestDelta = delta;
        best = index;
      }
      top += metrics[index].height;
    }
    return best;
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
      if (!_shouldEmphasize(word)) {
        continue;
      }
      final rect = segments.first.rect;
      if (rect.width <= 0 || rect.height <= 0) {
        continue;
      }

      final trimmed = word.text.trim();
      if (trimmed.isEmpty) {
        continue;
      }
      final leading = word.text.length - word.text.trimLeft().length;
      final graphemes = trimmed.characters.toList(growable: false);
      if (graphemes.isEmpty) {
        continue;
      }

      final chars = <TextPainter>[];
      final charRects = <Rect>[];
      var utf16Offset = leading;
      for (final grapheme in graphemes) {
        chars.add(
          TextPainter(
            text: TextSpan(text: grapheme, style: sungStyle),
            textDirection: TextDirection.ltr,
            textScaler: textScaler,
          )..layout(),
        );
        final start = wordStarts[index] + utf16Offset;
        charRects.add(_wordBox(unsung, start, start + grapheme.length));
        utf16Offset += grapheme.length;
      }
      if (chars.isEmpty) {
        continue;
      }

      // 用字符紧框的并集做缩放/辉光的中心，避免词尾空格把中心拉偏。
      var glyphBounds = charRects.first;
      for (final charRect in charRects.skip(1)) {
        glyphBounds = glyphBounds.expandToInclude(charRect);
      }

      final durationMs = math.max(0, (word.end - word.start).inMilliseconds);
      final du = math.max(_slowWordMinDurationMs, durationMs).toDouble();
      var amount = du / 2000;
      amount = amount > 1 ? math.sqrt(amount) : math.pow(amount, 3).toDouble();
      var blur = du / 3000;
      blur = blur > 1 ? math.sqrt(blur) : math.pow(blur, 3).toDouble();
      amount *= 0.6;
      blur *= 0.5;
      // 行末最后一个词额外加强，形成收句的重音。
      if (index == words.length - 1) {
        amount *= 1.6;
        blur *= 1.5;
      }
      amount = math.min(1.2, amount);
      blur = math.min(0.8, blur);

      result[index] = _SlowWord(
        word: word,
        chars: chars,
        charRects: charRects,
        bounds: glyphBounds,
        top: segments.first.rowTop,
        amount: amount,
        blur: blur,
        fontSize: sungStyle.fontSize ?? 22,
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
    final all = <(int, int, _WordSegment)>[];
    for (var wordIndex = 0; wordIndex < wordSegments.length; wordIndex++) {
      final segmentsOfWord = wordSegments[wordIndex];
      for (
        var segmentIndex = 0;
        segmentIndex < segmentsOfWord.length;
        segmentIndex++
      ) {
        all.add((wordIndex, segmentIndex, segmentsOfWord[segmentIndex]));
      }
    }
    if (all.isEmpty) {
      return const [];
    }
    all.sort((a, b) {
      final byLine = a.$3.lineIndex.compareTo(b.$3.lineIndex);
      if (byLine != 0) {
        return byLine;
      }
      return a.$3.rect.left.compareTo(b.$3.rect.left);
    });

    final rows = <_SweepRow>[];
    var index = 0;
    while (index < all.length) {
      final line = all[index].$3.lineIndex;
      final top = all[index].$3.rowTop;
      final height = line < metrics.length
          ? metrics[line].height
          : fallbackHeight;
      final segments = <_RowSegment>[];
      while (index < all.length && all[index].$3.lineIndex == line) {
        segments.add(
          _RowSegment(
            wordIndex: all[index].$1,
            segmentIndex: all[index].$2,
            rect: all[index].$3.rect,
          ),
        );
        index++;
      }
      segments.sort((a, b) => a.rect.left.compareTo(b.rect.left));
      rows.add(_SweepRow(segments: segments, top: top, bottom: top + height));
    }

    // 行内不再额外扩展上下边界：额外留白会让相邻行的压暗矩形重叠，
    // 导致边界处被 dstIn 压暗两次；绘制时的图层余量已由 saveLayer 提供。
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
    required this.lineIndex,
    required this.rowTop,
  });

  /// 该片段对应的原文子串。
  final String text;

  /// 片段在整段排版中的横向盒子。
  final Rect rect;

  /// 片段所在的视觉行下标。
  final int lineIndex;

  /// 片段所在视觉行的顶部位置（相对段落顶部）。
  final double rowTop;
}

/// 带时间的片段，用于把词的时间映射到横向扫光位置。
class _TimedSegment {
  const _TimedSegment({
    required this.wordIndex,
    required this.segmentIndex,
    required this.rect,
    required this.rowTop,
    required this.start,
    required this.end,
  });

  final int wordIndex;
  final int segmentIndex;
  final Rect rect;
  final double rowTop;
  final Duration start;
  final Duration end;
}

class _RowSegment {
  const _RowSegment({
    required this.wordIndex,
    required this.segmentIndex,
    required this.rect,
  });

  /// 片段所属的词下标。
  final int wordIndex;

  /// 片段在词内的序号，用于判断扫光是否已经经过该片段。
  final int segmentIndex;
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

/// 整行扫光前沿。
///
/// 每个词都从自己的左边缘开始填充：词开始时整词未唱，结束时整词已唱。
/// 这样词与词之间的停顿不会把下一个词提前点亮，韩语等按词/音节给时间的
/// 歌词不会出现整词颜色跳变；词内仍用 `fadeWidth` 的羽化带平滑过渡。
class _SweepCursor {
  const _SweepCursor({required this.current, required this.progress});

  final _TimedSegment? current;
  final double progress;

  static _SweepCursor at(_SweptLayout layout, Duration now) {
    _TimedSegment? current;
    for (final segment in layout.timedSegments) {
      if (segment.start > now) {
        break;
      }
      current = segment;
    }
    if (current == null) {
      return const _SweepCursor(current: null, progress: 0);
    }

    final total = (current.end - current.start).inMilliseconds;
    final elapsed = (now - current.start).inMilliseconds;
    final progress = total <= 0
        ? 1.0
        : (elapsed / total).clamp(0.0, 1.0).toDouble();
    return _SweepCursor(current: current, progress: progress);
  }
}

/// 长音词：逐字符缩放、上浮与辉光。
class _SlowWord {
  const _SlowWord({
    required this.word,
    required this.chars,
    required this.charRects,
    required this.bounds,
    required this.top,
    required this.amount,
    required this.blur,
    required this.fontSize,
  });

  final LyricWord word;
  final List<TextPainter> chars;
  final List<Rect> charRects;
  final Rect bounds;

  /// 所在视觉行的顶部位置。
  final double top;

  /// 强调强度与辉光强度，由词时长换算。
  final double amount;
  final double blur;
  final double fontSize;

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

  /// 强调缩放：中点达到峰值，结束时回到原状。
  double charScale(double progress) {
    return 1 + 0.1 * amount * _empEasing(progress);
  }

  /// 字符间的轻微推挤。
  double charOffsetX(int index, double progress) {
    final count = chars.length;
    return -_empEasing(progress) *
        0.03 *
        amount *
        (count / 2 - index) *
        fontSize;
  }

  /// 上浮：强调曲线叠加一个正弦拱形，扫完后保持轻微上移。
  double charOffsetY(double progress) {
    final eased = _empEasing(progress);
    final glowOffset = -eased * 0.025 * amount;
    final float = -(math.sin(math.pi * progress) * 0.05 + progress * 0.05);
    return (glowOffset + float) * fontSize;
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
  static const _dimmed = Color.fromRGBO(
    0,
    0,
    0,
    LyricsMotionSpec.activeMaskAlpha,
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) {
      return;
    }

    if (!active) {
      layout.unsung.paint(canvas, Offset.zero);
      return;
    }

    final now = clock.value + timeOffset;
    final sweep = _SweepPosition.at(layout.words, now);
    final cursor = _SweepCursor.at(layout, now);

    // 激活行只绘制一次文本：已唱部分保持原色，未唱部分由蒙版压暗，
    // 因此不会出现两层文字叠在一起的重影。
    // 蒙版层上下留出余量：逐字上抬、长音缩放与辉光都可能越过排版盒。
    canvas.saveLayer(
      Rect.fromLTRB(
        -_maskOverflowX,
        -_maskOverflow,
        size.width + _maskOverflowX,
        size.height + _maskOverflow,
      ),
      Paint(),
    );
    // 绘制顺序：整行基字 → 清掉并重绘已唱/当前词 → 辉光 → 当前词的字形。
    // 辉光夹在「清掉当前词」和「重绘当前词」之间，相当于 text-shadow：
    // 它既不会被 clear 擦掉，也不会盖住字形本身造成整字变亮。
    _paintSung(canvas);
    _paintLifted(canvas, sweep);
    _paintGlow(canvas, sweep);
    _paintCurrentWord(canvas, sweep);
    _paintDim(canvas, size, cursor);
    canvas.restore();
  }

  void _paintSung(Canvas canvas) {
    // 整行只画一次。逐词 TextPainter 每帧重绘会占满 UI 线程，是掉帧主因。
    layout.sung.paint(canvas, Offset.zero);
  }

  /// 已唱词整体上抬，并清掉当前词在基线上的静态字形。
  ///
  /// 复用整行排版结果做「裁剪 + 平移」：先清掉基线位置的原字形，再在词的
  /// 矩形内把整行平移后重绘一次，只有该词的字形会落进裁剪区。这样既保留了
  /// 上抬，又避免逐词 TextPainter 的字距/基线偏差与逐帧排版开销。
  void _paintLifted(Canvas canvas, _SweepPosition sweep) {
    final current = sweep.index;
    if (current < 0) {
      return;
    }

    final done = Path();
    var hasDone = false;
    for (var index = 0; index < current; index++) {
      hasDone |= _addWordRects(done, layout.wordSegments[index]);
    }
    if (hasDone) {
      _paintRaised(canvas, done, _wordLift);
    }

    if (sweep.progress <= 0 || current >= layout.wordSegments.length) {
      return;
    }
    final active = Path();
    if (!_addWordRects(active, layout.wordSegments[current])) {
      return;
    }
    // 只清不画：当前词由 [_paintCurrentWord] 在辉光之后补画。
    canvas.drawPath(active, Paint()..blendMode = BlendMode.clear);
  }

  /// 重绘当前词：长音词应用逐字缩放、推挤与上浮，普通词按进度上抬。
  void _paintCurrentWord(Canvas canvas, _SweepPosition sweep) {
    final current = sweep.index;
    if (sweep.progress <= 0 || current < 0) {
      return;
    }
    if (current >= layout.wordSegments.length) {
      return;
    }

    // 长音词的缩放、推挤与上浮必须作用在可见字形上。若只在辉光层里做，
    // 字本身保持不动，肉眼只看得到一层很淡的光晕，等于没有强调效果。
    final slow = layout.slowWords[current];
    if (slow != null) {
      // 长音词的上浮由字符自身的 float 曲线负责，这里不再叠加词级的位移，
      // 避免唱完后并入“已唱”一侧时回落一截。
      _paintSlowWord(canvas, slow, sweep.progress, 0);
      return;
    }

    final active = Path();
    if (!_addWordRects(active, layout.wordSegments[current])) {
      return;
    }
    _paintRaised(canvas, active, _wordLift * sweep.progress);
  }

  /// 把一个词的各个片段矩形加入裁剪路径；没有可绘制矩形时返回 false。
  static bool _addWordRects(Path path, List<_WordSegment> segments) {
    var added = false;
    for (final segment in segments) {
      final rect = segment.rect;
      if (rect.width <= 0 || rect.height <= 0) {
        continue;
      }
      path.addRect(
        Rect.fromLTRB(
          rect.left - 1,
          rect.top - _liftSlack,
          rect.right + 1,
          rect.bottom + 1,
        ),
      );
      added = true;
    }
    return added;
  }

  /// 在 [path] 范围内清掉基线字形，再把整行平移 [lift] 后重绘。
  void _paintRaised(Canvas canvas, Path path, double lift) {
    canvas.drawPath(path, Paint()..blendMode = BlendMode.clear);
    canvas.save();
    // 裁剪边界在字形墨迹之外，关闭抗锯齿可以少一次路径光栅化。
    canvas.clipPath(path, doAntiAlias: false);
    canvas.translate(0, lift);
    layout.sung.paint(canvas, Offset.zero);
    canvas.restore();
  }

  void _paintSlowWord(
    Canvas canvas,
    _SlowWord slow,
    double progress,
    double lift,
  ) {
    for (var index = 0; index < slow.chars.length; index++) {
      _paintSlowChar(
        canvas,
        slow,
        index,
        slow.charProgress(index, progress),
        lift,
      );
    }
  }

  void _paintSlowChar(
    Canvas canvas,
    _SlowWord slow,
    int index,
    double charProgress,
    double lift,
  ) {
    final scale = slow.charScale(charProgress);
    final dx = slow.charOffsetX(index, charProgress);
    final dy = slow.charOffsetY(charProgress);
    final rect = slow.charRects[index];
    final pivot = Offset(slow.bounds.center.dx, slow.bounds.bottom + lift);

    canvas.save();
    if (scale != 1) {
      canvas.translate(pivot.dx, pivot.dy);
      canvas.scale(scale);
      canvas.translate(-pivot.dx, -pivot.dy);
    }
    slow.chars[index].paint(
      canvas,
      Offset(rect.left + dx, slow.top + dy + lift),
    );
    canvas.restore();
  }

  /// 把未唱部分压暗成同一颜色的低透明度。
  ///
  /// 每个词单独处理：已唱词保持原色，当前词在自己的矩形内从左向右羽化
  /// 填充，之后的词整词压暗。词与词之间不会互相影响，因此停顿后的下一个
  /// 词不会因为前沿跨过间隔而整词突然变亮。
  void _paintDim(Canvas canvas, Size size, _SweepCursor cursor) {
    final current = cursor.current;
    final dimPaint = Paint()
      ..color = _dimmed
      ..blendMode = BlendMode.dstIn;

    for (final row in layout.rows) {
      // 当前行之前：整行已唱完；当前行之后：整行未唱。
      if (current == null || current.rowTop < row.top - 0.5) {
        canvas.drawRect(
          Rect.fromLTRB(0, row.top, size.width, row.bottom),
          dimPaint,
        );
        continue;
      }
      if (current.rowTop > row.top + 0.5) {
        continue;
      }

      var afterStart = double.infinity;
      for (final segment in row.segments) {
        if (_compareSegment(segment, current) > 0 &&
            segment.rect.left < afterStart) {
          afterStart = segment.rect.left;
        }
      }
      // 当前词的压暗范围要一直延伸到下一个词，覆盖强调放大/推挤后越过词框
      // 的右侧墨迹和辉光；否则进度尚未覆盖的右缘会保持全亮，看起来像被
      // 提前点亮。
      final rightLimit = afterStart.isFinite ? afterStart : size.width;
      for (final segment in row.segments) {
        if (_compareSegment(segment, current) != 0) {
          continue;
        }
        _paintCurrentSegment(
          canvas,
          segment.rect,
          row,
          cursor.progress,
          dimPaint,
          rightLimit,
        );
        break;
      }
      if (afterStart.isFinite && afterStart < size.width) {
        canvas.drawRect(
          Rect.fromLTRB(afterStart, row.top, size.width, row.bottom),
          dimPaint,
        );
      }
    }
  }

  static int _compareSegment(_RowSegment segment, _TimedSegment current) {
    if (segment.wordIndex != current.wordIndex) {
      return segment.wordIndex < current.wordIndex ? -1 : 1;
    }
    if (segment.segmentIndex != current.segmentIndex) {
      return segment.segmentIndex < current.segmentIndex ? -1 : 1;
    }
    return 0;
  }

  /// 当前词片段：左边缘保持原色，右侧用羽化带过渡到压暗。
  void _paintCurrentSegment(
    Canvas canvas,
    Rect rect,
    _SweepRow row,
    double progress,
    Paint dimPaint,
    double rightLimit,
  ) {
    if (rect.width <= 0) {
      return;
    }
    // 羽化带不超过词宽，短词不会把渐变溢出到相邻词。
    final fade = math.min(layout.fadeWidth, rect.width);
    final front = rect.left - fade + (rect.width + fade) * progress;
    final gradStart = front;
    final gradEnd = front + fade;
    // 当前词会被上抬，蒙版上沿留出同样的余量，抬起的字形不会被削掉上沿；
    // 下沿不扩展，避免压到下一视觉行的字形。
    final top = row.top - _liftSlack;
    final bottom = row.bottom;

    final visibleStart = math.max(rect.left, gradStart);
    final visibleEnd = math.min(rect.right, gradEnd);
    if (visibleEnd > visibleStart) {
      canvas.drawRect(
        Rect.fromLTRB(visibleStart, top, visibleEnd, bottom),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(gradStart, 0),
            Offset(gradEnd, 0),
            const [_opaque, _dimmed],
          )
          ..blendMode = BlendMode.dstIn,
      );
    }

    final solidStart = math.max(rect.left, gradEnd);
    // 终点取下一词的左边缘（或行尾），把当前词放大后越过词框的部分也压暗。
    final solidEnd = math.max(rect.right, rightLimit);
    if (solidStart < solidEnd) {
      canvas.drawRect(
        Rect.fromLTRB(solidStart, top, solidEnd, bottom),
        dimPaint,
      );
    }
  }

  void _paintGlow(Canvas canvas, _SweepPosition sweep) {
    final slow = layout.slowWords[sweep.index];
    if (slow == null) {
      return;
    }

    final glow = _empEasing(sweep.progress) * slow.blur;
    if (glow <= 0.01) {
      return;
    }
    final sigma = math.min(0.3, slow.blur * 0.3) * slow.fontSize;
    if (sigma <= 0.01) {
      return;
    }

    // 整个词共用一层模糊。逐字符 saveLayer + blur 在真机上会造成明显掉帧，
    // 掉帧会让短词的扫光一次跳一大段，反而比辉光本身更显眼。
    // 裁剪到当前词附近，避免光晕盖到相邻词上、随脉冲改变邻词颜色。
    final glowBounds = slow.bounds.inflate(sigma * 2 + 4);
    canvas.saveLayer(
      glowBounds,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma)
        ..colorFilter = ui.ColorFilter.mode(
          layout.sungColor.withValues(alpha: _wordGlowAlpha * glow),
          BlendMode.srcIn,
        ),
    );
    canvas.clipRect(glowBounds);
    // 与可见字形使用同一套逐字变换，光晕才能贴着字走。
    _paintSlowWord(canvas, slow, sweep.progress, 0);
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

/// 长音词是否符合逐字强调条件。
///
/// 对齐 applemusic-like-lyrics：中日韩词只看时长；其他文字还要求长度
/// 在 2–7 个字符之间，避免整句英文被拆成逐字动画。
bool _shouldEmphasize(LyricWord word) {
  final durationMs = (word.end - word.start).inMilliseconds;
  if (durationMs < _slowWordMinDurationMs) {
    return false;
  }
  final text = word.text.trim();
  if (text.isEmpty) {
    return false;
  }
  if (_isCjkText(text)) {
    return true;
  }
  final length = text.characters.length;
  return length >= 2 && length <= 7;
}

bool _isCjkText(String text) {
  var meaningful = 0;
  for (final code in text.runes) {
    if (_isBlank(code) || _isPunctuation(code)) {
      continue;
    }
    meaningful++;
    if (!_isCjkOrHangul(code)) {
      return false;
    }
  }
  return meaningful > 0;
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
