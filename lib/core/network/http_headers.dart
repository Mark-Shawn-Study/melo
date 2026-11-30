/// 桌面浏览器 UA，平台搜索接口与图片 CDN 共用。
const desktopUserAgent =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
    '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

/// 封面图片请求头。
///
/// 网易云 CDN 会拒绝 Dart 默认 UA（返回 403），必须显式声明浏览器 UA。
const coverImageHeaders = <String, String>{
  'User-Agent': desktopUserAgent,
  'Referer': 'https://music.163.com/',
};
