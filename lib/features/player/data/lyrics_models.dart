/// 歌词行的类型。
enum LyricLineKind {
  /// 正文歌词。
  lyric,

  /// 作词/作曲/制作等版权信息，展示时可弱化。
  credit,
}

/// 逐字歌词中的单个词（部分平台按字符给出）。
class LyricWord {
  const LyricWord({
    required this.text,
    required this.start,
    required this.end,
    this.endsWithSpace = false,
  });

  /// 原文片段，可能带首尾空格，用于还原行内排版。
  final String text;
  final Duration start;
  final Duration end;

  /// 该词后是否应保留一个空格，中英混排时用于拼接。
  final bool endsWithSpace;

  Map<String, dynamic> toJson() {
    return {
      't': text,
      's': start.inMilliseconds,
      'e': end.inMilliseconds,
      if (endsWithSpace) 'sp': true,
    };
  }

  static LyricWord? fromJson(Map<String, dynamic> json) {
    final text = json['t'];
    final start = json['s'];
    final end = json['e'];
    if (text is! String || text.isEmpty || start is! num || end is! num) {
      return null;
    }
    final startMs = start.toInt();
    final endMs = end.toInt();
    if (startMs < 0 || endMs < startMs) {
      return null;
    }
    return LyricWord(
      text: text,
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
      endsWithSpace: json['sp'] == true,
    );
  }
}

/// 歌词的单行数据。
class LyricLine {
  const LyricLine({
    required this.start,
    required this.end,
    required this.text,
    this.kind = LyricLineKind.lyric,
    this.words,
    this.translation,
    this.translationWords,
    this.romanization,
  });

  /// 该行开始播放的时间点。
  final Duration start;

  /// 该行结束时间。归一化后一定大于等于 [start]。
  final Duration end;

  final String text;
  final LyricLineKind kind;

  /// 逐字时间轴；平台未提供逐字歌词时为 null。
  final List<LyricWord>? words;

  /// 原文下方的译文，没有则为空。
  final String? translation;

  /// 逐字译文；与 [translation] 同时存在时，渲染优先使用它。
  final List<LyricWord>? translationWords;

  /// 逐行音译（罗马音），没有则为空。
  final String? romanization;

  bool get hasWords => words != null && words!.isNotEmpty;

  bool get hasTranslationWords =>
      translationWords != null && translationWords!.isNotEmpty;

  Map<String, dynamic> toJson() {
    return {
      's': start.inMilliseconds,
      'e': end.inMilliseconds,
      't': text,
      if (kind != LyricLineKind.lyric) 'kind': kind.name,
      if (words != null && words!.isNotEmpty)
        'w': [for (final word in words!) word.toJson()],
      if (translation != null && translation!.isNotEmpty) 'tr': translation,
      if (translationWords != null && translationWords!.isNotEmpty)
        'tw': [for (final word in translationWords!) word.toJson()],
      if (romanization != null && romanization!.isNotEmpty) 'ro': romanization,
    };
  }

  static LyricLine? fromJson(Map<String, dynamic> json) {
    final text = json['t'];
    final start = json['s'];
    final end = json['e'];
    if (text is! String || text.isEmpty || start is! num || end is! num) {
      return null;
    }
    final startMs = start.toInt();
    final endMs = end.toInt();
    if (startMs < 0 || endMs < startMs) {
      return null;
    }

    return LyricLine(
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
      text: text,
      kind: json['kind'] == LyricLineKind.credit.name
          ? LyricLineKind.credit
          : LyricLineKind.lyric,
      words: _wordsFromJson(json['w']),
      translation: _stringOrNull(json['tr']),
      translationWords: _wordsFromJson(json['tw']),
      romanization: _stringOrNull(json['ro']),
    );
  }

  static List<LyricWord>? _wordsFromJson(Object? raw) {
    if (raw is! List) {
      return null;
    }
    final words = <LyricWord>[];
    for (final item in raw.whereType<Map>()) {
      final word = LyricWord.fromJson(Map<String, dynamic>.from(item));
      if (word != null) {
        words.add(word);
      }
    }
    return words.isEmpty ? null : words;
  }

