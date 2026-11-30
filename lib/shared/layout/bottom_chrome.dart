/// 悬浮底栏的尺寸约定，页面与底栏共用，避免内容被遮挡。
abstract final class BottomChrome {
  static const double horizontalMargin = 12;
  static const double bottomMargin = 12;
  static const double gap = 8;
  static const double navHeight = 66;
  static const double miniPlayerHeight = 72;

  /// 迷你播放器 + 间距 + 导航栏 + 底部留白，不含系统手势区。
  static const double contentInset =
      miniPlayerHeight + gap + navHeight + bottomMargin;
}
