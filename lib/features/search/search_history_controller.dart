import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import 'data/search_history_repository.dart';

class SearchHistoryState {
  const SearchHistoryState({this.keywords = const [], this.loaded = false});

  /// 最近搜索在前，最多 [SearchHistoryController.maxEntries] 条。
  final List<String> keywords;

  /// 是否已完成首次本地读取。
  final bool loaded;
}

/// 搜索历史：负责本地加载、去重记录与持久化。
class SearchHistoryController extends Notifier<SearchHistoryState> {
  static const maxEntries = 20;

  @override
  SearchHistoryState build() {
    unawaited(_restore());
    return const SearchHistoryState();
  }

  Future<void> _restore() async {
    // 让 build 先完成初始化；否则仓库同步抛错时会在 build 期间读取 state。
    await Future<void>.delayed(Duration.zero);
    try {
      final restored = await ref.read(searchHistoryRepositoryProvider).load();

      // 读取期间可能已产生了新的搜索，以内存中的记录优先合并。
      final keywords = [...state.keywords];
      for (final keyword in restored) {
        if (!keywords.contains(keyword)) {
          keywords.add(keyword);
        }
      }

      state = SearchHistoryState(
        keywords: keywords.take(maxEntries).toList(),
        loaded: true,
      );
    } catch (error, stackTrace) {
      appLogger.e('读取搜索历史失败', error: error, stackTrace: stackTrace);
      state = SearchHistoryState(keywords: state.keywords, loaded: true);
    }
  }

  /// 记录一次搜索：移到最前，超出上限时丢弃最旧的。
  Future<void> record(String rawKeyword) async {
    final keyword = rawKeyword.trim();
    if (keyword.isEmpty) {
      return;
    }

    state = SearchHistoryState(
      keywords: [
        keyword,
        for (final item in state.keywords)
          if (item != keyword) item,
      ].take(maxEntries).toList(),
      loaded: true,
    );
    await _persist();
  }

  Future<void> remove(String keyword) async {
    if (!state.keywords.contains(keyword)) {
      return;
    }

    state = SearchHistoryState(
      keywords: [
        for (final item in state.keywords)
          if (item != keyword) item,
      ],
      loaded: true,
    );
    await _persist();
  }

  Future<void> clear() async {
    if (state.keywords.isEmpty) {
      return;
    }

    state = const SearchHistoryState(loaded: true);
    await _persist();
  }

  Future<void> _persist() async {
    try {
      await ref.read(searchHistoryRepositoryProvider).save(state.keywords);
    } catch (error, stackTrace) {
      appLogger.e('保存搜索历史失败', error: error, stackTrace: stackTrace);
    }
  }
}

final searchHistoryControllerProvider =
    NotifierProvider<SearchHistoryController, SearchHistoryState>(
      SearchHistoryController.new,
    );
