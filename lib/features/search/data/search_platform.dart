/// 搜索页当前支持的平台，点击切换时按声明顺序轮转。
enum SearchPlatform {
  netease('网易云', '网易'),
  qqMusic('QQ 音乐', 'QQ'),
  kugou('酷狗', '酷狗'),
  podcast('播客', '播客');

  const SearchPlatform(this.label, this.shortLabel);

  /// 可搜索、可登录、可导入在线歌单的流媒体平台。
  ///
  /// [podcast] 只是播放来源，不参与搜索与账号体系，遍历平台选项时必须
  /// 使用该白名单而不是 [values]。
  static const List<SearchPlatform> streamingPlatforms = [
    SearchPlatform.netease,
    SearchPlatform.qqMusic,
    SearchPlatform.kugou,
  ];

  /// 用于热搜榜标题等完整名称。
  final String label;

  /// 用于圆形切换按钮的短名称。
  final String shortLabel;

  SearchPlatform get next {
    final index = streamingPlatforms.indexOf(this);
    if (index < 0) {
      return streamingPlatforms.first;
    }
    return streamingPlatforms[(index + 1) % streamingPlatforms.length];
  }

  /// melo-server 使用的平台标识。
  String get serverKey => switch (this) {
    SearchPlatform.netease => 'netease',
    SearchPlatform.qqMusic => 'qq',
    SearchPlatform.kugou => 'kugou',
    SearchPlatform.podcast => 'podcast',
  };

  /// 从 melo-server 的平台标识还原枚举。
  static SearchPlatform? fromServerKey(String? value) => switch (value) {
    'netease' => SearchPlatform.netease,
    'qq' => SearchPlatform.qqMusic,
    'kugou' => SearchPlatform.kugou,
    'podcast' => SearchPlatform.podcast,
    _ => null,
  };
}
