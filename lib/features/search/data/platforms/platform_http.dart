import 'dart:convert';

import 'package:dio/dio.dart';

import '../search_models.dart';

/// 平台接口有时返回 text/html，这里统一按文本取出再解析 JSON。
Map<String, dynamic> decodeJsonResponse(Response<String> response) {
  final body = response.data;
  if (body == null || body.isEmpty) {
    throw const SearchException('平台返回空响应');
  }
  try {
    final decoded = jsonDecode(body);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
  } on FormatException {
    // 统一在下方抛出可读错误。
  }
  throw const SearchException('平台返回数据格式异常');
}
