import 'dart:convert';

import 'package:dio/dio.dart';

/// 解析平台返回的 JSON 对象；空响应或非对象时返回空 Map。
Map<String, dynamic> decodeJsonMap(Response<dynamic> response) {
  final data = response.data;
  final String text;
  if (data is String) {
    text = data;
  } else if (data is List<int>) {
    text = utf8.decode(data, allowMalformed: true);
  } else {
    return const {};
  }
  if (text.trim().isEmpty) {
    return const {};
  }
  try {
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : const {};
  } on FormatException {
    return const {};
  }
}

List<String> setCookieLines(Response<dynamic> response) {
  for (final entry in response.headers.map.entries) {
    if (entry.key.toLowerCase() == 'set-cookie') {
      return entry.value;
    }
  }
  return const [];
}

String? responseHeader(Response<dynamic> response, String name) {
  for (final entry in response.headers.map.entries) {
    if (entry.key.toLowerCase() == name.toLowerCase()) {
      return entry.value.isEmpty ? null : entry.value.first;
    }
  }
  return null;
}
