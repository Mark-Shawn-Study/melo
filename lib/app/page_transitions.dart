import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// 页面与底部导航共用的切换动画参数，取自 PixelPlayer。
///
/// - 页面推入 / 返回使用 AOSP shared axis：新页面从右侧 1/3 屏滑入并淡入，
///   旧页面向左退 1/3 屏并轻微缩小（不淡出）；返回时顶部页面向右滑出整屏，
///   旧页面从左 1/3 屏滑回。
/// - 底部导航切换沿用 PixelPlayer 主页面切换：横向滑动 1/2 屏 + 淡入淡出。
abstract final class MeloMotion {
  /// PixelPlayer 页面转场时长（AOSP_TRANSITION_DURATION）。
  static const pageDuration = Duration(milliseconds: 350);

  /// PixelPlayer 底部导航切换时长（BOTTOM_NAV_TRANSITION_DURATION）。
  static const branchDuration = Duration(milliseconds: 380);

  /// Pixel / M3 emphasized 曲线：起步快、收尾稳。
  static const emphasized = Cubic(0.2, 0.0, 0.0, 1.0);

  /// 页面推入 / 返回时新页面的横向位移占屏宽的比例。
  static const pageOffset = 1 / 3;

  /// 底部导航切换时页面的横向位移占屏宽的比例。
  static const branchOffset = 0.5;

  /// 旧页面被新页面覆盖时缩小到的比例。
  static const coveredScale = 0.92;

  /// 返回时顶部页面缩小到的比例。
  static const poppedScale = 0.85;
}

/// 全局页面转场：PixelPlayer 的 shared-axis 横向滑动 + 缩放 + 淡入。
class MeloPageTransitionsBuilder extends PageTransitionsBuilder {
  const MeloPageTransitionsBuilder();

  @override
  Duration get transitionDuration => MeloMotion.pageDuration;

  @override
  Duration get reverseTransitionDuration => MeloMotion.pageDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return MeloPageTransition(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: child,
    );
  }
}

/// 页面自身的进出动画，以及被新页面覆盖时的退场动画。
///
/// 对应 PixelPlayer 的 `aospSharedAxisEnter/Exit/PopEnter/PopExit`：
/// 旧页面退场只位移和缩放、不改变透明度，避免页面淡出后透出底层黑色。
class MeloPageTransition extends StatelessWidget {
  const MeloPageTransition({
    super.key,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: Listenable.merge([animation, secondaryAnimation]),
      child: child,
      builder: (context, child) {
        final presence = animation.value.clamp(0.0, 1.0);
        final covered = secondaryAnimation.value.clamp(0.0, 1.0);

        var offset = 0.0;
        var scale = 1.0;
        var opacity = 1.0;

        if (animation.status == AnimationStatus.reverse) {
          // PopExit：顶部页面向右滑出整屏并缩小，不淡出。
          // 滑出曲线使用 PixelPlayer 的 f³，缩小时长与曲线同其余转场。
          final progress = (1 - presence).clamp(0.0, 1.0);
          offset = progress * progress * progress;
          scale =
              1 -
              (1 - MeloMotion.poppedScale) *
                  MeloMotion.emphasized.transform(progress);
        } else if (presence < 1) {
          // Enter：新页面从右侧 1/3 屏滑入并淡入。
          final eased = MeloMotion.emphasized.transform(presence);
          offset = (1 - eased) * MeloMotion.pageOffset;
          opacity = eased;
        } else if (secondaryAnimation.status == AnimationStatus.reverse) {
          // PopEnter：返回时旧页面从左 1/3 屏滑回并淡入。
          final progress = (1 - covered).clamp(0.0, 1.0);
          final eased = MeloMotion.emphasized.transform(progress);
          offset = -(1 - eased) * MeloMotion.pageOffset;
          opacity = eased;
        } else if (covered > 0) {
          // Exit：旧页面向左退 1/3 屏并轻微缩小，保持不透明。
          final eased = MeloMotion.emphasized.transform(covered);
          offset = -eased * MeloMotion.pageOffset;
          scale = 1 - (1 - MeloMotion.coveredScale) * eased;
        }

        return Opacity(
          opacity: opacity,
          child: FractionalTranslation(
            translation: Offset(offset, 0),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }
}

/// 底部导航的分支容器：切换时两个页面按方向横向滑动并淡入淡出。
///
/// 所有分支始终保持挂载，只把非当前分支 offstage，从而保留各 Tab 的
/// 滚动位置与导航状态。
class MeloBranchContainer extends StatefulWidget {
  const MeloBranchContainer({
    super.key,
    required this.navigationShell,
    required this.children,
  });

  final StatefulNavigationShell navigationShell;
  final List<Widget> children;

  @override
  State<MeloBranchContainer> createState() => _MeloBranchContainerState();
}

class _MeloBranchContainerState extends State<MeloBranchContainer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late int _currentIndex;
  late int _previousIndex;
  var _direction = 1;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.navigationShell.currentIndex;
    _previousIndex = _currentIndex;
    _controller = AnimationController(
      vsync: this,
      duration: MeloMotion.branchDuration,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant MeloBranchContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.navigationShell.currentIndex;
    if (next == _currentIndex) {
      return;
    }
    _previousIndex = _currentIndex;
    _direction = next > _currentIndex ? 1 : -1;
    _currentIndex = next;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ClipRect(
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surface,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final animating = _controller.isAnimating;
            final eased = MeloMotion.emphasized.transform(_controller.value);
            // 淡入淡出只占整个时长的一半，和 PixelPlayer 的底栏切换一致。
            final fade = MeloMotion.emphasized.transform(
              (_controller.value * 2).clamp(0.0, 1.0),
            );

            return Stack(
              fit: StackFit.expand,
              children: [
                for (var index = 0; index < widget.children.length; index++)
                  _branch(index, animating, eased, fade),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _branch(int index, bool animating, double eased, double fade) {
    final isCurrent = index == _currentIndex;
    final isPrevious = index == _previousIndex && animating;
    final visible = isCurrent || isPrevious;

    // 结构始终保持一致，避免动画开始 / 结束时重挂 Navigator 丢失页面状态。
    final double offset;
    final double opacity;
    if (!animating || !visible) {
      offset = 0;
      opacity = 1;
    } else if (isCurrent) {
      offset = _direction * (1 - eased) * MeloMotion.branchOffset;
      opacity = fade;
    } else {
      offset = -_direction * eased * MeloMotion.branchOffset;
      opacity = 1 - fade;
    }

    return IgnorePointer(
      ignoring: animating && visible,
      child: FractionalTranslation(
        translation: Offset(offset, 0),
        child: Opacity(
          opacity: opacity,
          child: Offstage(
            offstage: !visible,
            child: TickerMode(
              enabled: isCurrent,
              child: widget.children[index],
            ),
          ),
        ),
      ),
    );
  }
}
