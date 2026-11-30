import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/listening_stats/listening_stats_models.dart';

/// 当日收听时段折线图。
///
/// 横轴按当前小时自适应：只展示截至当前小时的数据，并让数据铺满整条横轴；
/// 节点随时间推进变密，但横轴只显式标注 0 / 6 / 12 / 18 时。
class ListeningTimelineChart extends StatelessWidget {
  const ListeningTimelineChart({
    super.key,
    required this.hourlyMinutes,
    this.currentHour,
    this.height = 112,
  });

  final List<int> hourlyMinutes;

  /// 当前小时；默认读取系统时间，便于测试注入。
  final int? currentHour;

  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (hourlyMinutes.isEmpty) {
      return const SizedBox.shrink();
    }

    final nowHour = (currentHour ?? DateTime.now().hour).clamp(
      0,
      hourlyMinutes.length - 1,
    );
    final minutes = [
      for (var hour = 0; hour <= nowHour; hour++)
        hourlyMinutes[hour].toDouble(),
    ];
    final peakIndex = _peakIndex(minutes);
    final peakMinutes = minutes[peakIndex].toInt();

    return Semantics(
      label: '今日收听时段分布，0–$nowHour 时，$peakIndex 时前后收听最久，共 $peakMinutes 分钟',
      child: SizedBox(
        height: height,
        child: CustomPaint(
          painter: _ListeningTimelinePainter(
            minutes: minutes,
            axisHours: math.max(nowHour, 1),
            lineColor: scheme.primary,
            gridColor: scheme.outlineVariant.withValues(alpha: 0.45),
            labelColor: scheme.onSurfaceVariant,
            fillColors: [
              scheme.primary.withValues(alpha: 0.2),
              scheme.primary.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
  }

  static int _peakIndex(List<double> minutes) {
    var index = 0;
    for (var i = 1; i < minutes.length; i++) {
      if (minutes[i] > minutes[index]) {
        index = i;
      }
    }
    return index;
  }
}

class _ListeningTimelinePainter extends CustomPainter {
  _ListeningTimelinePainter({
    required this.minutes,
    required this.axisHours,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
    required this.fillColors,
  });

  final List<double> minutes;
  final int axisHours;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final List<Color> fillColors;

  static const _keyHours = [0, 6, 12, 18];

  @override
  void paint(Canvas canvas, Size size) {
    if (minutes.isEmpty || axisHours <= 0) {
      return;
    }

    final visibleHours = [
      for (final hour in _keyHours)
        if (hour <= axisHours) hour,
    ];
    final labelPainters = [
      for (final hour in visibleHours)
        TextPainter(
          text: TextSpan(
            text: '$hour时',
            style: TextStyle(
              fontSize: 10,
              height: 1.2,
              fontWeight: FontWeight.w500,
              color: labelColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];

    const labelGap = 8.0;
    const plotTop = 8.0;
    const plotLeft = 8.0;
    final labelHeight = labelPainters.first.height;
    final plotBottom = size.height - labelHeight - labelGap;
    final plotRight = size.width - plotLeft;
    if (plotBottom <= plotTop || plotRight <= plotLeft) {
      return;
    }

    final plotWidth = plotRight - plotLeft;
    final plotHeight = plotBottom - plotTop;
    final maxMinutes = minutes.reduce(math.max);
    final valueRange = maxMinutes <= 0 ? 1.0 : maxMinutes;

    Offset pointForHour(int hour, double value) => Offset(
      plotLeft + plotWidth * hour / axisHours,
      plotBottom - value / valueRange * plotHeight,
    );

    final baselinePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(plotLeft, plotBottom),
      Offset(plotRight, plotBottom),
      baselinePaint,
    );

    final horizontalGridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.55)
      ..strokeWidth = 1;
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final y = plotBottom - plotHeight * fraction;
      canvas.drawLine(
        Offset(plotLeft, y),
        Offset(plotRight, y),
        horizontalGridPaint,
      );
    }

    final verticalGridPaint = Paint()
      ..color = gridColor.withValues(alpha: 0.32)
      ..strokeWidth = 1;
    for (final hour in visibleHours) {
      if (hour == 0) {
        continue;
      }
      final x = plotLeft + plotWidth * hour / axisHours;
      canvas.drawLine(
        Offset(x, plotTop),
        Offset(x, plotBottom),
        verticalGridPaint,
      );
    }

    final points = [
      for (var hour = 0; hour < minutes.length; hour++)
        pointForHour(hour, minutes[hour]),
    ];

    if (points.length > 1) {
      final linePath = _smoothLinePath(points);
      final areaPath = Path.from(linePath)
        ..lineTo(points.last.dx, plotBottom)
        ..lineTo(points.first.dx, plotBottom)
        ..close();
      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: fillColors,
          ).createShader(Rect.fromLTRB(0, plotTop, size.width, plotBottom)),
      );

      canvas.drawPath(
        linePath,
        Paint()
          ..color = lineColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    var peakIndex = 0;
    for (var index = 1; index < minutes.length; index++) {
      if (minutes[index] > minutes[peakIndex]) {
        peakIndex = index;
      }
    }

    for (var index = 0; index < points.length; index++) {
      final point = points[index];
      if (index == peakIndex) {
        canvas.drawCircle(
          point,
          6,
          Paint()..color = lineColor.withValues(alpha: 0.18),
        );
        canvas.drawCircle(point, 3.2, Paint()..color = lineColor);
      } else {
        canvas.drawCircle(point, 2.2, Paint()..color = lineColor);
      }
    }

    for (var index = 0; index < visibleHours.length; index++) {
      final hour = visibleHours[index];
      final painter = labelPainters[index];
      final x = plotLeft + plotWidth * hour / axisHours;
      final double dx;
      if (index == 0) {
        dx = x;
      } else if (hour == axisHours) {
        dx = x - painter.width;
      } else {
        dx = x - painter.width / 2;
      }
      painter.paint(canvas, Offset(dx, plotBottom + labelGap));
    }
  }

  @override
  bool shouldRepaint(covariant _ListeningTimelinePainter oldDelegate) {
    return oldDelegate.axisHours != axisHours ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.labelColor != labelColor ||
        !listEquals(oldDelegate.minutes, minutes) ||
        !listEquals(oldDelegate.fillColors, fillColors);
  }
}

/// 24 小时活跃分布扇形图。
///
/// 中心为空心圆，并按顺时针标注 0 / 6 / 12 / 18；
/// 每小时对应一个扇形，灰色为底，按该小时收听时长从内向外填充主题色。
/// 首次展示时主题色会按顺时针依次增长到目标位置。
class ListeningClockChart extends StatefulWidget {
  const ListeningClockChart({super.key, required this.hourlyMinutes});

  final List<int> hourlyMinutes;

  @override
  State<ListeningClockChart> createState() => _ListeningClockChartState();
}

class _ListeningClockChartState extends State<ListeningClockChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final peakIndex = _peakIndex(widget.hourlyMinutes);
    final peakMinutes = widget.hourlyMinutes.isEmpty
        ? 0
        : widget.hourlyMinutes[peakIndex];

    return Semantics(
      label: '24 小时活跃分布，$peakIndex 时最活跃，共 $peakMinutes 分钟',
      child: AspectRatio(
        aspectRatio: 1,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, child) => CustomPaint(
            painter: _ListeningClockPainter(
              hourlyMinutes: widget.hourlyMinutes,
              progress: _controller.value,
              trackColor: scheme.outlineVariant.withValues(alpha: 0.38),
              activeColor: scheme.primary,
              labelColor: scheme.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }

  static int _peakIndex(List<int> minutes) {
    var index = 0;
    for (var i = 1; i < minutes.length; i++) {
      if (minutes[i] > minutes[index]) {
        index = i;
      }
    }
    return index;
  }
}

class _ListeningClockPainter extends CustomPainter {
  _ListeningClockPainter({
    required this.hourlyMinutes,
    required this.progress,
    required this.trackColor,
    required this.activeColor,
    required this.labelColor,
  });

  final List<int> hourlyMinutes;
  final double progress;
  final Color trackColor;
  final Color activeColor;
  final Color labelColor;

  static const int _sectorCount = 24;

  @override
  void paint(Canvas canvas, Size size) {
    if (hourlyMinutes.isEmpty) {
      return;
    }

    final side = size.shortestSide;
    final center = Offset(size.width / 2, size.height / 2);
    final outerRadius = side / 2 - 8;
    final innerRadius = outerRadius * 0.48;
    if (innerRadius <= 0) {
      return;
    }

    final maxMinutes = hourlyMinutes.reduce(math.max);
    final valueRange = maxMinutes <= 0 ? 1 : maxMinutes;
    final sectorSweep = math.pi * 2 / _sectorCount;
    const gap = 0.035;
    final sweep = sectorSweep - gap;

    final trackPaint = Paint()
      ..color = trackColor
      ..isAntiAlias = true;
    final activePaint = Paint()
      ..color = activeColor
      ..isAntiAlias = true;

    for (var hour = 0; hour < hourlyMinutes.length; hour++) {
      final startAngle = -math.pi / 2 + hour * sectorSweep + gap / 2;
      canvas.drawPath(
        _ringSector(center, innerRadius, outerRadius, startAngle, sweep),
        trackPaint,
      );

      final minutes = hourlyMinutes[hour];
      if (minutes > 0) {
        final localProgress = ((progress - hour * 0.025) / 0.36).clamp(
          0.0,
          1.0,
        );
        final easedProgress = Curves.easeOutCubic.transform(localProgress);
        if (easedProgress > 0) {
          final activeOuter =
              innerRadius +
              (outerRadius - innerRadius) *
                  (minutes / valueRange) *
                  easedProgress;
          canvas.drawPath(
            _ringSector(center, innerRadius, activeOuter, startAngle, sweep),
            activePaint,
          );
        }
      }
    }

    _paintClockLabels(canvas, center, innerRadius, side);
  }

  Path _ringSector(
    Offset center,
    double innerRadius,
    double outerRadius,
    double startAngle,
    double sweepAngle,
  ) {
    final path = Path()
      ..moveTo(
        center.dx + innerRadius * math.cos(startAngle),
        center.dy + innerRadius * math.sin(startAngle),
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: outerRadius),
        startAngle,
        sweepAngle,
        false,
      )
      ..lineTo(
        center.dx + innerRadius * math.cos(startAngle + sweepAngle),
        center.dy + innerRadius * math.sin(startAngle + sweepAngle),
      )
      ..arcTo(
        Rect.fromCircle(center: center, radius: innerRadius),
        startAngle + sweepAngle,
        -sweepAngle,
        false,
      )
      ..close();
    return path;
  }

  void _paintClockLabels(
    Canvas canvas,
    Offset center,
    double innerRadius,
    double side,
  ) {
    final fontSize = math.max(10.0, side * 0.042);
    final labelRadius = innerRadius * 0.78;
    final labels = <(String, double)>[
      ('0', -math.pi / 2),
      ('6', 0),
      ('12', math.pi / 2),
      ('18', math.pi),
    ];

    for (final (text, angle) in labels) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            fontSize: fontSize,
            height: 1,
            fontWeight: FontWeight.w600,
            color: labelColor,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final position = Offset(
        center.dx + math.cos(angle) * labelRadius,
        center.dy + math.sin(angle) * labelRadius,
      );
      painter.paint(
        canvas,
        position - Offset(painter.width / 2, painter.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ListeningClockPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.labelColor != labelColor ||
        !listEquals(oldDelegate.hourlyMinutes, hourlyMinutes);
  }
}

/// 一周七天收听时长柱状图；柱子使用 M3E 风格的高窄圆角矩形。
/// 首次展示时柱子会从底部依次生长，数值随之淡入。
class WeeklyBarChart extends StatefulWidget {
  const WeeklyBarChart({
    super.key,
    required this.days,
    this.height = 200,
    this.todayIndex,
  });

  final List<WeeklyListeningDay> days;
  final double height;

  /// 需要高亮的日期下标；默认按当前系统时间计算。
  final int? todayIndex;

  @override
  State<WeeklyBarChart> createState() => _WeeklyBarChartState();
}

class _WeeklyBarChartState extends State<WeeklyBarChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) {
      return;
    }
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double _barProgress(double value, int index) {
    final local = ((value - index * 0.06) / 0.55).clamp(0.0, 1.0);
    return Curves.easeOutCubic.transform(local);
  }

  @override
  Widget build(BuildContext context) {
    final maxMinutes = widget.days.fold<int>(
      0,
      (max, day) => math.max(max, day.duration.inMinutes),
    );
    final todayIndex = widget.todayIndex ?? DateTime.now().weekday - 1;

    return SizedBox(
      height: widget.height,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < widget.days.length; index++)
              Expanded(
                child: _WeeklyBar(
                  label: widget.days[index].label,
                  minutes: widget.days[index].duration.inMinutes,
                  fraction: maxMinutes == 0
                      ? 0
                      : widget.days[index].duration.inMinutes / maxMinutes,
                  highlighted: index == todayIndex,
                  progress: _barProgress(_controller.value, index),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _WeeklyBar extends StatelessWidget {
  const _WeeklyBar({
    required this.label,
    required this.minutes,
    required this.fraction,
    required this.highlighted,
    required this.progress,
  });

  final String label;
  final int minutes;
  final double fraction;
  final bool highlighted;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final barColor = highlighted ? scheme.primary : scheme.primaryContainer;
    final labelColor = highlighted ? scheme.primary : scheme.onSurfaceVariant;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Column(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                const valueHeight = 22.0;
                final available = math.max(
                  0.0,
                  constraints.maxHeight - valueHeight,
                );
                final targetHeight = math.max(6.0, available * fraction);

                return Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Opacity(
                      opacity: progress,
                      child: Text(
                        '$minutes',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: highlighted
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 18,
                      height: targetHeight * progress,
                      decoration: BoxDecoration(
                        color: barColor,
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: labelColor,
              fontWeight: highlighted ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// 各月听歌曲数折线图。
///
/// 曲线上的圆环可点击或左右拖动切换月份，具体数值由页面左上角单独展示。
/// 首次展示时曲线会从左到右展开。
class MonthlyListeningChart extends StatefulWidget {
  const MonthlyListeningChart({
    super.key,
    required this.songCounts,
    required this.selectedIndex,
    required this.onSelected,
    this.firstMonth = 1,
    this.height = 190,
  });

  final List<int> songCounts;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// 首个数据点对应的月份，取值 1–12。
  final int firstMonth;

  final double height;

  @override
  State<MonthlyListeningChart> createState() => _MonthlyListeningChartState();
}

class _MonthlyListeningChartState extends State<MonthlyListeningChart>
    with SingleTickerProviderStateMixin {
  static const double _horizontalInset = 14;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _started = false;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_started) {
      return;
    }
    _started = true;
    if (_reduceMotion) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(covariant MonthlyListeningChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.firstMonth != widget.firstMonth) {
      if (_reduceMotion) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selectedIndex = widget.selectedIndex.clamp(
      0,
      widget.songCounts.length - 1,
    );
    final month = widget.firstMonth + selectedIndex;

    return LayoutBuilder(
      builder: (context, constraints) {
        void selectAt(Offset position) {
          if (widget.songCounts.length < 2) {
            return;
          }
          final plotWidth = constraints.maxWidth - _horizontalInset * 2;
          if (plotWidth <= 0) {
            return;
          }
          final fraction = ((position.dx - _horizontalInset) / plotWidth).clamp(
            0.0,
            1.0,
          );
          final index = (fraction * (widget.songCounts.length - 1)).round();
          if (index != selectedIndex) {
            widget.onSelected(index);
          }
        }

        return Semantics(
          label:
              '$month 月听歌曲数 ${widget.songCounts[selectedIndex]} 首，可左右拖动或点击切换月份',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => selectAt(details.localPosition),
            onHorizontalDragStart: (details) => selectAt(details.localPosition),
            onHorizontalDragUpdate: (details) =>
                selectAt(details.localPosition),
            child: SizedBox(
              height: widget.height,
              width: double.infinity,
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, child) => CustomPaint(
                  painter: _MonthlyListeningPainter(
                    songCounts: widget.songCounts,
                    selectedIndex: selectedIndex,
                    firstMonth: widget.firstMonth,
                    progress: _controller.value,
                    lineColor: scheme.primary,
                    gridColor: scheme.outlineVariant.withValues(alpha: 0.45),
                    labelColor: scheme.onSurfaceVariant,
                    selectedLabelColor: scheme.primary,
                    dotFillColor: scheme.surfaceContainerLow,
                    horizontalInset: _horizontalInset,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MonthlyListeningPainter extends CustomPainter {
  _MonthlyListeningPainter({
    required this.songCounts,
    required this.selectedIndex,
    required this.firstMonth,
    required this.progress,
    required this.lineColor,
    required this.gridColor,
    required this.labelColor,
    required this.selectedLabelColor,
    required this.dotFillColor,
    required this.horizontalInset,
  });

  final List<int> songCounts;
  final int selectedIndex;
  final int firstMonth;
  final double progress;
  final Color lineColor;
  final Color gridColor;
  final Color labelColor;
  final Color selectedLabelColor;
  final Color dotFillColor;
  final double horizontalInset;

  @override
  void paint(Canvas canvas, Size size) {
    if (songCounts.isEmpty) {
      return;
    }

    final labelPainters = [
      for (var index = 0; index < songCounts.length; index++)
        TextPainter(
          text: TextSpan(
            text: '${firstMonth + index}',
            style: TextStyle(
              fontSize: 10,
              height: 1.2,
              fontWeight: index == selectedIndex
                  ? FontWeight.w700
                  : FontWeight.w500,
              color: index == selectedIndex ? selectedLabelColor : labelColor,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout(),
    ];

    const labelGap = 10.0;
    const plotTop = 10.0;
    final plotBottom = size.height - labelPainters.first.height - labelGap;
    if (plotBottom <= plotTop) {
      return;
    }

    final left = horizontalInset;
    final right = size.width - horizontalInset;
    if (right <= left) {
      return;
    }

    final maxCount = songCounts.reduce(math.max);
    final valueRange = maxCount <= 0 ? 1.0 : maxCount;
    final plotHeight = plotBottom - plotTop;
    final points = [
      for (var index = 0; index < songCounts.length; index++)
        Offset(
          songCounts.length == 1
              ? (left + right) / 2
              : left + (right - left) * index / (songCounts.length - 1),
          plotBottom - songCounts[index] / valueRange * plotHeight,
        ),
    ];

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (final fraction in const [0.25, 0.5, 0.75]) {
      final y = plotBottom - plotHeight * fraction;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    final revealX = size.width * progress.clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(0, 0, revealX, size.height));

    final linePath = _smoothLinePath(points);
    final areaPath = Path.from(linePath)
      ..lineTo(points.last.dx, plotBottom)
      ..lineTo(points.first.dx, plotBottom)
      ..close();
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.18),
            lineColor.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromLTRB(0, plotTop, size.width, plotBottom)),
    );

    final selectedPoint = points[selectedIndex];
    canvas.drawLine(
      Offset(selectedPoint.dx, selectedPoint.dy + 9),
      Offset(selectedPoint.dx, plotBottom),
      Paint()
        ..color = lineColor.withValues(alpha: 0.22)
        ..strokeWidth = 1,
    );

    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    for (var index = 0; index < points.length; index++) {
      final point = points[index];
      if (index == selectedIndex) {
        canvas.drawCircle(
          point,
          9,
          Paint()..color = lineColor.withValues(alpha: 0.16),
        );
        canvas.drawCircle(point, 5.2, Paint()..color = dotFillColor);
        canvas.drawCircle(
          point,
          5.2,
          Paint()
            ..color = lineColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.2,
        );
        canvas.drawCircle(point, 2.1, Paint()..color = lineColor);
      } else {
        canvas.drawCircle(point, 3.4, Paint()..color = dotFillColor);
        canvas.drawCircle(
          point,
          3.4,
          Paint()
            ..color = lineColor.withValues(alpha: 0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
      }
    }

    canvas.restore();

    for (var index = 0; index < points.length; index++) {
      final labelPainter = labelPainters[index];
      labelPainter.paint(
        canvas,
        Offset(
          points[index].dx - labelPainter.width / 2,
          plotBottom + labelGap,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MonthlyListeningPainter oldDelegate) {
    return oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.firstMonth != firstMonth ||
        oldDelegate.progress != progress ||
        oldDelegate.lineColor != lineColor ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.labelColor != labelColor ||
        oldDelegate.selectedLabelColor != selectedLabelColor ||
        oldDelegate.dotFillColor != dotFillColor ||
        oldDelegate.horizontalInset != horizontalInset ||
        !listEquals(oldDelegate.songCounts, songCounts);
  }
}

/// 用 Catmull-Rom 转三次贝塞尔，得到不过度平滑的折线曲线。
Path _smoothLinePath(List<Offset> points) {
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var index = 0; index < points.length - 1; index++) {
    final previous = index == 0 ? points[index] : points[index - 1];
    final current = points[index];
    final next = points[index + 1];
    final afterNext = index + 2 < points.length ? points[index + 2] : next;

    final control1 = Offset(
      current.dx + (next.dx - previous.dx) / 6,
      current.dy + (next.dy - previous.dy) / 6,
    );
    final control2 = Offset(
      next.dx - (afterNext.dx - current.dx) / 6,
      next.dy - (afterNext.dy - current.dy) / 6,
    );
    path.cubicTo(
      control1.dx,
      control1.dy,
      control2.dx,
      control2.dy,
      next.dx,
      next.dy,
    );
  }
  return path;
}
