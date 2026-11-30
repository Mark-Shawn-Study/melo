import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/storage/preferences_provider.dart';

/// 搜索历史的本地持久化：字符串数组，最近搜索在前。
class SearchHistoryRepository {
  SearchHistoryRepository(this._prefs);

  final SharedPreferencesAsync _prefs;

  static const storageKey = 'search_history_v1';

  Future<List<String>> load() async {
    final raw = await _prefs.getStringList(storageKey);
    if (raw == null || raw.isEmpty) {
      return const [];
    }
    return [
      for (final keyword in raw)
        if (keyword.trim().isNotEmpty) keyword,
    ];
  }

  Future<void> save(List<String> keywords) {
    return _prefs.setStringList(storageKey, keywords);
  }
}

final searchHistoryRepositoryProvider = Provider<SearchHistoryRepository>(
  (ref) => SearchHistoryRepository(ref.watch(preferencesProvider)),
);
