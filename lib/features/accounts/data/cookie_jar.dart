/// 平台登录态使用的 Cookie 容器。
typedef CookieJar = Map<String, String>;

/// 解析 `a=1; b=2` 形式的 Cookie 字符串。
CookieJar parseCookieString(String? raw) {
  final jar = <String, String>{};
  if (raw == null || raw.isEmpty) {
    return jar;
  }
  for (final part in raw.split(';')) {
    final index = part.indexOf('=');
    if (index <= 0) {
      continue;
    }
    final key = part.substring(0, index).trim();
    final value = part.substring(index + 1).trim();
    if (key.isNotEmpty) {
      jar[key] = value;
    }
  }
  return jar;
}

/// 序列化为请求头使用的 `a=1; b=2` 形式。
String serializeCookie(CookieJar jar) {
  return jar.entries
      .where((entry) => entry.key.isNotEmpty && entry.value.isNotEmpty)
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');
}

/// 合并响应中的 Set-Cookie 行，忽略删除标记与空值。
CookieJar mergeSetCookieHeaders(CookieJar jar, List<String>? headers) {
  if (headers == null || headers.isEmpty) {
    return jar;
  }
  for (final line in headers) {
    final pair = line.split(';').first;
    final index = pair.indexOf('=');
    if (index <= 0) {
      continue;
    }
    final key = pair.substring(0, index).trim();
    final value = pair.substring(index + 1).trim();
    if (key.isEmpty || value.isEmpty || value == 'deleted') {
      continue;
    }
    jar[key] = value;
  }
  return jar;
}

/// 把另一份 Cookie 合并进来（后者覆盖前者）。
CookieJar mergeCookieJar(CookieJar jar, CookieJar other) {
  for (final entry in other.entries) {
    if (entry.key.isNotEmpty && entry.value.isNotEmpty) {
      jar[entry.key] = entry.value;
    }
  }
  return jar;
}
