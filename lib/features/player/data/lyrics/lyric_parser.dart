import '../../../search/data/search_models.dart';
import '../lyrics_models.dart';
import 'lyric_normalizer.dart';

/// 歌词文本解析：行级 LRC 与各平台的逐字格式。
///
/// 逐字格式（网易云 YRC / QQ QRC / 酷狗 KRC）的公共结构都是：
/// `[行开始ms,行时长ms](词开始,词时长,标志)词...`，
/// 区别只在括号形状、以及词时间是绝对时间还是相对行首的偏移。
abstract final class LyricParser {
  static final _wordLine = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  // QQ QRC 的词标签只有「开始,时长」两段；网易云 YRC / 酷狗 KRC 带第三段标志位。
  static final _parenTag = RegExp(r'\((\d+),(\d+)(?:,(\d+))?\)');
  static final _angleTag = RegExp(r'<(\d+),(\d+)(?:,(\d+))?>');
  static final _lrcTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
  static final _enhancedWordTag = RegExp(
    r'<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>',
  );
  static final _offsetTag = RegExp(
    r'^\[offset:\s*(-?\d+)\s*\]$',
    caseSensitive: false,
  );

  /// 合并各类格式并完成归一化；逐字优先，最后回退到行级歌词。
  static Lyrics? build({
    String? wordRaw,
    bool wordOffsetBased = true,
    bool wordTextBeforeTag = false,
    String? lineRaw,
    String? translationRaw,
    String? romanizationRaw,
    LyricsSource? source,
    SearchSong? song,
  }) {
    final wordLines = wordRaw == null
        ? const <LyricLine>[]
        : parseWordSynced(
            wordRaw,
            offsetBased: wordOffsetBased,
            textBeforeTag: wordTextBeforeTag,
          );

    final parsed = wordLines.isNotEmpty
        ? wordLines
        : (lineRaw == null ? const <LyricLine>[] : parseLrc(lineRaw));
    if (parsed.isEmpty) {
      return null;
    }

    return normalizeLyrics(
      lines: _attachRomanization(
        _attachTranslations(parsed, translationRaw),
        romanizationRaw,
      ),
      source: source,
      song: song,
    );
  }

  /// 解析逐字歌词。
  ///
  /// [offsetBased] 为 true 时词时间是相对行首的偏移（QQ QRC、酷狗 KRC），
  /// 为 false 时词时间本身就是绝对毫秒（网易云 YRC）。
  ///
  /// [textBeforeTag] 用于 QQ QRC：它的格式是 `词(start,dur)词(start,dur)`，
  /// 文本在前、时间标签在后；YRC/KRC 则是标签在前。
  static List<LyricLine> parseWordSynced(
    String raw, {
    required bool offsetBased,
    bool textBeforeTag = false,
  }) {
    final lines = <LyricLine>[];

    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      final head = _wordLine.firstMatch(line);
      if (head == null) {
        continue;
      }

      final lineStartMs = int.tryParse(head.group(1)!);
      if (lineStartMs == null) {
        continue;
      }
      final lineDurationMs = int.tryParse(head.group(2)!) ?? 0;
      final body = head.group(3)!;

      // 同一份歌词只会使用一种括号，避免把正文里的括号当成时间标签。
      final parenTags = _parenTag.allMatches(body).toList();
      final tags = parenTags.isNotEmpty
          ? parenTags
          : _angleTag.allMatches(body).toList();

      if (tags.isEmpty) {
        final text = _sanitizeLineText(body);
        if (text.isNotEmpty) {
          lines.add(
            LyricLine(
              start: Duration(milliseconds: lineStartMs),
              end: Duration(milliseconds: lineStartMs + lineDurationMs),
              text: text,
            ),
          );
        }
        continue;
      }

      final words = <LyricWord>[];
      for (var index = 0; index < tags.length; index++) {
        final tag = tags[index];
        final wordStartMs = int.tryParse(tag.group(1) ?? '');
        if (wordStartMs == null) {
          continue;
        }
        final wordDurationMs = int.tryParse(tag.group(2) ?? '') ?? 0;
        final textStart = textBeforeTag
            ? (index == 0 ? 0 : tags[index - 1].end)
            : tag.end;
        final textEnd = textBeforeTag
            ? tag.start
            : (index + 1 < tags.length ? tags[index + 1].start : body.length);
        final text = _sanitizeWordText(body.substring(textStart, textEnd));
        if (text.isEmpty) {
          continue;
        }

        final absoluteStartMs = offsetBased
            ? lineStartMs + wordStartMs
            : wordStartMs;
        words.add(
          LyricWord(
            text: text,
            start: Duration(milliseconds: absoluteStartMs),
            end: Duration(milliseconds: absoluteStartMs + wordDurationMs),
            endsWithSpace: text.trimRight().length != text.length,
          ),
        );
      }

      if (words.isEmpty) {
        continue;
      }

      final text = _sanitizeLineText(words.map((word) => word.text).join());
      if (text.isEmpty) {
        continue;
      }

      var endMs = lineStartMs + lineDurationMs;
      for (final word in words) {
        if (word.end.inMilliseconds > endMs) {
          endMs = word.end.inMilliseconds;
        }
      }
      if (endMs <= lineStartMs) {
        endMs = lineStartMs + 1;
      }

      lines.add(
        LyricLine(
          start: Duration(milliseconds: lineStartMs),
          end: Duration(milliseconds: endMs),
          text: text,
          words: words,
        ),
      );
    }

