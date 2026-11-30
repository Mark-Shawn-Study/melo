const _carouselCoverBase =
    'https://y.gtimg.cn/music/photo_new/T002R500x500M000';

/// 客户端内置的首页轮播回退配置。
///
/// 结构与服务端 OTA 接口一致：`enabled` 为显隐开关，`pages` 为分页数据，
/// 条目通过 `action` 指定点击行为。服务端不可达且本机没有缓存时使用。
const Map<String, dynamic> mockDiscoverCarouselPayload = {
  'enabled': true,
  'pages': [
    {
      'id': 'featured',
      'initialIndex': 0,
      'items': [
        {
          'tag': '编辑精选',
          'title': '晴天',
          'subtitle': '周杰伦 · 夏日重播',
          'imageUrl': '${_carouselCoverBase}000MkMni19ClKG.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '回忆杀',
          'title': '十年',
          'subtitle': '陈奕迅 · 华语经典',
          'imageUrl': '${_carouselCoverBase}000GDz8k03UOaI.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '通勤推荐',
          'title': '遇见',
          'subtitle': '孙燕姿 · 轻快出发',
          'imageUrl': '${_carouselCoverBase}002ehzTm0TxXC2.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '深夜慢摇',
          'title': '温柔',
          'subtitle': '五月天 · 把音量调低',
          'imageUrl': '${_carouselCoverBase}0042miPf28nzum.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '新歌雷达',
          'title': '光年之外',
          'subtitle': 'G.E.M. 邓紫棋 · 科幻宇宙',
          'imageUrl': '${_carouselCoverBase}001mTkmb4GJlh4.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
      ],
    },
    {
      'id': 'night',
      'initialIndex': 4,
      'items': [
        {
          'tag': '清晨第一首',
          'title': '晴天',
          'subtitle': '周杰伦 · 唤醒好心情',
          'imageUrl': '${_carouselCoverBase}000MkMni19ClKG.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '老歌新听',
          'title': '十年',
          'subtitle': '陈奕迅 · 时间回声',
          'imageUrl': '${_carouselCoverBase}000GDz8k03UOaI.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '微醺时刻',
          'title': '遇见',
          'subtitle': '孙燕姿 · 城市夜色',
          'imageUrl': '${_carouselCoverBase}002ehzTm0TxXC2.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '睡前电台',
          'title': '温柔',
          'subtitle': '五月天 · 晚安曲',
          'imageUrl': '${_carouselCoverBase}0042miPf28nzum.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
        {
          'tag': '夜间补给',
          'title': '光年之外',
          'subtitle': 'G.E.M. 邓紫棋 · 星际漫游',
          'imageUrl': '${_carouselCoverBase}001mTkmb4GJlh4.jpg',
          'action': {'type': 'route', 'target': '/search'},
        },
      ],
    },
  ],
};

