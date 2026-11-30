/// 首页轮播的远程配置。
///
/// 服务端按「页」下发数据：每一页对应一条横向轮播，页内 [items] 为卡片。
/// [enabled] 是 OTA 总开关，关闭后整个轮播区从首页隐藏。
class DiscoverCarouselConfig {
  const DiscoverCarouselConfig({required this.enabled, required this.pages});

  final bool enabled;
  final List<DiscoverCarouselPage> pages;

  factory DiscoverCarouselConfig.fromJson(Map<String, dynamic> json) {
    final rawPages = json['pages'];
    return DiscoverCarouselConfig(
      enabled: json['enabled'] == true,
      pages: [
        if (rawPages is List)
          for (final rawPage in rawPages)
            if (rawPage is Map)
              DiscoverCarouselPage.fromJson(Map<String, dynamic>.from(rawPage)),
      ],
    );
  }
}

/// 一页轮播数据。
class DiscoverCarouselPage {
  const DiscoverCarouselPage({
    required this.id,
    required this.initialIndex,
    required this.items,
  });

  final String id;

  /// 首屏焦点下标，服务端可指定初始停留位置。
  final int initialIndex;

  final List<DiscoverCarouselItem> items;

  factory DiscoverCarouselPage.fromJson(Map<String, dynamic> json) {
    final rawItems = json['items'];
    final initialIndex = json['initialIndex'];
    return DiscoverCarouselPage(
      id: _readString(json['id']),
      initialIndex: initialIndex is int && initialIndex > 0 ? initialIndex : 0,
      items: [
        if (rawItems is List)
          for (final rawItem in rawItems)
            if (rawItem is Map)
              DiscoverCarouselItem.fromJson(Map<String, dynamic>.from(rawItem)),
      ],
    );
  }
}

/// 一张轮播卡片。
class DiscoverCarouselItem {
  const DiscoverCarouselItem({
    required this.tag,
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.action,
  });

  /// 卡片左上角的栏目标签。
  final String tag;

  /// 卡片标题。
  final String title;

  /// 卡片副标题，例如歌手与推荐语。
  final String subtitle;

  /// 卡片背景图。
  final String imageUrl;

  /// 点击卡片后执行的动作，由服务端随数据一起下发。
  final DiscoverCarouselAction action;

  factory DiscoverCarouselItem.fromJson(Map<String, dynamic> json) {
    final rawAction = json['action'];
    return DiscoverCarouselItem(
      tag: _readString(json['tag']),
      title: _readString(json['title']),
      subtitle: _readString(json['subtitle']),
      imageUrl: _readString(json['imageUrl']),
      action: rawAction is Map
          ? DiscoverCarouselAction.fromJson(
              Map<String, dynamic>.from(rawAction),
            )
          : const DiscoverCarouselAction.none(),
    );
  }
}

/// 卡片点击动作类型；未知类型统一按无动作处理，便于服务端渐进扩展。
enum DiscoverCarouselActionType {
  none,
  route;

  static DiscoverCarouselActionType parse(Object? raw) {
    return switch (raw) {
      'route' => DiscoverCarouselActionType.route,
      _ => DiscoverCarouselActionType.none,
    };
  }
}

class DiscoverCarouselAction {
  const DiscoverCarouselAction({required this.type, this.target});

  const DiscoverCarouselAction.none()
    : type = DiscoverCarouselActionType.none,
      target = null;

  final DiscoverCarouselActionType type;

  /// 目标值，例如应用内路由地址。
  final String? target;

  factory DiscoverCarouselAction.fromJson(Map<String, dynamic> json) {
    final target = json['target'];
    return DiscoverCarouselAction(
      type: DiscoverCarouselActionType.parse(json['type']),
      target: target is String && target.isNotEmpty ? target : null,
    );
  }
}

String _readString(Object? value) => value is String ? value : '';
