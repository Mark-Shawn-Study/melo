import 'package:dio/dio.dart';

import '../search_models.dart';

/// 各平台搜索能力的最小接口，应用直接请求平台接口。
abstract interface class PlatformSearchClient {
  Future<SearchResultPage> search(
    String keyword, {
    required int page,
    required int pageSize,
    CancelToken? cancelToken,
  });

  Future<List<HotKeyword>> hotSearches();

  /// 输入过程中的搜索联想词，按平台各自接口获取。
  Future<List<String>> suggestions(String keyword, {CancelToken? cancelToken});
}