  static String? _stringOrNull(Object? raw) {
    if (raw is! String || raw.trim().isEmpty) {
      return null;
    }
    return raw;
  }
}

/// 歌词的来源信息，用于缓存校验与调试。
class LyricsSource {
  const LyricsSource({
    required this.platform,
    required this.songId,
    required this.format,
    required this.fetchedAt,
    this.sourceVersion,
  });

  final String platform;
  final String songId;

  /// 原始格式：yrc / qrc / krc / lrc。
  final String format;

  /// 平台的歌词版本号（网易云 version、QQ qrc_t 等）。
  final String? sourceVersion;
  final DateTime fetchedAt;

  Map<String, dynamic> toJson() {
    return {
      'platform': platform,
      'songId': songId,
      'format': format,
      if (sourceVersion != null && sourceVersion!.isNotEmpty)
        'version': sourceVersion,
      'fetchedAt': fetchedAt.millisecondsSinceEpoch,
    };
  }

  static LyricsSource? fromJson(Map<String, dynamic> json) {
    final platform = json['platform'];
    final songId = json['songId'];
    if (platform is! String || songId is! String) {
      return null;
    }
    final fetchedAt = json['fetchedAt'];
    return LyricsSource(
      platform: platform,
      songId: songId,
      format: json['format'] as String? ?? 'unknown',
      sourceVersion: json['version'] as String?,
      fetchedAt: fetchedAt is num
          ? DateTime.fromMillisecondsSinceEpoch(fetchedAt.toInt())
          : DateTime.now(),
    );
  }
}

/// 一首歌的歌词，也是缓存与跨平台渲染的统一契约。
class Lyrics {
  const Lyrics({required this.lines, required this.synced, this.source});

  /// 当前归一化结构的版本号，缓存失效与迁移依据。
  ///
  /// v2：修复 QQ 歌词 XML 中未转义引号导致的歌词截断，旧缓存需要重新拉取。
  static const schemaVersion = 2;

  final List<LyricLine> lines;

  /// 是否带时间轴。为 false 时表示只有整段文本的静态歌词。
  final bool synced;

  /// 来源信息；纯文本或演示歌词可以为 null。
  final LyricsSource? source;

  /// 是否包含逐字时间轴。
  bool get hasWordTimings => lines.any((line) => line.hasWords);

  /// 是否包含可跟随的逐字译文。
  bool get hasTranslationTimings =>
      lines.any((line) => line.hasTranslationWords);

  /// 是否包含任意译文，决定翻译开关是否可用。
  bool get hasTranslations => lines.any((line) => line.translation != null);

  /// 是否包含任意罗马音，决定罗马音开关是否可用。
  bool get hasRomanization => lines.any((line) => line.romanization != null);

  Map<String, dynamic> toJson() {
    return {
      'schema': schemaVersion,
      'synced': synced,
      if (source != null) 'source': source!.toJson(),
      'lines': [for (final line in lines) line.toJson()],
    };
  }

  static Lyrics? fromJson(Map<String, dynamic> json) {
    final schema = json['schema'];
    if (schema is! num || schema.toInt() != schemaVersion) {
      // 旧版本缓存可能包含被截断的歌词，更新版本的结构也无法安全解析。
      return null;
    }
    final rawLines = json['lines'];
    if (rawLines is! List) {
      return null;
    }
    final lines = <LyricLine>[];
    for (final item in rawLines.whereType<Map>()) {
      final line = LyricLine.fromJson(Map<String, dynamic>.from(item));
      if (line != null) {
        lines.add(line);
      }
    }
    if (lines.isEmpty) {
      return null;
    }
    final rawSource = json['source'];
    return Lyrics(
      lines: lines,
      synced: json['synced'] as bool? ?? true,
      source: rawSource is Map
          ? LyricsSource.fromJson(Map<String, dynamic>.from(rawSource))
          : null,
    );
  }
}
