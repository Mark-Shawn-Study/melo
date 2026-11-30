import '../../../search/data/search_models.dart';
import '../lyrics_models.dart';

/// 把各平台解析出来的歌词统一成可缓存、可直接渲染的结构。
///
/// 这里集中处理所有平台差异带来的脏数据，渲染层不再做任何兜底。
Lyrics normalizeLyrics({
  required List<LyricLine> lines,
  LyricsSource? source,
  SearchSong? song,
}) {
  final cleaned = <LyricLine>[];

  for (final line in lines) {
    final words = _normalizeWords(line.words);
    final translationWords = _normalizeWords(line.translationWords);
    final text = _cleanText(
      line.text.isNotEmpty
          ? line.text
          : (words ?? const []).map((word) => word.text).join(),
    );
    if (text.isEmpty) {
      continue;
    }
    cleaned.add(
      LyricLine(
        start: line.start,
        end: line.end,
        text: text,
        kind: line.kind,
        words: words,
        translation: _cleanOptional(line.translation),
        translationWords: translationWords,
        romanization: _cleanOptional(line.romanization),
      ),
    );
  }

  cleaned.sort((a, b) => a.start.compareTo(b.start));
  _dropLeadingTitleLine(cleaned, song);

  final result = <LyricLine>[];
  for (var index = 0; index < cleaned.length; index++) {
    final line = cleaned[index];
    final nextStart = index + 1 < cleaned.length
        ? cleaned[index + 1].start
        : null;

    var end = line.end;
    if (line.words != null && line.words!.isNotEmpty) {
      end = _maxDuration(end, line.words!.last.end);
    }
    if (nextStart != null) {
      end = _maxDuration(end, nextStart);
    }
    if (end <= line.start) {
      end = line.start + const Duration(seconds: 5);
    }

    result.add(
      LyricLine(
        start: line.start,
        end: end,
        text: line.text,
        kind: _isCredit(line.text) ? LyricLineKind.credit : line.kind,
        words: line.words,
        translation: line.translation,
        translationWords: line.translationWords,
        romanization: line.romanization,
      ),
    );
  }

  return Lyrics(lines: result, synced: true, source: source);
}

/// 去掉酷狗/QQ 常见的首行「歌名 - 歌手」标题。
void _dropLeadingTitleLine(List<LyricLine> lines, SearchSong? song) {
  if (song == null || lines.isEmpty) {
    return;
  }
  final first = lines.first;
  if (first.start != Duration.zero || !first.text.startsWith(song.title)) {
    return;
  }
  if (!first.text.contains(' - ')) {
    return;
  }
  lines.removeAt(0);
}

List<LyricWord>? _normalizeWords(List<LyricWord>? words) {
  if (words == null || words.isEmpty) {
    return null;
  }

  final cleaned = <LyricWord>[];
  for (final word in words) {
    final text = word.text.replaceAll('\r', '').replaceAll('\n', '');
    if (text.isEmpty) {
      continue;
    }
    cleaned.add(
      LyricWord(
        text: text,
        start: word.start,
        end: word.end,
        endsWithSpace:
            word.endsWithSpace || text.endsWith(' ') || text.endsWith('\u3000'),
      ),
    );
  }
  if (cleaned.isEmpty) {
    return null;
  }

  cleaned.sort((a, b) => a.start.compareTo(b.start));

  final result = <LyricWord>[];
  for (var index = 0; index < cleaned.length; index++) {
    final word = cleaned[index];
    final nextStart = index + 1 < cleaned.length
        ? cleaned[index + 1].start
        : null;

    var end = word.end;
    if (end <= word.start) {
      end = word.start + const Duration(milliseconds: 1);
    }
    // 词与词重叠时，当前词的扫描终点不能越过下一词起点。
    if (nextStart != null && nextStart > word.start && end > nextStart) {
      end = nextStart;
    }

    result.add(
      LyricWord(
        text: word.text,
        start: word.start,
        end: end,
        endsWithSpace: word.endsWithSpace,
      ),
    );
  }
  return result;
}

final _creditPattern = RegExp(
  r'^\s*(作词|作曲|编曲|制作人|出品|监制|混音|母带|录音|和声|吉他|贝斯|鼓|弦乐|词|曲|OP|SP)\s*[:：]',
  caseSensitive: false,
);

final _creditEnglishPattern = RegExp(
  r'^\s*(lyrics?|composed?|arranged?|produced?|mixed?|mastered?)\s+by\b',
  caseSensitive: false,
);

bool _isCredit(String text) {
  return _creditPattern.hasMatch(text) || _creditEnglishPattern.hasMatch(text);
}

Duration _maxDuration(Duration a, Duration b) => a >= b ? a : b;

String _cleanText(String raw) {
  return raw.replaceAll('\uFEFF', '').trim();
}

String? _cleanOptional(String? raw) {
  if (raw == null) {
    return null;
  }
  final text = _cleanText(raw);
  return text.isEmpty ? null : text;
}
