import 'dart:async';

import 'package:flutter/material.dart';

/// 列表项入场：错峰淡入 + 上浮，参数对齐 SPICaMusic。
///
/// 延迟 35ms × order，时长 250 + 45 × order（上限 550ms），
/// 曲线 cubic-bezier(0.4, 0.1, 0, 1)，位移 28dp。
class EntranceReveal extends StatefulWidget {
  const EntranceReveal({
    super.key,
    required this.order,
    required this.play,
    required this.child,
  });

  final int order;

  /// 入场窗口结束后置为 false：之后构建的项直接显示，滚动时不再逐项入场。
  final bool play;

  final Widget child;

  @override
  State<EntranceReveal> createState() => _EntranceRevealState();
}

class _EntranceRevealState extends State<EntranceReveal>
    with SingleTickerProviderStateMixin {
  static const _stagger = Duration(milliseconds: 35);
  static const _maxOrder = 7;
  static const _translation = 28.0;
  static const _curve = Cubic(0.4, 0.1, 0, 1);

  late final int _order = widget.order.clamp(0, _maxOrder);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 250 + 45 * _order),
    value: widget.play ? 0 : 1,
  );
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    if (widget.play) {
      _delay = Timer(_stagger * _order, () {
        if (mounted) {
          _controller.forward();
        }
      });
    }
  }

  @override
  void didUpdateWidget(covariant EntranceReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.play && _controller.value < 1) {
      _delay?.cancel();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final progress = _curve.transform(_controller.value.clamp(0.0, 1.0));
        if (reduceMotion) {
          return Opacity(opacity: progress, child: child);
        }
        return Transform.translate(
          offset: Offset(0, _translation * (1 - progress)),
          child: Opacity(opacity: progress, child: child),
        );
      },
      child: widget.child,
    );
  }
}