    lines.sort((a, b) => a.start.compareTo(b.start));
    return lines;
  }

  /// 解析用户在后台上传的歌词文件。
  ///
  /// 依次尝试：YRC/QRC/KRC 逐字格式、增强 LRC（行内 `<mm:ss.xx>` 词标签）、
  /// 普通 LRC。完全没有时间标签时返回 null。
  static Lyrics? parseUploaded(
    String raw, {
    LyricsSource? source,
    SearchSong? song,
  }) {
    final text = raw
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAll('\uFEFF', '');
    if (text.trim().isEmpty) {
      return null;
    }

    var lines = const <LyricLine>[];
    if (text.split('\n').any((line) => _wordLine.hasMatch(line.trim()))) {
      final textBeforeTag = _isTextBeforeTag(text);
      lines = parseWordSynced(
        text,
        offsetBased: false,
        textBeforeTag: textBeforeTag,
      );
      // 词时间早于行首时说明是相对行首的偏移（QRC/KRC 风格）。
      if (_hasWordsBeforeLine(lines)) {
        lines = parseWordSynced(
          text,
          offsetBased: true,
          textBeforeTag: textBeforeTag,
        );
      }
    }
    if (lines.isEmpty && _enhancedWordTag.hasMatch(text)) {
      lines = parseEnhancedLrc(text);
    }
    if (lines.isEmpty) {
      lines = parseLrc(text);
    }
    if (lines.isEmpty) {
      return null;
    }

    return normalizeLyrics(lines: lines, source: source, song: song);
  }

  static bool _hasWordsBeforeLine(List<LyricLine> lines) {
    for (final line in lines) {
      final words = line.words;
      if (words == null) {
        continue;
      }
      for (final word in words) {
        if (word.start < line.start) {
          return true;
        }
      }
    }
    return false;
  }

  /// 解析增强 LRC：`[mm:ss.xx]<mm:ss.xx>词<mm:ss.xx>词`。
  ///
  /// 词时间小于行首时按相对行首偏移处理，兼容两种常见导出方式。
  static List<LyricLine> parseEnhancedLrc(String raw) {
    final lines = <LyricLine>[];

    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }

      final lineTags = _lrcTag.allMatches(line).toList();
      if (lineTags.isEmpty) {
        continue;
      }
      final lineStartMs = _tagToMillis(lineTags.first);
      if (lineStartMs == null) {
        continue;
      }

      final body = line.substring(lineTags.last.end);
      final tags = _enhancedWordTag.allMatches(body).toList();
      if (tags.isEmpty) {
        final text = _sanitizeLineText(body);
        if (text.isNotEmpty) {
          lines.add(
            LyricLine(
              start: Duration(milliseconds: lineStartMs),
              end: Duration(milliseconds: lineStartMs),
              text: text,
            ),
          );
        }
        continue;
      }

      final words = <LyricWord>[];
      for (var index = 0; index < tags.length; index++) {
        final tag = tags[index];
        final wordStartMs = _tagToMillis(tag);
        if (wordStartMs == null) {
          continue;
        }
        final textEnd = index + 1 < tags.length
            ? tags[index + 1].start
            : body.length;
        final text = _sanitizeWordText(body.substring(tag.end, textEnd));
        if (text.isEmpty) {
          continue;
        }

        final absoluteStartMs = wordStartMs < lineStartMs
            ? lineStartMs + wordStartMs
            : wordStartMs;
        var endMs = absoluteStartMs + 1;
        if (index + 1 < tags.length) {
          final nextMs = _tagToMillis(tags[index + 1]);
          if (nextMs != null) {
            endMs = nextMs < lineStartMs ? lineStartMs + nextMs : nextMs;
          }
        }

        words.add(
          LyricWord(
            text: text,
            start: Duration(milliseconds: absoluteStartMs),
            end: Duration(milliseconds: endMs),
            endsWithSpace: text.trimRight().length != text.length,
          ),
        );
      }

      if (words.isEmpty) {
        continue;
      }
      var endMs = lineStartMs;
      for (final word in words) {
        if (word.end.inMilliseconds > endMs) {
          endMs = word.end.inMilliseconds;
        }
      }
      lines.add(
        LyricLine(
          start: Duration(milliseconds: lineStartMs),
          end: Duration(milliseconds: endMs),
          text: _sanitizeLineText(words.map((word) => word.text).join()),
          words: words,
        ),
      );
    }

    lines.sort((a, b) => a.start.compareTo(b.start));
    return lines;
  }

  static int? _tagToMillis(RegExpMatch tag) {
    final minutes = int.tryParse(tag.group(1) ?? '');
    final seconds = int.tryParse(tag.group(2) ?? '');
    if (minutes == null || seconds == null) {
      return null;
    }
    return minutes * 60000 + seconds * 1000 + _fractionToMillis(tag.group(3));
  }

  /// 解析普通 LRC，支持一行多个时间标签与 `[offset:]`。
  static List<LyricLine> parseLrc(String raw) {
    final parsed = <LyricLine>[];
    var offsetMs = 0;

    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }

      final offset = _offsetTag.firstMatch(line);
      if (offset != null) {
        offsetMs = int.tryParse(offset.group(1)!) ?? 0;
        continue;
      }

      final tags = _lrcTag.allMatches(line).toList();
      if (tags.isEmpty) {
        continue;
      }
      final text = _sanitizeLineText(line.substring(tags.last.end));
      if (text.isEmpty) {
        continue;
      }

      for (final tag in tags) {
        final minutes = int.tryParse(tag.group(1) ?? '') ?? 0;
        final seconds = int.tryParse(tag.group(2) ?? '') ?? 0;
        final millis = _fractionToMillis(tag.group(3));
        parsed.add(
          LyricLine(
            start: Duration(
              milliseconds:
                  minutes * 60000 + seconds * 1000 + millis + offsetMs,
            ),
            end: Duration(
              milliseconds:
                  minutes * 60000 + seconds * 1000 + millis + offsetMs,
            ),
            text: text,
          ),
        );
      }
    }

    parsed.sort((a, b) => a.start.compareTo(b.start));
    return [
      for (var index = 0; index < parsed.length; index++)
        LyricLine(
          start: parsed[index].start,
          end: index + 1 < parsed.length
              ? parsed[index + 1].start
              : parsed[index].start + const Duration(seconds: 5),
          text: parsed[index].text,
        ),
    ];
  }

  /// 把 LRC 的毫秒/厘秒时间标签统一成毫秒。
  static int _fractionToMillis(String? fraction) {
    if (fraction == null || fraction.isEmpty) {
      return 0;
    }
    final value = int.tryParse(fraction) ?? 0;
    return switch (fraction.length) {
      1 => value * 100,
      2 => value * 10,
      _ => value,
    };
  }

  /// 翻译通常是行级 LRC；若平台给出逐字译文或罗马音，也一并兼容。
  static List<LyricLine> _parseTranslation(String raw) {
    final lrc = parseLrc(raw);
    if (lrc.isNotEmpty) {
      return lrc;
    }

    if (!_parenTag.hasMatch(raw) && !_angleTag.hasMatch(raw)) {
      return const [];
    }

    // QRC 的文本在时间标签前，YRC/KRC 在标签后；绝对/相对时间都试一次。
    final textBeforeTag = _isTextBeforeTag(raw);
    final absolute = parseWordSynced(
      raw,
      offsetBased: false,
      textBeforeTag: textBeforeTag,
    );
    if (absolute.isNotEmpty) {
      return absolute;
    }
    return parseWordSynced(
      raw,
      offsetBased: true,
      textBeforeTag: textBeforeTag,
    );
  }

  /// 判断逐字格式是「文本在前」还是「标签在前」。
  static bool _isTextBeforeTag(String raw) {
    for (final rawLine in raw.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        continue;
      }
      final head = _wordLine.firstMatch(line);
      if (head == null) {
        continue;
      }
      final body = head.group(3)!;
      final first = _parenTag.firstMatch(body) ?? _angleTag.firstMatch(body);
      if (first == null) {
        continue;
      }
      return body.substring(0, first.start).trim().isNotEmpty;
    }
    return false;
  }

  static List<LyricLine> _attachTranslations(
    List<LyricLine> lines,
    String? raw,
  ) {
    if (raw == null || raw.trim().isEmpty) {
      return lines;
    }
    final translations = _parseTranslation(raw);
    if (translations.isEmpty) {
      return lines;
    }

    final result = <LyricLine>[];
    for (final line in lines) {
      final match = _nearest(translations, line.start);
      result.add(
        _copyLine(
          line,
          translation: match?.text ?? line.translation,
          translationWords: match?.words ?? line.translationWords,
        ),
      );
    }
    return result;
  }

  static List<LyricLine> _attachRomanization(
    List<LyricLine> lines,
    String? raw,
  ) {
    if (raw == null || raw.trim().isEmpty) {
      return lines;
    }
    final romanizations = _parseTranslation(raw);
    if (romanizations.isEmpty) {
      return lines;
    }

    return [
      for (final line in lines)
        _copyLine(
          line,
          romanization:
              _nearest(romanizations, line.start)?.text ?? line.romanization,
        ),
    ];
  }

  static LyricLine _copyLine(
    LyricLine line, {
    String? translation,
    List<LyricWord>? translationWords,
    String? romanization,
  }) {
    return LyricLine(
      start: line.start,
      end: line.end,
      text: line.text,
      kind: line.kind,
      words: line.words,
      translation: translation ?? line.translation,
      translationWords: translationWords ?? line.translationWords,
      romanization: romanization ?? line.romanization,
    );
  }

  /// 按时间就近匹配译文/音译，容忍平台间几十毫秒的偏差。
  static LyricLine? _nearest(List<LyricLine> candidates, Duration target) {
    const toleranceMs = 250;
    LyricLine? best;
    var bestDelta = toleranceMs + 1;

    for (final line in candidates) {
      final delta = (line.start - target).inMilliseconds.abs();
      if (delta < bestDelta) {
        best = line;
        bestDelta = delta;
      }
    }
    return bestDelta <= toleranceMs ? best : null;
  }

  static String _sanitizeWordText(String raw) {
    return raw.replaceAll('\r', '').replaceAll('\n', '');
  }

  static String _sanitizeLineText(String raw) {
    return raw
        .replaceAll('\r', '')
        .replaceAll('\n', '')
        .replaceAll('\uFEFF', '')
        .trim();
  }
}
